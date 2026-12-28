_: {
  flake.modules.nixos.lockdown =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.lockdown;
      alerts = config.blizzard.alerts;
      host = config.networking.hostName;
      tailscale = config.services.tailscale.enable;
      tailscaleSsh = lib.boolToString (config.blizzard.tailscaleSsh or false);

      lockdown = pkgs.writeShellApplication {
        name = "lockdown";
        runtimeInputs = [
          alerts.send
          pkgs.coreutils
          pkgs.jq
          pkgs.systemd
        ]
        ++ lib.optional tailscale config.services.tailscale.package;
        runtimeEnv = {
          LOCKDOWN_FLAG = cfg.flag;
          LOCKDOWN_TAILSCALE = lib.boolToString tailscale;
          LOCKDOWN_TAILSCALE_SSH = tailscaleSsh;
          LOCKDOWN_SSHD = lib.boolToString config.services.openssh.enable;
        };
        text = builtins.readFile ./lockdown.sh;
      };

      listener = pkgs.writeShellApplication {
        name = "lockdown-listen";
        runtimeInputs = [
          lockdown
          pkgs.coreutils
          pkgs.curl
          pkgs.jq
        ];
        runtimeEnv = {
          LOCKDOWN_TOPIC_FILE = alerts.topicFile;
          LOCKDOWN_ENDPOINT = alerts.endpoint;
          LOCKDOWN_HOST = host;
        };
        text = builtins.readFile ./lockdown-listen.sh;
      };
    in
    {
      options.blizzard.lockdown.flag = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/lockdown/active";
        readOnly = true;
        description = "Present while the host is locked down; it survives reboots.";
      };

      config = {
        environment.systemPackages = [ lockdown ];

        systemd.services = {
          lockdown-listen = {
            description = "Act on lockdown buttons in ntfy alerts";
            wantedBy = [ "multi-user.target" ];
            after = [
              "network-online.target"
              "agenix-install-secrets.service"
            ];
            wants = [ "network-online.target" ];
            serviceConfig = {
              ExecStart = lib.getExe listener;
              Restart = "always";
              RestartSec = 10;
              StateDirectory = "lockdown-listen";
            };
          };

          lockdown-boot = {
            description = "Keep a locked down host locked after boot";
            wantedBy = [ "multi-user.target" ];
            before = [
              "getty@tty1.service"
              "greetd.service"
            ];
            unitConfig.ConditionPathExists = cfg.flag;
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.coreutils}/bin/touch /run/agetty.autologged";
            };
          };

          sshd = lib.mkIf config.services.openssh.enable {
            unitConfig.ConditionPathExists = "!${cfg.flag}";
          };

          tailscaled-set = lib.mkIf tailscale {
            postStart = ''
              if [ -e ${cfg.flag} ]; then
                ${lib.getExe config.services.tailscale.package} set --ssh=false
              fi
            '';
          };
        };
      };
    };
}
