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
            cp -r ${./ogham} $out/lib/claude/ogham
            cp -r ${../pi/ogham} $out/lib/pi/ogham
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
      settingsFormat = pkgs.formats.json { };
      # Both harnesses write the same notes and wins, so what pi's ogham is told holds here too.
      shared =
        lib.filterAttrs
          (
            name: _:
            lib.elem name [
              "curate"
              "winGuidance"
              "artifactRules"
              "askOnStart"
              "taskSource"
            ]
          )
          (
            lib.optionalAttrs (
              options.programs ? pi && options.programs.pi ? ogham
            ) config.programs.pi.ogham.settings
          );
      inherit (topLevel.inputs.self.packages.${pkgs.stdenv.hostPlatform.system}) claude-ogham;
      hook = [
        {
          hooks = [
            {
              type = "command";
              command = "${lib.getExe claude-ogham} hook";
            }
          ];
        }
      ];
    in
    {
      options.programs.ogham.claude = {
        enable = lib.mkEnableOption "ogham tasks in Claude Code sessions";

        settings = lib.mkOption {
          inherit (settingsFormat) type;
          default = { };
          example = {
            model = "sonnet";
            winGuidance = "Tie each win to a team goal.";
          };
          description = "Contents of ~/.claude/ogham.json: model (a Claude Code model name for the side model), claude (its executable), curate, winGuidance, artifactRules, askOnStart, taskSource. All but the first two default to programs.pi.ogham.settings.";
        };

      };

      config = lib.mkIf enabled (
        lib.mkMerge [
          {
            programs.ogham.claude.settings = lib.mapAttrs (_: lib.mkDefault) ({ model = "haiku"; } // shared);
            home.packages = [ claude-ogham ];
            # Claude Code only: pi has the ogham_task tool and /task.
            home.file = {
              ".claude/skills/task/SKILL.md".source = ./ogham/SKILL.md;
              ".claude/ogham.json".source = settingsFormat.generate "claude-ogham.json" cfg.settings;
            };
          }
          # Modules that load ogham without Claude Code, such as its test, lack this option.
          (lib.optionalAttrs (options.programs ? claude) {
            programs.claude.settings = {
              hooks = lib.genAttrs [ "SessionStart" "UserPromptSubmit" "Stop" "SessionEnd" ] (_: hook);
              permissions.allow = [
                "Skill(task)"
                "Bash(ogham-claude:*)"
              ];
            };
          })
        ]
      );
    };
}
