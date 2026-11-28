{
  flake.modules.nixos."nixosConfigurations/leprechaun" =
    { config, lib, ... }:
    {
      age.rekey.hostPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOwlNw/AL4VIXCrnUlllMVpWj/G0e82AuU3YbjcwtKQ1";

      age.secrets =
        let
          # Backups run as `containers`.
          owned = file: {
            rekeyFile = file;
            owner = "containers";
          };
        in
        {
          restic-password = owned ./secrets/restic-password.age;
          # B2 keys are scoped to one bucket.
          restic-env = owned ./secrets/restic-env.age;
          phone-backup-password = {
            rekeyFile = ./secrets/phone-backup-password.age;
            generator.script = "alnum";
          };
          phone-backup-b2.rekeyFile = ./secrets/phone-backup-b2.age;
        };

      # The nvidia module and its firmware add ~180MB to an initrd on a 512M ESP.
      facter.detected.boot.graphics.kernelModules = [ ];

      blizzard = {
        backup.jobs = {
          service-data = {
            passwordFile = config.age.secrets.restic-password.path;
            environmentFile = config.age.secrets.restic-env.path;
            # Matches disko.nix.
            zfsDatasets = {
              "fast/data" = config.blizzard.storage.data;
              "storage/photos" = config.blizzard.storage.photos;
              "storage/media" = config.blizzard.storage.media;
            };
          };
          phone = {
            passwordFile = config.age.secrets.phone-backup-password.path;
            environmentFile = config.age.secrets.phone-backup-b2.path;
          };
        };

        containerSmoke.dataset = "fast/data";

        clumbo-dnd = {
          enable = true;
          hostname = "clumbonuts.ing";
          tunnelId = "2645cfd0-6da5-4e94-b500-1a51564d57ee";
          oidc = {
            issuer = "https://cold-poetry-a4ab.cloudflareaccess.com/cdn-cgi/access/sso/oidc/1df6cde0f5ae01cdd5fb967dd6d0da20d5faaef51fdcb9339b9ed4c27f1b69ed";
            clientId = "1df6cde0f5ae01cdd5fb967dd6d0da20d5faaef51fdcb9339b9ed4c27f1b69ed";
          };
        };

        bitbang.shareMembers = [ "driver" ];

        # Every host shares this token; check once.
        secretExpiry.secrets.github-nix = {
          file = config.age.secrets.github-nix-token.path;
          probe = config.blizzard.secretExpiry.probes.github;
        };

        # bananach cannot page while it is down.
        gatusWatch.url = "http://100.96.40.127:8080/health";

        # Old .lep names; drop once unused.
        nginx.redirects = lib.mapAttrs' (old: lib.nameValuePair "${old}.lep.goosebox.org") (
          lib.genAttrs [
            "autobrr"
            "bazarr"
            "budget"
            "changedetection"
            "jellyfin"
            "lidarr"
            "photon"
            "photos"
            "prowlarr"
            "qui"
            "radarr"
            "slskd"
            "sonarr"
          ] (name: "${name}.goosebox.org")
          // {
            dawarich = "location.goosebox.org";
            glance = "news.goosebox.org";
            mealie = "recipes.goosebox.org";
          }
        );
      };

      boot = {
        supportedFilesystems = [ "zfs" ];
        zfs = {
          extraPools = [
            "storage"
            "fast"
          ];
          forceImportRoot = false;
        };
      };

      networking = {
        hostName = "leprechaun";
        ipv4.address = "192.168.0.234";
        # head -c4 /dev/urandom | od -A none -t x4
        hostId = "748fda6c";
      };

      systemd.services = lib.genAttrs [ "sanoid" "syncoid-fast-data" ] (_: {
        unitConfig.OnFailure = "alert-failure@%n";
      });

      services = {
        sanoid = {
          enable = true;
          datasets = {
            "fast/data" = {
              autosnap = true;
              autoprune = true;
              hourly = 24;
              daily = 7;
              monthly = 3;
            };
            "storage/photos" = {
              autosnap = true;
              autoprune = true;
              hourly = 24;
              daily = 7;
              monthly = 3;
            };
            # Prunes the snapshots syncoid copies in.
            "storage/replica/data" = {
              autosnap = false;
              autoprune = true;
              hourly = 24;
              daily = 30;
              monthly = 6;
            };
          };
        };

        # A dead SSD then costs at most a day, restored from the 18TB.
        syncoid = {
          enable = true;
          interval = "daily";
          commands."fast/data" = {
            target = "storage/replica/data";
            # Inherit mountpoint=none so the copy never shadows /storage/data.
            recvOptions = "u x mountpoint";
            # Restic recreates its snapshot under the same name daily, which the replica rejects.
            extraArgs = [ "--exclude-snaps=^restic-" ];
            # syncoid prunes its own sync snapshots on the replica.
            localTargetAllow = [
              "change-key"
              "compression"
              "create"
              "destroy"
              "mount"
              "mountpoint"
              "receive"
              "rollback"
            ];
          };
        };

        # A single-disk pool can't self-heal, but scrub still surfaces silent
        # bitrot early — turning "restic restored a corrupt file" into advance warning.
        zfs.autoScrub = {
          enable = true;
          interval = "weekly";
        };
      };

      users.mutableUsers = false;

      nix = {
        gc = {
          automatic = lib.mkForce false;
          dates = lib.mkForce "daily";
        };
        settings = {
          eval-cores = lib.mkForce 2;
          max-jobs = lib.mkForce 2;
          cores = 2;
          min-free = lib.mkForce 10737418240; # 10 GB
          max-free = lib.mkForce 21474836480; # 20 GB
        };
      };

      # Default ARC ceiling is nearly all RAM.
      boot.kernelParams = [ "zfs.zfs_arc_max=8589934592" ]; # 8 GiB

      programs.nh = {
        enable = true;
        clean = {
          enable = true;
          dates = "daily";
          extraArgs = "--keep 3";
        };
      };

      system = {
        stateVersion = "25.05";
      };
    };
}
