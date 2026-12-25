{ lib, ... }:
let
  # Web apps behind nginx at <name>.goosebox.org.
  apps = {
    sonarr = {
      # renovate: datasource=docker depName=ghcr.io/hotio/sonarr
      image = "ghcr.io/hotio/sonarr:release-4.0.20.3014";
      port = 8989;
      lan = true;
      health = "/ping";
      media = true;
      hotio = true;
    };
    radarr = {
      # renovate: datasource=docker depName=ghcr.io/hotio/radarr
      image = "ghcr.io/hotio/radarr:release-6.4.4.10685";
      port = 7878;
      lan = true;
      health = "/ping";
      media = true;
      hotio = true;
    };
    lidarr = {
      # Plugins branch, for Tubifarry.
      # renovate: datasource=docker depName=ghcr.io/hotio/lidarr
      image = "ghcr.io/hotio/lidarr:pr-plugins-3.1.2.4913";
      port = 8686;
      health = "/ping";
      media = true;
      hotio = true;
      # This image refuses root; map 1000 to containers.
      # s6 still has to start as root.
      userns = "keep-id:uid=1000,gid=1000";
      user = "0:0";
      environments = {
        PUID = "1000";
        PGID = "1000";
      };
    };
    prowlarr = {
      # renovate: datasource=docker depName=ghcr.io/hotio/prowlarr
      image = "ghcr.io/hotio/prowlarr:release-2.6.5.5623";
      port = 9696;
      health = "/ping";
      media = false;
      hotio = true;
    };
    bazarr = {
      # renovate: datasource=docker depName=ghcr.io/hotio/bazarr
      image = "ghcr.io/hotio/bazarr:release-1.6.2";
      port = 6767;
      health = "/";
      media = true;
      hotio = true;
    };
    autobrr = {
      # renovate: datasource=docker depName=ghcr.io/autobrr/autobrr
      image = "ghcr.io/autobrr/autobrr:v1.94.0";
      port = 7474;
      health = "/api/healthz/liveness";
      media = false;
      hotio = false;
      environments.AUTOBRR__HOST = "0.0.0.0";
    };
  };

  host = name: "${name}.goosebox.org";
