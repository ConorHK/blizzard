{
  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    let
      inherit (config.stylix) cursor;
      theme = "${cursor.package}/share/icons/${cursor.name}";
      # Programs that ask for the "default" cursor theme get this one.
      fallback = pkgs.writeText "index.theme" ''
        [Icon Theme]
        Name=Default
        Comment=Default Cursor Theme
        Inherits=${cursor.name}
      '';
    in
    {
      stylix = {
        cursor = {
          name = "Quintom_Ink";
          package = pkgs.quintom-cursor-theme;
          size = 20;
        };
        icons = {
          enable = true;
          package = pkgs.tela-icon-theme;
          light = "Tela";
          dark = "Tela";
        };
      };

      environment.systemPackages = [
        config.stylix.icons.package
        cursor.package
      ];

      homeEnv = {
        files = {
          ".icons/${cursor.name}" = theme;
          ".icons/default/index.theme" = fallback;
          ".local/share/icons/${cursor.name}" = theme;
          ".local/share/icons/default/index.theme" = fallback;
        };
        sessionVariables = {
          XCURSOR_THEME = cursor.name;
          XCURSOR_SIZE = cursor.size;
        };
      };
    };
}
