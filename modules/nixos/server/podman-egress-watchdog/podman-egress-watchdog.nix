_: {
  flake.modules.nixos.podman-egress-watchdog =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # aardvark-dns shares each rootless netns, so probing it tests
      # container egress. leprechaun 2026-09-17: that netns lost its
      # default route on a wifi flap and every container went dark.
      probe = pkgs.writeShellApplication {
        name = "podman-egress-probe";
        runtimeInputs = [
          config.blizzard.alerts.send
          pkgs.coreutils
          pkgs.iproute2
          pkgs.iputils
          pkgs.procps
          pkgs.util-linux
        ];
        text = builtins.readFile ./probe.sh;
      };
    in
    {
      systemd.services.podman-egress-watchdog = {
        description = "Probe rootless podman netns egress";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe probe;
          StateDirectory = "podman-egress-watchdog";
          ReadWritePaths = [ config.blizzard.alerts.spoolDir ];
          ProtectSystem = "strict";
          PrivateTmp = true;
          NoNewPrivileges = true;
        };
      };

      systemd.timers.podman-egress-watchdog = {
        description = "Probe rootless podman netns egress every 5 minutes";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "5min";
          OnUnitActiveSec = "5min";
          Persistent = true;
        };
      };

      environment.systemPackages = [ probe ];
    };
}
