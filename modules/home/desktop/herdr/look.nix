{ inputs, ... }:
{
  flake.modules.homeManager.herdr =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (inputs.self.packages.${pkgs.stdenv.hostPlatform.system}) creeper-otf creeper-ttf;
      home = "${config.xdg.configHome}/herdr-app";

      look = {
        theme = "alduin";
        font = "creeper";
        # Creeper is a 15px font; other sizes draw blank or blurred.
        font_size = 15;
      };

      # macOS draws no bitmap-only fonts, so it gets the traced outlines.
      font =
        if pkgs.stdenv.hostPlatform.isDarwin then
          {
            dir = "${creeper-ttf}/share/fonts/truetype";
            ext = "ttf";
          }
        else
          {
            dir = "${creeper-otf}/share/fonts/opentype";
            ext = "otf";
          };
      fontFile = style: {
        name = "herdr-app/fonts/creeper-${style}.${font.ext}";
        value.source = "${font.dir}/creeper-${style}.${font.ext}";
      };
    in
    {
      # The home layout, its mods' prefix and the sidebar text, for modules that build on them.
      lib.herdr = {
        home = "creeper";
        prefix = "creeper-";
        text = {
          inherit (look) font;
          size = look.font_size;
        };
      };

      xdg.configFile = {
        "herdr-app/themes/alduin.json".source = inputs.self.lib.themed pkgs ./alduin.json;
      }
      // lib.listToAttrs (
        map fontFile [
          "regular"
          "bold"
        ]
      );

      # The app writes settings.json from its Settings screen, so merge into it.
      # App screens and toasts draw at sizes creeper lacks, so they keep the default font.
      home.activation.herdrLook = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [[ ! -v DRY_RUN ]]; then
          settings=${home}/settings.json
          mkdir -p ${home}
          { cat "$settings" 2>/dev/null || echo '{}'; } \
            | ${lib.getExe pkgs.jq} '. + ${builtins.toJSON look} | del(.ui_font)' > "$settings.new"
          mv "$settings.new" "$settings"
        fi
      '';

      # Shipped mods exist only once the app has run, so clone them at switch time.
      home.activation.herdrCreeper = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run ${pkgs.python3.interpreter} -I ${./creeper.py} ${home} ${look.font}
      '';
    };
}
