{ config, ... }:
let
  port = 8501;
  url = "http://${config.flake.tailnetAddresses.leprechaun}:${toString port}";
in
{
  flake.modules.nixos = {
    ncps =
      { config, lib, ... }:
      {
        services.ncps = {
          enable = true;
          server.addr = ":${toString port}";
          cache = {
            hostName = config.networking.hostName;
            # Clients then trust the upstream signatures already in nix.settings.
            signNarinfo = false;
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
      };

    ncps-client.nix.settings.substituters = [ "${url}?priority=0" ];
  };
}
