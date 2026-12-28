topLevel: {
  perSystem =
    { lib, pkgs, ... }:
    {
      # Keeps the source layout, since main.ts imports the modules it shares with the pi extension by relative path.
      packages.claude-ogham =
        pkgs.runCommand "claude-ogham"
          {
            nativeBuildInputs = [ pkgs.makeWrapper ];
            meta.mainProgram = "ogham-claude";
          }
          ''
            mkdir -p $out/lib/claude $out/lib/pi
            cp -r ${../ogham} $out/lib/claude/ogham
            cp -r ${../../pi/ogham} $out/lib/pi/ogham
            makeWrapper ${lib.getExe pkgs.nodejs-slim_24} $out/bin/ogham-claude \
              --add-flags $out/lib/claude/ogham/main.ts
          '';
    };

  flake.modules.homeManager.ogham =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.ogham.claude;
      enabled = config.programs.ogham.enable && cfg.enable;
      inherit (topLevel.config.flake.lib) mergeJson;
      # Both harnesses write the same notes and wins, so what pi's ogham is told holds here too.
      piFragments = lib.optionals (
        options.programs ? pi && options.programs.pi ? ogham
      ) config.programs.pi.ogham.settingsFragments;
      shared = mergeJson pkgs "claude-ogham-shared.json" {
        fragments = piFragments;
        filter = ./shared.jq;
      };
      inherit (topLevel.inputs.self.packages.${pkgs.stdenv.hostPlatform.system}) claude-ogham;
    in
    {
      options.programs.ogham.claude = {
        enable = lib.mkEnableOption "ogham tasks in Claude Code sessions";

        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          example = lib.literalExpression "[ ./ogham.json ]";
          description = "JSON files merged into ~/.claude/ogham.json: model (a Claude Code model name for the side model), claude (its executable), curate, winGuidance, artifactRules, askOnStart, taskSource. All but the first two default to what pi's ogham is told.";
        };
      };

      config = lib.mkIf enabled (
        lib.mkMerge [
          {
            programs.ogham.claude.settingsFragments = lib.mkBefore (
              [ ./defaults.json ] ++ lib.optional (piFragments != [ ]) shared
            );
            home.packages = [ claude-ogham ];
            # Claude Code only: pi has the ogham_task tool and /task.
            home.file = {
              ".claude/skills/task/SKILL.md".source = ../ogham/SKILL.md;
              ".claude/ogham.json".source = mergeJson pkgs "claude-ogham.json" {
                fragments = cfg.settingsFragments;
              };
            };
          }
          # Modules that load ogham without Claude Code, such as its test, lack this option.
          (lib.optionalAttrs (options.programs ? claude) {
            programs.claude.settingsFragments = [ ./settings.json ];
          })
        ]
      );
    };
}
