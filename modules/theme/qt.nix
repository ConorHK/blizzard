{ config, ... }:
let
  inherit (config.flake.lib) fonts themed;
in
{
  flake.modules.nixos.desktop.qt = {
    enable = true;
    platformTheme = "qt5ct";
  };

  flake.modules.homeManager.desktop =
    { pkgs, ... }:
    let
      # Templates taken from Stylix (MIT).
      kvantumTheme = pkgs.runCommandLocal "base16-kvantum" { } ''
        mkdir -p $out/share/Kvantum
        cp -r ${themed pkgs ./kvantum} $out/share/Kvantum/Base16Kvantum
      '';

      qtctSettings = {
        Appearance = {
          custom_palette = true;
          icon_theme = "Tela";
          standard_dialogs = "default";
          style = "kvantum";
        };
        Fonts = {
          fixed = ''"${fonts.monospace},${toString fonts.sizes.applications}"'';
          general = ''"${fonts.sansSerif},${toString fonts.sizes.applications}"'';
        };
      };
    in
    {
      qt = {
        enable = true;
        platformTheme.name = "qtct";
        style.name = "kvantum";
        qt5ctSettings = qtctSettings;
        qt6ctSettings = qtctSettings;
        kvantum = {
          enable = true;
          settings.General.theme = "Base16Kvantum";
          themes = [ kvantumTheme ];
        };
      };
    };
}
