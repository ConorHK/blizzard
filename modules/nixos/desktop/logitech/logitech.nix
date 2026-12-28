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
        restartTriggers = lib.optional hyprland ./hyprland-rules.yaml;
        path = lib.optional hyprland config.programs.hyprland.package;
        serviceConfig = {
          ExecStart = "${pkgs.solaar}/bin/solaar --window=hide";
          Restart = "on-failure";
          RestartSec = 10;
        };
      };
    };
}