in
{
  flake = {
    monitoringChecks = lib.mapAttrs (name: app: {
      inherit name;
      url = "https://${host name}${app.health}";
    }) apps;

    modules.nixos.arr =
      { config, pkgs, ... }:
      let
        inherit (config.blizzard.storage) data media;
        apiKeys = config.age.secrets.arr-api-keys.path;
        tz = "Europe/Dublin";

        # Guide profiles; default CF groups sync with them.
        recyclarrConfig = pkgs.writeText "recyclarr.yml" ''
          sonarr:
            sonarr:
              base_url: http://sonarr:8989
              api_key: !env_var SONARR__AUTH__APIKEY
              quality_definition:
                type: series
              media_naming:
                episodes:
                  rename: true
                  standard: default
                  daily: default
                  anime: default
              quality_profiles:
                - trash_id: 72dae194fc92bf828f32cde7744e51a1 # WEB-1080p
                  reset_unmatched_scores:
                    enabled: true
                - trash_id: c4cadd6b35b95f62c3d47a408e53e2f7 # WEB-2160p (Combined)
                  reset_unmatched_scores:
                    enabled: true

          radarr:
            radarr:
              base_url: http://radarr:7878
              api_key: !env_var RADARR__AUTH__APIKEY
              quality_definition:
                type: movie
              media_naming:
                movie:
                  rename: true
                  standard: standard
              quality_profiles:
                - trash_id: d1d67249d3890e49bc12e275d989a7e9 # HD Bluray + WEB
                  reset_unmatched_scores:
                    enabled: true
                - trash_id: 64fb5f9858489bdac2af690e27c8f42f # UHD Bluray + WEB
                  reset_unmatched_scores:
                    enabled: true
                - trash_id: d1d310673359205736b4b84acd5ea8c8 # Remux 2160p (Combined)
                  reset_unmatched_scores:
                    enabled: true
        '';

        # The server logs JSON when stdout is not a terminal.
        recyclarrSettings = pkgs.writeText "settings.yml" ''
          server:
            logging:
              format: text
        '';

        lan = config.networking.ipv4.address;

        hotioEnv = {
          # Container root is the host containers user.
          PUID = "0";
          PGID = "0";
          UMASK = "002";
          TZ = tz;
        };

        appContainer = name: app: {
          inherit (app) image;
          publishPorts = [
            "127.0.0.1:${toString app.port}:${toString app.port}"
          ]
          # LAN fallback for podgetv when nginx is down.
          ++ lib.optional (app.lan or false) "${lan}:${toString app.port}:${toString app.port}";
          volumes = [ "${data}/${name}:/config" ] ++ lib.optional app.media "${media}:/data";
          environments = (if app.hotio then hotioEnv else { TZ = tz; }) // app.environments or { };
          # Pins each arr's API key for recyclarr and unpackerr.
          environmentFiles = lib.optional app.hotio apiKeys;
          user = app.user or (if app.hotio then null else "0:0");
          userns = app.userns or null;
          networks = [ "arr.network" ];
          noNewPrivileges = true;
        };
      in
      {
        age.secrets = {
          arr-api-keys = {
            rekeyFile = ./secrets/arr-api-keys.age;
            owner = "containers";
          };
          # Recyclarr 9 will not start without a server API key.
          recyclarr-api-key = {
            rekeyFile = ./secrets/recyclarr-api-key.age;
            owner = "containers";
            generator.script =
              { pkgs, ... }: ''echo "RECYCLARR_API_KEY=$(${pkgs.openssl}/bin/openssl rand -hex 32)"'';
          };
        };

        networking.firewall.allowedTCPPorts = lib.pipe apps [
          (lib.filterAttrs (_: app: app.lan or false))
          (lib.mapAttrsToList (_: app: app.port))
        ];

        systemd = {
          tmpfiles.rules =
            map (name: "d ${data}/${name} 0750 containers containers -") (lib.attrNames apps ++ [ "recyclarr" ])
            ++ [
              "d ${media}/tv 0775 containers containers -"
              "d ${media}/movies 0775 containers containers -"
            ];

          # The mam_id cookie in Prowlarr expires apart from the seedbox one.
          services.mam-search-watch = {
            description = "Alert when Prowlarr cannot search MAM";
            unitConfig.OnFailure = "alert-failure@mam-search-watch.service";
            path = [
              pkgs.curl
              pkgs.jq
              pkgs.xmlstarlet
            ];
            serviceConfig = {
              Type = "oneshot";
              StateDirectory = "mam-search-watch";
            };
            script = ''
              set -uo pipefail
              alerted=/var/lib/mam-search-watch/alerted
              send=${lib.getExe config.blizzard.alerts.send}
              api=http://127.0.0.1:${toString apps.prowlarr.port}/api/v1
              key=$(xmlstarlet sel -t -v /Config/ApiKey ${data}/prowlarr/config.xml) || exit 1

              # Gatus already alerts when Prowlarr is down.
              indexers=$(curl -fsS -m 30 -H "X-Api-Key: $key" "$api/indexer") || exit 0
              mam=$(jq -c 'first(.[] | select(.implementation == "MyAnonamouse")) // empty' <<<"$indexers")

              if [ -z "$mam" ]; then
                reason="no MyAnonamouse indexer in Prowlarr"
              else
                out=$(curl -sS -m 90 -H "X-Api-Key: $key" -H 'Content-Type: application/json' \
                  -d "$mam" -w '\n%{http_code}' "$api/indexer/test") || true
                code=''${out##*$'\n'}
                if [ "$code" = 200 ]; then
                  if [ -e "$alerted" ]; then
                    rm "$alerted"
                    $send "MAM search ok" "Prowlarr can search MAM again." 3 "+1"
                  fi
                  exit 0
                fi
                reason=$(jq -r '[.[]?.errorMessage] | join("; ")' <<<"''${out%$'\n'*}" 2>/dev/null) || true
                reason=''${reason:-HTTP $code}
              fi

              [ -e "$alerted" ] && exit 0
              $send "MAM search down" "Prowlarr cannot search MAM: $reason. Renew mam_id in Prowlarr." 4 warning
              touch "$alerted"
            '';
          };

          timers.mam-search-watch = {
            description = "Check Prowlarr's MAM login every hour";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnBootSec = "15min";
              OnUnitActiveSec = "1h";
            };
          };
        };

        home-manager.users.containers.virtualisation.quadlet = {
          networks.arr.networkConfig = { };

          containers = lib.mapAttrs (name: app: { containerConfig = appContainer name app; }) apps // {
            recyclarr.containerConfig = {
              # renovate: datasource=docker depName=ghcr.io/recyclarr/recyclarr
              image = "ghcr.io/recyclarr/recyclarr:9.2.0";
              volumes = [
                "${data}/recyclarr:/config"
                "${recyclarrConfig}:/config/recyclarr.yml:ro"
                "${recyclarrSettings}:/config/settings.yml:ro"
              ];
              environmentFiles = [
                apiKeys
                config.age.secrets.recyclarr-api-key.path
              ];
              environments.TZ = tz;
              user = "0:0";
              networks = [ "arr.network" ];
              noNewPrivileges = true;
            };

            unpackerr.containerConfig = {
              # renovate: datasource=docker depName=ghcr.io/unpackerr/unpackerr
              image = "ghcr.io/unpackerr/unpackerr:v1.1.1";
              volumes = [ "${media}/torrents:/data/torrents" ];
              environmentFiles = [ apiKeys ];
              environments = {
                TZ = tz;
                UN_SONARR_0_URL = "http://sonarr:8989";
                UN_SONARR_0_PATHS_0 = "/data/torrents";
                UN_RADARR_0_URL = "http://radarr:7878";
                UN_RADARR_0_PATHS_0 = "/data/torrents";
                # Keeps the v1 web UI off the arr network.
                UN_WEBSERVER_LISTEN_ADDR = "127.0.0.1:5656";
              };
              user = "0:0";
              networks = [ "arr.network" ];
              noNewPrivileges = true;
            };
          };
        };

        services.nginx.virtualHosts = lib.mapAttrs' (
          name: app:
          lib.nameValuePair (host name) {
            enableACME = true;
            forceSSL = true;
            locations."/" = {
              proxyPass = "http://127.0.0.1:${toString app.port}";
              proxyWebsockets = true;
            };
          }
        ) apps;
      };
  };
}
