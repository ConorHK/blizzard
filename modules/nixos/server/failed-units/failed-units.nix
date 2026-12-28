_: {
  flake.modules.nixos.failed-units =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      check = pkgs.writeShellApplication {
        name = "failed-units-check";
        runtimeInputs = [
          config.blizzard.alerts.send
          pkgs.coreutils
          pkgs.systemd
        ];
        text = builtins.readFile ./check.sh;
      };
    in
    {
      systemd = {
        services.failed-units = {
          description = "Alert on failed units with no OnFailure hook";
          unitConfig.OnFailure = "alert-failure@%n";
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "failed-units";
            ExecStart = lib.getExe check;
          };
        };
        timers.failed-units = {
          description = "Hourly failed unit check";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "15min";
            OnUnitActiveSec = "1h";
          };
        };
      };
    };
}
