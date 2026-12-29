{ config, ... }:
let
  inherit (config.flake.wrappers.eww) install;
in
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      eww = lib.getExe config.wrappers.eww.wrapper;
      open = pkgs.writeShellApplication {
        name = "sidebar-open";
        runtimeInputs = [
          config.wrappers.eww.wrapper
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.jq
        ];
        runtimeEnv.SIDEBAR_OUTPUT = toString config.wrappers.eww.output;
        text = builtins.readFile ./sidebar-open.sh;
      };
    in
    {
      imports = [ install ];
      wrappers.eww.enable = true;

      systemd.user = {
        services = {
          sidebar = {
            description = "eww sidebar";
            after = [ "graphical-session.target" ];
            partOf = [ "graphical-session.target" ];
            wantedBy = [ "graphical-session.target" ];
            unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
            # The sidebar's click commands and hyprctl come from the session's PATH.
            enableDefaultPath = false;
            serviceConfig = {
              ExecStart = "${eww} daemon --no-daemonize";
              ExecStartPost = lib.getExe open;
              ExecStop = "${eww} kill";
              Restart = "on-failure";
            };
          };

          sidebar-flake-refresh = {
            description = "Poll sidebar flake module";
            requisite = [ "sidebar.service" ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "-${eww} poll flake";
            };
          };
        };

        paths.sidebar-flake-refresh = {
          description = "Refresh sidebar flake status on system switch";
          partOf = [ "sidebar.service" ];
          wantedBy = [ "sidebar.service" ];
          pathConfig.PathChanged = "/run/current-system";
        };
      };
    };
}
