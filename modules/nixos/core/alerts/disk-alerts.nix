_: {
  flake.modules.nixos.disk-alerts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.diskAlerts;
      podman = config.virtualisation.podman;

      cleanup = pkgs.writeShellApplication {
        name = "disk-cleanup";
        runtimeInputs = [
          config.nix.package
          pkgs.coreutils
          pkgs.getent
          pkgs.util-linux
        ]
        ++ lib.optional podman.enable podman.package;
        runtimeEnv = {
          DISK_GC_OPTIONS = cfg.gcOptions;
          DISK_PRUNE_IMAGES = lib.boolToString podman.enable;
          DISK_PODMAN_USERS = lib.concatStringsSep " " cfg.podmanUsers;
        };
        text = builtins.readFile ./disk-cleanup.sh;
      };

      check = pkgs.writeShellApplication {
        name = "disk-check";
        runtimeInputs = [
          config.blizzard.alerts.send
          cleanup
          pkgs.coreutils
          pkgs.findutils
          pkgs.systemd
        ];
        runtimeEnv = {
          DISK_THRESHOLD = toString cfg.threshold;
          DISK_PAGE = lib.boolToString cfg.page;
        };
        text = builtins.readFile ./disk-check.sh;
      };
    in
    {
      options.blizzard.diskAlerts = {
        mounts = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = lib.filter (m: config.fileSystems ? ${m}) [
            "/"
            "/nix"
            "/boot"
          ];
          description = "Mount points to watch.";
        };

        threshold = lib.mkOption {
          type = lib.types.ints.between 1 100;
          default = 90;
          description = "Percent used that triggers cleanup, then an alert.";
        };

        page = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Alert when cleanup leaves a disk full.";
        };

        gcOptions = lib.mkOption {
          type = lib.types.str;
          default = config.nix.gc.options;
          description = "Arguments to nix-collect-garbage during cleanup.";
        };

        podmanUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Users whose rootless podman images cleanup prunes.";
        };
      };

      config.systemd = {
        services.disk-alerts = {
          description = "Clean up and alert on full disks";
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "disk-alerts";
            ExecStart = lib.escapeShellArgs ([ (lib.getExe check) ] ++ cfg.mounts);
          };
        };
        timers.disk-alerts = {
          description = "Hourly disk usage check";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "10min";
            OnUnitActiveSec = "1h";
          };
        };
      };
    };
}
