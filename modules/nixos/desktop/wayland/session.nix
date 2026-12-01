{
  flake.modules.nixos.desktop =
    { lib, pkgs, ... }:
    {
      environment.systemPackages = lib.attrValues {
        inherit (pkgs)
          brightnessctl
          grim
          hyprpicker
          playerctl
          slurp
          swappy
          swaybg
          wdisplays
          wl-clipboard
          wlr-randr
          wtype
          xdg-utils
          ;
      };

      homeEnv.sessionVariables = {
        NIXOS_OZONE_WL = 1;

        SDL_VIDEODRIVER = "wayland";
        QT_QPA_PLATFORM = "wayland";
        QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
        _JAVA_AWT_WM_NONREPARENTING = "1";
        XDG_SESSION_TYPE = "wayland";
      };

      xdg.portal = {
        config.common = {
          default = [
            "hyprland"
            "gtk"
          ];
          "org.freedesktop.impl.portal.FileChooser" = [ "gtk" ];
        };
        extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
      };

      systemd.user.services.hyprland-session = {
        description = "Hyprland session marker";
        bindsTo = [ "graphical-session.target" ];
        after = [ "graphical-session-pre.target" ];
        before = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        enableDefaultPath = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${pkgs.coreutils}/bin/true";
        };
      };
    };
}
