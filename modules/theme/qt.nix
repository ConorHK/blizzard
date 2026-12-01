{ inputs, ... }:
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.lib.stylix) colors;
      inherit (config.stylix) fonts icons;
      size = toString fonts.sizes.applications;
      style = "kvantum";

      template =
        name: extension:
        colors {
          template = builtins.readFile "${inputs.stylix}/modules/qt/${name}";
          inherit extension;
        };

      qtct = pkgs.writeText "qtct.conf" (
        lib.generators.toINI { } {
          Appearance = {
            custom_palette = true;
            icon_theme = icons.dark;
            standard_dialogs = "default";
            inherit style;
          };
          Fonts = {
            fixed = ''"${fonts.monospace.name},${size}"'';
            general = ''"${fonts.sansSerif.name},${size}"'';
          };
        }
      );
      kvantum = pkgs.writeText "kvantum.kvconfig" (
        lib.generators.toINI { } {
          Applications = { };
          General.theme = "Base16Kvantum";
        }
      );
    in
    {
      # Stylix leaves the style unset under qt5ct.
      qt.style = lib.mkForce style;

      homeEnv.files = {
        ".config/qt5ct/qt5ct.conf" = qtct;
        ".config/qt6ct/qt6ct.conf" = qtct;
        ".config/Kvantum/kvantum.kvconfig" = kvantum;
        ".config/Kvantum/Base16Kvantum/Base16Kvantum.kvconfig" = template "kvconfig.mustache" ".kvconfig";
        ".config/Kvantum/Base16Kvantum/Base16Kvantum.svg" = template "kvantum.svg.mustache" ".svg";
      };

      # Programs a user service starts take the Qt theme too.
      environment.etc."environment.d/20-qt.conf".text = ''
        QT_QPA_PLATFORMTHEME=${config.qt.platformTheme}
        QT_STYLE_OVERRIDE=${style}
      '';
    };
}
