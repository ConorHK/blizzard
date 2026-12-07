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
      pkgs,
      ...
    }:
    let
      cfg = config.programs.ogham.claude;
      enabled = config.programs.ogham.enable && cfg.enable;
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
          inherit (pkgs.formats.json { }) type;
          readOnly = true;
          default = lib.optionalAttrs enabled {
            hooks = lib.genAttrs [ "SessionStart" "UserPromptSubmit" "Stop" "SessionEnd" ] (_: hook);
            permissions.allow = [
              "Skill(task)"
              "Bash(ogham-claude:*)"
            ];
          };
          description = "Claude Code settings that run the ogham hooks. Whatever writes settings.json adds them to its own.";
        };
      };

      config = lib.mkIf enabled {
        home.packages = [ claude-ogham ];
        # Claude Code only: pi has the ogham_task tool and /task.
        home.file.".claude/skills/task/SKILL.md".source = ./ogham/SKILL.md;
      };
    };
}
