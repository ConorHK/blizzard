_: {
  flake.modules.nixos.backup =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      cfg = config.blizzard.backup;
      host = config.networking.hostName;
      jobs = lib.filterAttrs (_: job: job.paths != [ ] || job.dumpPaths != [ ]) cfg.jobs;

      # Read by the sidebar backup module.
      statusDir = "/var/lib/restic-status";

      alertSend = lib.getExe config.blizzard.alerts.send;

      containers = pkgs.writeShellApplication {
        name = "restic-containers";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.systemd
        ];
        text = builtins.readFile ./containers.sh;
      };

      status = pkgs.writeShellApplication {
        name = "restic-status";
        runtimeInputs = [ pkgs.coreutils ];
        text = builtins.readFile ./status.sh;
      };

      lines = name: paths: pkgs.writeText name (lib.concatLines paths);

      jobOptions =
        { name, ... }:
        {
          options = {
            # Backend modules turn this into repository.
            bucket = lib.mkOption {
              type = lib.types.str;
              default = "restic-backup-${name}";
              description = "Bucket the backend stores this job's repository in.";
            };

            repository = lib.mkOption {
              type = lib.types.str;
              description = "Restic repository URL, set by a backend module.";
            };

            user = lib.mkOption {
              type = lib.types.str;
              default = "containers";
              description = "User the backup runs as.";
            };

            schedule = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = "03:00";
              description = "OnCalendar time of the daily backup; null runs it only on demand.";
            };

            drillSchedule = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = "Sun 12:00";
              description = "OnCalendar time of the restore drill; null runs it only on demand.";
            };

            paths = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Paths to include in the backup.";
            };

            dumpPaths = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Dump directories to back up; every file must stay under 26h old.";
            };

            freshPaths = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Directories whose newest file must stay under freshMaxAge.";
            };

            freshMaxAge = lib.mkOption {
              type = lib.types.ints.positive;
              default = 48;
              description = "Hours a freshPaths directory may go without a new file.";
            };

            freshness = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Alert daily when this job goes stale.";
            };

            zfsDatasets = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = { };
              example = {
                "storage/data" = "/storage/data";
              };
              description = ''
                ZFS datasets, mapped to mountpoints, to back up from a snapshot.
                Paused containers then stop only while the snapshot is taken.
              '';
            };

            exclude = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Patterns to leave out of the backup.";
            };

            pauseContainers = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Container services to stop before backup and restart after.";
            };

            passwordFile = lib.mkOption {
              type = lib.types.path;
              description = "File containing the repository password.";
            };

            environmentFile = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              description = "Environment file holding repository backend credentials.";
            };
          };
        };

      mkJob =
        name: job:
        let
          unit = "restic-backups-${name}";
          allPaths = lib.unique (job.paths ++ job.dumpPaths);
          useZfs = job.zfsDatasets != { };
          snapName = "restic-${name}";
          snapRoot = "/run/restic-zfs/${name}";

          containerScript =
            action: "${lib.getExe containers} ${action} ${lib.escapeShellArgs job.pauseContainers}";

          repoService = cache: {
            Type = "oneshot";
            EnvironmentFile = lib.optional (job.environmentFile != null) job.environmentFile;
            # Units get no $HOME, and restic refuses to run without a cache.
            CacheDirectory = cache;
            CacheDirectoryMode = "0700";
            Environment = [
              "RESTIC_REPOSITORY=${job.repository}"
              "RESTIC_PASSWORD_FILE=${job.passwordFile}"
              "RESTIC_CACHE_DIR=%C/${cache}"
              "ALERT_TOPIC_FILE=${cfg.ntfyTopicFile}"
            ];
          };
        in
        {
          services.restic.backups.${name} = {
            inherit (job) user;
            paths = allPaths;
            inherit (job)
              repository
              exclude
              passwordFile
              environmentFile
              ;
            # Create the repo on first run instead of failing. Idempotent, and the
            # difference between a working DR restore and a silent failure at the
            # worst possible time if the bucket ever has to be recreated.
            initialize = true;
            # An unverified backup is a hope, not a backup. `restic check` validates
            # repo structure every run; --read-data-subset reads and re-hashes a
            # rotating 2.5% of pack files so the whole repo's *data* is verified over
            # ~40 days without the I/O cost of reading it all nightly.
            checkOpts = [ "--read-data-subset=2.5%" ];
            # Emit progress to the journal; restic is otherwise silent without a TTY
            progressFps = 0.1;
            # Keep well clear of the 06:00-07:00 autoUpgrade reboot window: a
            # reboot mid-backup leaves a stale repo lock and the interrupted unit
            # is "stopped", not "failed", so OnFailure would never alert about it.
            timerConfig =
              if job.schedule == null then
                null
              else
                {
                  OnCalendar = job.schedule;
                  Persistent = true;
                };
            pruneOpts = [
              "--keep-daily 7"
              "--keep-weekly 5"
              "--keep-monthly 12"
              "--keep-yearly 3"
            ];
            extraBackupArgs = [
              "--compression"
              "auto"
              "--cleanup-cache"
              # One reader at a time; spinning ZFS pool seeks poorly under parallel reads
              "--read-concurrency"
              "1"
            ];
            # `restic unlock` clears stale locks left by an interrupted run;
            # otherwise every later backup fails silently on the lock.
            # `|| true`: no repo yet before `initialize`.
            backupPrepareCommand = ''
              ${pkgs.restic}/bin/restic unlock || true
              ${lib.optionalString (!useZfs && job.pauseContainers != [ ]) (containerScript "stop")}
            '';
            backupCleanupCommand = lib.optionalString (
              !useZfs && job.pauseContainers != [ ]
            ) "${containerScript "start"}";
          };

          systemd.services = {
            ${unit} = {
              unitConfig.OnFailure = "restic-backups-notify-failure@${name}.service";
              requires = lib.optional useZfs "restic-zfs-snapshot-${name}.service";
              after = lib.optional useZfs "restic-zfs-snapshot-${name}.service";
              serviceConfig = {
                # Yield CPU during the run; ZFS ignores ionice, so no I/O class here
                Nice = 19;
                # Read owner-only service data, no writes.
                AmbientCapabilities = [ "CAP_DAC_READ_SEARCH" ];
                # "+": root, whatever the job user.
                ExecStartPost = "+${lib.getExe status} ${statusDir}/${name}.backup";
                # Restic reads the snapshot at live paths.
                BindReadOnlyPaths = lib.mapAttrsToList (_: mp: "${snapRoot}${mp}:${mp}") job.zfsDatasets;
              };
            };

            "restic-zfs-snapshot-${name}" = lib.mkIf useZfs {
              description = "Snapshot ZFS datasets for restic job ${name}";
              unitConfig.OnFailure = "alert-failure@restic-zfs-snapshot-${name}.service";
              path = [
                pkgs.util-linux
                config.boot.zfs.package
              ];
              environment = {
                SNAP_DATASETS = toString (lib.mapAttrsToList (ds: mp: "${ds}=${mp}") job.zfsDatasets);
                SNAP_NAME = snapName;
                SNAP_ROOT = snapRoot;
                PAUSE_CONTAINERS = toString job.pauseContainers;
              };
              serviceConfig.Type = "oneshot";
              script = builtins.readFile ./zfs-snapshot.sh;
            };

            "restic-freshness-${name}" = lib.mkIf job.freshness {
              description = "Alert if restic job ${name} goes stale";
              # The watchdog itself must not fail silently.
              unitConfig.OnFailure = "alert-failure@restic-freshness-${name}.service";
              path = [
                config.blizzard.alerts.send
                pkgs.restic
                pkgs.jq
                pkgs.coreutils
                pkgs.findutils
              ];
              environment = {
                BACKUP_NAME = name;
                BACKUP_UNIT = unit;
                DUMP_PATHS = lines "restic-${name}-dump-paths" job.dumpPaths;
                FRESH_PATHS = lines "restic-${name}-fresh-paths" job.freshPaths;
                FRESH_MAX_AGE = toString (job.freshMaxAge * 3600);
              };
              # Root, not the backup user: the ntfy topic is root-owned.
              serviceConfig = repoService "restic-freshness-${name}";
              script = builtins.readFile ./freshness.sh;
            };

            # Weekly proof the real repo restores.
            "restic-restore-drill-${name}" = {
              description = "Restore samples of restic job ${name} and compare";
              unitConfig.OnFailure = "alert-failure@restic-restore-drill-${name}.service";
              # Forget can drop the snapshot mid-drill.
              after = [ "${unit}.service" ];
              path = [
                config.blizzard.alerts.send
                pkgs.restic
                pkgs.jq
                pkgs.coreutils
                pkgs.diffutils
                pkgs.gawk
                pkgs.gzip
                pkgs.sqlite
              ];
              environment = {
                BACKUP_NAME = name;
                BACKUP_PATHS = lines "restic-${name}-paths" allPaths;
                DRILL_STATUS = "${statusDir}/${name}.drill";
              };
              serviceConfig = repoService "restic-restore-drill-${name}" // {
                Nice = 19;
                PrivateTmp = true;
              };
              script = builtins.readFile ./restore-drill.sh;
            };
          };

          systemd.timers = {
            # Dead-man's switch: OnFailure only fires when a run *fails*. A timer
            # that never triggers (host off at backup time, systemd wedged) produces
            # no backup and no alert. This reads the real repo daily, so it catches
            # silent non-runs and empty backups alike.
            "restic-freshness-${name}" = lib.mkIf job.freshness {
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnCalendar = "10:00";
                Persistent = true;
              };
            };

            "restic-restore-drill-${name}" = lib.mkIf (job.drillSchedule != null) {
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnCalendar = job.drillSchedule;
                Persistent = true;
              };
            };
          };
        };

      built = lib.mapAttrsToList mkJob jobs;
    in
    {
      options.blizzard.backup = {
        jobs = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule jobOptions);
          default = { };
          description = "Restic jobs, each with its own repository. Jobs with no paths are skipped.";
        };

        ntfyTopicFile = lib.mkOption {
          type = lib.types.path;
          description = "File sourced for the NTFY_TOPIC backup alerts go to.";
        };
      };

      config = {
        # The host job predates jobs; its bucket keeps the host name.
        blizzard.backup.jobs.service-data.bucket = lib.mkDefault "restic-backup-${host}";

        services.restic.backups = lib.mkMerge (map (job: job.services.restic.backups) built);

        systemd = {
          tmpfiles.rules = [ "d ${statusDir} 0755 root root -" ];

          services = lib.mkMerge (
            [
              {
                "restic-backups-notify-failure@" = {
                  description = "Notify restic backup failure via ntfy";
                  serviceConfig = {
                    Type = "oneshot";
                    Environment = "ALERT_TOPIC_FILE=${cfg.ntfyTopicFile}";
                    ExecStart = "${alertSend} 'Backup failed' 'restic backup %i failed, check journalctl -u restic-backups-%i' 4 warning";
                  };
                };
              }
            ]
            ++ map (job: job.systemd.services) built
          );

          timers = lib.mkMerge (map (job: job.systemd.timers) built);
        };
      };
    };
}
