{ inputs, ... }:
{
  flake.monitoringChecks.clumbo-dnd = {
    name = "clumbo-dnd";
    url = "https://clumbonuts.ing";
  };

  flake.modules.nixos.clumbo-dnd =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.clumbo-dnd;
      app = pkgs.callPackage "${inputs.clumbo-dnd}/package.nix" { };
      stateDir = "/var/lib/clumbo-dnd";
      dumpDir = "${config.blizzard.storage.data}/clumbo-dnd-dumps";

      dump = pkgs.writeShellApplication {
        name = "clumbo-dnd-db-dump";
        runtimeInputs = [
          pkgs.sqlite
          pkgs.coreutils
        ];
        text = ''
          db="${stateDir}/clumbo.sqlite"
          # sqlite3 would create an empty file.
          [ -s "$db" ] || { echo "missing $db" >&2; exit 1; }
          sqlite3 "$db" ".backup '${dumpDir}/clumbo.sqlite.tmp'"
          mv -f "${dumpDir}/clumbo.sqlite.tmp" "${dumpDir}/clumbo.sqlite"
        '';
      };

      hardening = {
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        LockPersonality = true;
        RestrictRealtime = true;
      };
    in
    {
      options.blizzard.clumbo-dnd = {
        enable = lib.mkEnableOption "the clumbo-dnd server behind a Cloudflare Tunnel";

        port = lib.mkOption {
          type = lib.types.port;
          default = 8140;
          description = "Loopback port the server listens on.";
        };

        hostname = lib.mkOption {
          type = lib.types.str;
          example = "dnd.example.com";
          description = "Public hostname the tunnel routes to the server.";
        };

        tunnelId = lib.mkOption {
          type = lib.types.str;
          description = "UUID of the locally managed Cloudflare Tunnel.";
        };

        oidc = {
          issuer = lib.mkOption {
            type = lib.types.str;
            description = "OIDC issuer URL.";
          };

          clientId = lib.mkOption {
            type = lib.types.str;
            description = "OIDC client ID.";
          };
        };
      };

      config = lib.mkIf cfg.enable {
        age.secrets = {
          clumbo-dnd-oidc-secret.rekeyFile = ./secrets/oidc-client-secret.age;
          clumbo-dnd-tunnel.rekeyFile = ./secrets/tunnel-credentials.age;
        };

        users = {
          users.clumbo-dnd = {
            isSystemUser = true;
            group = "clumbo-dnd";
          };
          groups.clumbo-dnd = { };
        };

        systemd = {
          # setgid: dumps inherit the backup user's group.
          tmpfiles.rules = [ "d ${dumpDir} 2750 clumbo-dnd containers -" ];

          services.clumbo-dnd = {
            description = "Clumbo DnD server";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" ];
            environment = {
              HOST = "127.0.0.1";
              PORT = toString cfg.port;
              DATA_DIR = stateDir;
              PUBLIC_URL = "https://${cfg.hostname}";
              OIDC_ISSUER = cfg.oidc.issuer;
              OIDC_CLIENT_ID = cfg.oidc.clientId;
              OIDC_CLIENT_SECRET_FILE = "%d/oidc-client-secret";
            };
            serviceConfig = hardening // {
              ExecStart = lib.getExe app;
              LoadCredential = "oidc-client-secret:${config.age.secrets.clumbo-dnd-oidc-secret.path}";
              User = "clumbo-dnd";
              Group = "clumbo-dnd";
              StateDirectory = "clumbo-dnd";
              StateDirectoryMode = "0700";
              Restart = "on-failure";
              RestartSec = 5;
            };
          };

          services.clumbo-dnd-db-dump = {
            description = "Dump the clumbo-dnd database";
            unitConfig.OnFailure = "alert-failure@clumbo-dnd-db-dump.service";
            before = [ "restic-backups-service-data.service" ];
            serviceConfig = hardening // {
              Type = "oneshot";
              User = "clumbo-dnd";
              Group = "clumbo-dnd";
              StateDirectory = "clumbo-dnd";
              StateDirectoryMode = "0700";
              UMask = "0027";
              ReadWritePaths = [ dumpDir ];
              ExecStart = lib.getExe dump;
            };
          };

          timers.clumbo-dnd-db-dump = {
            description = "Daily clumbo-dnd database dump";
            # Ahead of the 03:00 restic run.
            timerConfig = {
              OnCalendar = "02:45";
              Persistent = true;
            };
            wantedBy = [ "timers.target" ];
          };
        };

        # A live copy of the WAL database can tear; the dump cannot.
        blizzard.backup.jobs.service-data.dumpPaths = [ dumpDir ];

        services.cloudflared = {
          enable = true;
          tunnels.${cfg.tunnelId} = {
            credentialsFile = config.age.secrets.clumbo-dnd-tunnel.path;
            ingress.${cfg.hostname} = "http://127.0.0.1:${toString cfg.port}";
            default = "http_status:404";
          };
        };
      };
    };
}
