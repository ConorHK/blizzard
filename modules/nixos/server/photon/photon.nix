_:
let
  url = "photon.goosebox.org";
  port = 2322;
  stagingPort = 2323;
  probePath = "/reverse?lon=-6.2603&lat=53.3498";

  # renovate: datasource=docker depName=docker.io/rtuszik/photon-docker
  image = "docker.io/rtuszik/photon-docker:2.5.0";
in
{
  flake.monitoringChecks.photon = {
    name = "photon";
    url = "https://${url}${probePath}";
  };

  flake.modules.nixos.photon =
    {
      config,
      pkgs,
      ...
    }:
    let
      dataDir = "${config.blizzard.storage.data}/photon";

      refresh = pkgs.writeShellApplication {
        name = "photon-refresh";
        runtimeInputs = [
          pkgs.curl
          pkgs.coreutils
          pkgs.podman
          pkgs.systemd
        ];
        runtimeEnv = {
          PHOTON_DATA = dataDir;
          PHOTON_IMAGE = image;
          PHOTON_PROBE = "http://127.0.0.1:${toString port}${probePath}";
          PHOTON_STAGING_PORT = toString stagingPort;
          PHOTON_STAGING_PROBE = "http://127.0.0.1:${toString stagingPort}${probePath}";
        };
        text = builtins.readFile ./refresh.sh;
      };
    in
    {
      home-manager.users.containers = {
        virtualisation.quadlet = {
          networks.photon.networkConfig = { };

          containers.photon.containerConfig = {
            inherit image;
            publishPorts = [ "127.0.0.1:${toString port}:2322" ];
            volumes = [ "${dataDir}:/photon/data" ];
            environments = {
              REGION = "planet";
              IMPORT_MODE = "jsonl";
              REVERSE_ONLY = "TRUE";
            };
            networks = [ "photon.network" ];
            noNewPrivileges = true;
          };
        };

        systemd.user = {
          services.photon-refresh = {
            Unit.Description = "Rebuild the Photon planet index";
            Service = {
              Type = "oneshot";
              ExecStart = "${refresh}/bin/photon-refresh";
            };
          };
          timers.photon-refresh = {
            Unit.Description = "Semiannual Photon index rebuild";
            # After the 06:00-07:00 autoUpgrade reboot window.
            Timer = {
              OnCalendar = "*-01,07-01 08:00:00";
              Persistent = true;
            };
            Install.WantedBy = [ "timers.target" ];
          };
        };
      };

      services.nginx.virtualHosts.${url} = {
        enableACME = true;
        forceSSL = true;
        locations."/".proxyPass = "http://127.0.0.1:${toString port}";
      };
    };
}
