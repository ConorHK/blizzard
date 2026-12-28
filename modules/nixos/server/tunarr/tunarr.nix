_:
let
  url = "tunarr.goosebox.org";
  port = 8000;
in
{
  flake.monitoringChecks.tunarr = {
    name = "tunarr";
    url = "https://${url}/api/version";
  };

  flake.modules.nixos.tunarr =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.blizzard.storage) data media;
      dataDir = "${data}/tunarr";

      refresh = pkgs.writeShellApplication {
        name = "tunarr-refresh";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.jq
        ];
        runtimeEnv.TUNARR_PORT = toString port;
        text = builtins.readFile ./refresh.sh;
      };
    in
    {
      environment.systemPackages = [ refresh ];
      networking.firewall.allowedTCPPorts = [ port ];

      systemd = {
        # Tunarr fixes each lineup when built, so new videos air only after a rebuild.
        services.tunarr-refresh = {
          description = "Rebuild Tunarr lineups with new videos";
          unitConfig.OnFailure = "alert-failure@tunarr-refresh.service";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe refresh;
            DynamicUser = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
          };
        };

        timers.tunarr-refresh = {
          description = "Rebuild Tunarr lineups daily";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "07:00";
            Persistent = true;
          };
        };

        tmpfiles.rules = [
          "d ${dataDir} 0750 containers containers -"
          "d ${media}/bumpers 0775 containers containers -"
        ];
      };

      home-manager.users.containers.virtualisation.quadlet.containers.tunarr.containerConfig = {
        # renovate: datasource=docker depName=docker.io/chrisbenincasa/tunarr
        image = "docker.io/chrisbenincasa/tunarr:2026.12.1";
        publishPorts = [
          "127.0.0.1:${toString port}:8000"
          # LAN fallback for podgetv when Tailscale is down.
          "${config.networking.ipv4.address}:${toString port}:8000"
        ];
        volumes = [
          "${dataDir}:/config/tunarr"
          # Same paths as Jellyfin, for direct file access.
          "${media}/movies:/data/movies:ro"
          "${media}/tv:/data/tv:ro"
          "${media}/youtube:/data/youtube:ro"
          "${media}/bumpers:/data/bumpers:ro"
        ];
        devices = [ "nvidia.com/gpu=all" ];
        environments = {
          TZ = "Europe/Dublin";
          TUNARR_SERVER_TRUST_PROXY = "true";
          # Run as container root, the host containers user, so tmpfiles and Tunarr agree on the owner.
          PUID = "0";
          PGID = "0";
        };
        # Jellyfin and Tunarr reach each other by name.
        networks = [ "jellyfin.network" ];
        noNewPrivileges = true;
      };

      blizzard.backup.jobs.service-data = {
        # Stopped for a consistent SQLite copy.
        paths = [ dataDir ];
        pauseContainers = [ "tunarr" ];
        exclude = [ "${dataDir}/logs" ];
      };

      services.nginx.virtualHosts.${url} = {
        enableACME = true;
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          proxyWebsockets = true;
          extraConfig = "proxy_buffering off;";
        };
      };
    };
}
