{ config, inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      inherit (pkgs) lib;
      home =
        module:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            config.flake.modules.homeManager.ai
            {
              home = {
                username = "test";
                homeDirectory = "/home/test";
                stateVersion = "25.05";
              };
            }
            module
          ];
        }).config;
      plain = home { programs.claude.enable = true; };
      # What a downstream flake does: its own settings beside the module's.
      extended = home {
        programs.claude = {
          enable = true;
          package = null;
          settings = {
            model = "sonnet";
            effortLevel = null;
            hooks.SessionStart = [
              {
                hooks = [
                  {
                    type = "command";
                    command = "echo extra";
                  }
                ];
              }
            ];
            permissions.allow = [ "Bash(extra:*)" ];
          };
          rules.extra = pkgs.writeText "extra.md" "An extra rule.";
          commands.hello = pkgs.writeText "hello.md" "Say hello.";
          mcpServers.extra.command = "extra-mcp";
        };
      };
      off = home { };
      script = cfg: lib.escapeShellArg cfg.home.activation.claudeSettings.data;
      names = cfg: lib.concatStringsSep " " (map lib.getName cfg.home.packages);
    in
    {
      checks.claude =
        pkgs.runCommand "claude-test"
          {
            nativeBuildInputs = [ pkgs.jq ];
            plain = script plain;
            extended = script extended;
          }
          ''
            settings() { grep -o '/nix/store/[^ ]*-claude-settings.json' <<<"$1"; }

            # The module alone: its defaults, its hooks, Claude Code installed.
            jq -e '.model == "claude-opus-5-5" and .effortLevel == "medium" and .permissions.defaultMode == "auto"' "$(settings "$plain")"
            jq -e '.hooks | keys == ["SessionEnd", "SessionStart", "UserPromptSubmit", "WorktreeCreate", "WorktreeRemove"]' "$(settings "$plain")"
            grep -q 'engineering-standards-do-not-delete.md' <<<"$plain"
            ! grep -q 'merge-mcp-servers' <<<"$plain"
            [[ " ${names plain} " == *" claude-code "* ]]

            # Set from outside: scalars replace, a null removes, lists add up.
            file=$(settings "$extended")
            jq -e '.model == "sonnet" and (has("effortLevel") | not) and .tui == "fullscreen"' "$file"
            jq -e '[.hooks.SessionStart[].hooks[].command] | length == 3 and any(. == "echo extra")' "$file"
            jq -e '.permissions.allow | index("Read") != null and index("Bash(extra:*)") != null' "$file"
            grep -q '/home/test/.claude/rules/extra-do-not-delete.md' <<<"$extended"
            grep -q '/home/test/.claude/commands/hello.md' <<<"$extended"
            [[ " ${names extended} " != *" claude-code "* ]]

            # MCP servers join the file Claude Code keeps its own state in.
            export HOME=$PWD/home
            mkdir -p "$HOME"
            echo '{"oauth": "kept", "mcpServers": {"old": {"command": "old-mcp"}}}' >"$HOME/.claude.json"
            read -r merge servers < <(grep -o '/nix/store/[^ ]*/bin/claude-merge-mcp-servers [^ ]*' <<<"$extended")
            "$merge" "$servers" && "$merge" "$servers"
            jq -e '.oauth == "kept" and .mcpServers.old.command == "old-mcp" and .mcpServers.extra.command == "extra-mcp"' "$HOME/.claude.json"

            # Off by default: a home with the ai module gets nothing of Claude Code.
            ${lib.optionalString (off.home.activation ? claudeSettings) "exit 1"}
            touch $out
          '';
    };
}
