{
  flake.modules.nixos.logitech =
    { pkgs, ... }:
    {
      hardware.logitech.wireless = {
        enable = true;
        enableGraphical = true;
      };

      systemd.user.services.solaar = {
        description = "solaar";
        after = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
        serviceConfig = {
          ExecStart = "${pkgs.solaar}/bin/solaar --window=hide";
          Restart = "on-failure";
          RestartSec = 10;
        };
      };
    };
}
