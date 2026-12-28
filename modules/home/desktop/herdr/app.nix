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
      inherit (inputs.self.packages.${pkgs.stdenv.hostPlatform.system}) herdr-app herdr-core;
    in
    {
      options.programs.herdr-app.keyFiles = lib.mkOption {
        type = with lib.types; listOf path;
        default = [ ];
        description = "JSON files of each section's keys and their commands, merged into keys.json.";
      };

      config = {
        home.packages = [
          herdr-app
          herdr-core
        ];

        xdg.configFile = {
          "herdr-core/config.toml".source = ./herdr-core.toml;

          # Linked per file, since the app writes type files into mod folders.
          "herdr-app/mods/bsp/main.js".source = ./bsp/main.js;
          "herdr-app/mods/bsp/mod.json".source = ./bsp/mod.json;
          "herdr-app/mods/workers/main.js".source = ./workers/main.js;
          "herdr-app/mods/workers/mod.json".source = ./workers/mod.json;
          "herdr-app/mods/spacer/main.js".source = ./spacer/main.js;
          "herdr-app/mods/spacer/mod.json".source = ./spacer/mod.json;

          "herdr-app/keys.json".source =
            pkgs.runCommand "herdr-keys.json" { nativeBuildInputs = [ pkgs.jq ]; }
              ''
                jq --slurp 'reduce .[] as $keys ({}; . * $keys)' ${
                  lib.concatMapStringsSep " " (file: "${file}") config.programs.herdr-app.keyFiles
                } > $out
              '';
        };

        # The app has no prefix chords, so herdr prefix binds move to alt.
        # ctrl-left and ctrl-right stay out of the terminal keys, so pane.go wins in terminals.
        programs.herdr-app.keyFiles = [
          ./keys.json
        ]
        # keys.json replaces the built-in keymap, which holds the cmd keys.
        ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin ./keys-darwin.json;
      };
    };
}
