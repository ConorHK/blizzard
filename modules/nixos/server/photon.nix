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
        text = ''
          data=${dataDir}
          staging="$data.rebuild"

          systemctl --user stop photon.service
          rm -rf "$staging"
          mv "$data" "$staging"
          mkdir -p "$data"
          systemctl --user start photon.service

          if timeout 16h sh -c 'until curl -sf -o /dev/null "${probe}"; do sleep 60; done'; then
            rm -rf "$staging"
          else
            systemctl --user stop photon.service
            rm -rf "$data"
            mv "$staging" "$data"
            systemctl --user start photon.service
            exit 1
          fi
        '';
      };
    in
    {
      blizzard = {
        quadlet = {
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

        containerJobs.photon-refresh = {
          description = "Rebuild the Photon planet index";
          command = "${refresh}/bin/photon-refresh";
          calendar = "*-01,07-01 04:00:00";
        };
      };

      services.nginx.virtualHosts.${url} = {
        enableACME = true;
        forceSSL = true;
        locations."/".proxyPass = "http://127.0.0.1:2322";
      };
    };
}
