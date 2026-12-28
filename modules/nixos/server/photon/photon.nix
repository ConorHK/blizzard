_:
let
  url = "photon.goosebox.org";
  probe = "http://127.0.0.1:2322/reverse?lon=-6.2603&lat=53.3498";
in
{
  flake.monitoringChecks.photon = {
    name = "photon";
    url = "https://${url}/reverse?lon=-6.2603&lat=53.3498";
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
          pkgs.systemd
        ];
        runtimeEnv = {
          PHOTON_DATA = dataDir;
          PHOTON_PROBE = probe;
        };
        text = builtins.readFile ./refresh.sh;
      };
    in
    {
      home-manager.users.containers = {
        virtualisation.quadlet = {
          networks.photon.networkConfig = { };

          containers.photon.containerConfig = {
            # renovate: datasource=docker depName=docker.io/rtuszik/photon-docker
            image = "docker.io/rtuszik/photon-docker:2.5.0";
            publishPorts = [ "127.0.0.1:2322:2322" ];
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
            Timer = {
              OnCalendar = "*-01,07-01 04:00:00";
              Persistent = true;
            };
            Install.WantedBy = [ "timers.target" ];
          };
        };
      };

      services.nginx.virtualHosts.${url} = {
        enableACME = true;
        forceSSL = true;
        locations."/".proxyPass = "http://127.0.0.1:2322";
      };
    };
}
