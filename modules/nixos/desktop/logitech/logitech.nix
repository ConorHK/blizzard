{
  flake.modules.nixos.logitech =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      hyprland = config.programs.hyprland.enable;
    in
    {
      hardware.logitech.wireless = {
        enable = true;
        enableGraphical = true;
      };

      blizzard.hyprland.lua.logitech = lib.mkIf hyprland (builtins.readFile ./hyprland.lua);

      wrappers.eww.extraModules = [ "mouse-battery" ];

      environment.etc."solaar/rules.yaml" = lib.mkIf hyprland { source = ./hyprland-rules.yaml; };

      # Solaar reads rules from a fixed path in the home directory.
      systemd.user.tmpfiles.rules = lib.mkIf hyprland [
        "d %h/.config/solaar 0755 - - -"
        "L+ %h/.config/solaar/rules.yaml - - - - /etc/solaar/rules.yaml"
      ];

      systemd.user.services.solaar = {
        description = "solaar";
        after = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
        restartTriggers = [ ./solaar-config.yaml ] ++ lib.optional hyprland ./hyprland-rules.yaml;
        path = lib.optional hyprland config.programs.hyprland.package;
        serviceConfig = {
          # Solaar rewrites its config while it runs, so each start resets it from a writable copy.
          ExecStartPre = "${lib.getExe' pkgs.coreutils "install"} -Dm644 ${./solaar-config.yaml} %h/.config/solaar/config.yaml";
          ExecStart = "${pkgs.solaar}/bin/solaar --window=hide";
          Restart = "on-failure";
          RestartSec = 10;
        };
      };
    };
}
