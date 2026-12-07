{ config, ... }:
let
  inherit (config.flake.lib) fonts themed;
in
{
  flake.modules.homeManager.desktop =
    { pkgs, ... }:
    let
      # Template taken from Stylix (MIT).
      css = themed pkgs ./gtk.css;
    in
    {
      gtk = {
        enable = true;
        font = {
          name = fonts.sansSerif;
          size = fonts.sizes.applications;
        };
        theme = {
          name = "adw-gtk3";
          package = pkgs.adw-gtk3;
        };
        gtk4.theme = {
          name = "adw-gtk3";
          package = pkgs.adw-gtk3;
        };
      };

      xdg.configFile = {
        "gtk-3.0/gtk.css".source = css;
        "gtk-4.0/gtk.css".source = css;
      };
    };
}
