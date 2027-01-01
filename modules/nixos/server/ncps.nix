{ config, ... }:
let
  port = 8501;
  url = "http://${config.flake.tailnetAddresses.leprechaun}:${toString port}";
in
{
  flake.modules.nixos = {
    ncps =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        dataDir = "${config.blizzard.storage.data}/ncps";
      in
      {
        services.ncps = {
          enable = true;
          server.addr = ":${toString port}";
          cache = {
            hostName = config.networking.hostName;
            # Clients then trust the upstream signatures already in nix.settings.
            signNarinfo = false;
            storage.local = dataDir;
            maxSize = "100G";
            lru.schedule = "0 4 * * *";
            upstream = {
              urls = lib.unique (
                map (u: lib.removeSuffix "/" (lib.head (lib.splitString "?" u))) config.nix.settings.substituters
              );
              publicKeys = lib.unique config.nix.settings.trusted-public-keys;
            };
          };
        };

        # /storage/data is owned by containers, so tmpfiles rejects a nested rule under ncps-owned dataDir.
        systemd = {
          tmpfiles.settings.ncps."${dataDir}/db" = lib.mkForce { };
          services.ncps.serviceConfig = {
            ExecStartPre = lib.mkOrder 100 [
              "${lib.getExe' pkgs.coreutils "install"} -d -m 0700 ${dataDir}/db"
            ];
            ReadWritePaths = lib.mkForce [ dataDir ];
          };
        };

        # The cache refills from upstream on demand.
        blizzard.backup.jobs.service-data.exclude = [ dataDir ];
      };

    ncps-client.nix.settings.substituters = [ "${url}?priority=0" ];
  };
}
