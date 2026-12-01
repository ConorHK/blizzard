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
      inherit (config.stylix) cursor fonts icons;
      inherit (fonts) sizes;
      theme = "adw-gtk3";
      font = "${fonts.sansSerif.name} ${toString sizes.applications}";

      template =
        path: extension:
        colors {
          template = builtins.readFile "${inputs.stylix}/modules/${path}";
          inherit extension;
        };
      css = template "gtk/gtk.css.mustache" ".css";
      sourceStyle = template "gtksourceview/template.xml.mustache" ".xml";

      settings = pkgs.writeText "settings.ini" (
        lib.generators.toINI { } {
          Settings = {
            gtk-cursor-theme-name = cursor.name;
            gtk-cursor-theme-size = cursor.size;
            gtk-font-name = font;
            gtk-icon-theme-name = icons.dark;
            gtk-theme-name = theme;
          };
        }
      );
      gtk2 = pkgs.writeText "gtkrc-2.0" ''
        gtk-cursor-theme-name = "${cursor.name}"
        gtk-cursor-theme-size = ${toString cursor.size}
        gtk-font-name = "${font}"
        gtk-icon-theme-name = "${icons.dark}"
        gtk-theme-name = "${theme}"
      '';
    in
    {
      environment.systemPackages = [ pkgs.adw-gtk3 ];

      # GTK reads its stylesheet from the home directory only.
      homeEnv.files = {
        ".config/gtk-3.0/gtk.css" = css;
        ".config/gtk-3.0/settings.ini" = settings;
        ".config/gtk-4.0/gtk.css" = css;
        ".config/gtk-4.0/settings.ini" = settings;
        ".gtkrc-2.0" = gtk2;
      }
      // lib.listToAttrs (
        map
          (version: lib.nameValuePair ".local/share/gtksourceview-${version}/styles/stylix.xml" sourceStyle)
          [
            "2.0"
            "3.0"
            "4"
            "5"
          ]
      );

      programs.dconf.profiles.user.databases = [
        {
          settings = {
            "org/gnome/TextEditor".style-scheme = "stylix";
            "org/gnome/desktop/interface" = {
              color-scheme = "default";
              cursor-size = lib.gvariant.mkInt32 cursor.size;
              cursor-theme = cursor.name;
              document-font-name = "${fonts.sansSerif.name}  ${toString (sizes.applications - 1)}";
              font-name = font;
              gtk-theme = theme;
              icon-theme = icons.dark;
              monospace-font-name = "${fonts.monospace.name} ${toString sizes.applications}";
            };
          };
        }
      ];
    };
}
