_: {
  flake.modules.nixos.alerts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.alerts;

      drain = pkgs.writeShellApplication {
        name = "alert-drain";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          findutils
          util-linux
        ];
        runtimeEnv = {
          ALERT_SPOOL = cfg.spoolDir;
          ALERT_ENDPOINT = cfg.endpoint;
        };
        text = builtins.readFile ./alert-drain.sh;
      };
    in
    {
      options.blizzard.alerts = {
        send = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          description = "alert-send <title> <message> [priority] [comma-tags] — queues an alert for the ntfy security topic and tries to deliver it. ALERT_HOST overrides the hostname in the title. ALERT_ACTION=lockdown or unlock adds that button for this host.";
        };

        endpoint = lib.mkOption {
          type = lib.types.str;
          default = "https://ntfy.sh";
          description = "Base URL alerts are POSTed to.";
        };

        topicFile = lib.mkOption {
          type = lib.types.path;
          description = "File sourced for NTFY_TOPIC; override per-call with ALERT_TOPIC_FILE.";
        };

        spoolDir = lib.mkOption {
          type = lib.types.str;
          default = "/var/lib/alert-spool";
          description = "Undelivered alerts wait here. Payloads carry the topic, so this stays root-only, and any sandboxed caller of alert-send needs it in ReadWritePaths.";
        };
      };

      config = {
        systemd.tmpfiles.rules = [ "d ${cfg.spoolDir} 0700 root root -" ];

        systemd = {
          services = {
            "alert-failure@" = {
              description = "Report a failed unit via ntfy";
              serviceConfig = {
                Type = "oneshot";
                ExecStart = "${lib.getExe cfg.send} 'Unit failed' '%i failed — check journalctl -u %i' 4 warning";
              };
            };

            alert-drain = {
              description = "Deliver queued alerts";
              unitConfig.ConditionPathExistsGlob = "${cfg.spoolDir}/*.json";
              serviceConfig = {
                Type = "oneshot";
                ExecStart = lib.getExe drain;
              };
            };
          };
          timers.alert-drain = {
            description = "Retry alerts that could not be delivered";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnBootSec = "1min";
              OnUnitActiveSec = "1min";
            };
          };
        };

        blizzard.alerts.send = pkgs.writeShellApplication {
          name = "alert-send";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.jq
            drain
          ];
          runtimeEnv = {
            ALERT_SPOOL = cfg.spoolDir;
            ALERT_ENDPOINT = cfg.endpoint;
            ALERT_TOPIC_DEFAULT = cfg.topicFile;
            ALERT_HOSTNAME = config.networking.hostName;
          };
          text = builtins.readFile ./alert-send.sh;
        };
      };
    };
}
