_: {
  flake.modules.nixos.login-alerts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      watcher = pkgs.writeShellApplication {
        name = "login-alerts";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.systemd
          config.blizzard.alerts.send
        ];
        text = builtins.readFile ./login-alerts.sh;
      };
    in
    {
      systemd.services.login-alerts = {
        description = "Alert on logins";
        wantedBy = [ "multi-user.target" ];
        after = [
          "network-online.target"
          "agenix-install-secrets.service"
        ];
        wants = [ "network-online.target" ];

        unitConfig = {
          # A stale journal cursor replays on restart, so cap a crash loop
          # rather than let it re-alert every 10 seconds forever.
          StartLimitIntervalSec = 300;
          StartLimitBurst = 5;
          OnFailure = "alert-failure@login-alerts.service";
        };

        serviceConfig = {
          ExecStart = lib.getExe watcher;
          Restart = "always";
          RestartSec = 10;
          StateDirectory = "login-alerts";
          ReadWritePaths = [ config.blizzard.alerts.spoolDir ];
          NoNewPrivileges = true;
          ProtectHome = true;
          ProtectSystem = "strict";
        };
      };
    };
}
