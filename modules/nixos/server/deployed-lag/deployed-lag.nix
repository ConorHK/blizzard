_: {
  flake.modules.nixos.deployed-lag =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.deployedLag;

      check = pkgs.writeShellApplication {
        name = "deployed-lag-check";
        runtimeInputs = [
          config.blizzard.alerts.send
          pkgs.coreutils
          pkgs.git
        ];
        text = builtins.readFile ./check.sh;
      };
    in
    {
      options.blizzard.deployedLag = {
        remote = lib.mkOption {
          type = lib.types.str;
          description = "Repository whose deployed branch must follow main.";
        };

        thresholdHours = lib.mkOption {
          type = lib.types.ints.positive;
          default = 12;
          description = "Hours a main commit may wait for promotion.";
        };
      };

      config = {
        environment.systemPackages = [ check ];

        systemd.services.deployed-lag = {
          description = "Alert when deployed stops following main";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          # The watchdog must not fail silently.
          unitConfig.OnFailure = "alert-failure@deployed-lag.service";
          environment.HOME = "/var/lib/deployed-lag";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.escapeShellArgs [
              (lib.getExe check)
              cfg.remote
              (toString cfg.thresholdHours)
            ];
            StateDirectory = "deployed-lag";
            ReadWritePaths = [ config.blizzard.alerts.spoolDir ];
            ProtectSystem = "strict";
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };

        systemd.timers.deployed-lag = {
          description = "Check deployed against main hourly";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "15min";
            OnUnitActiveSec = "1h";
          };
        };
      };
    };
}
