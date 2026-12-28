{ config, inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      inherit (pkgs) lib;
      home =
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
              programs = {
                claude.enable = true;
                ai = {
                  rules.shared = pkgs.writeText "shared.md" "A rule for every harness.";
                  env.MODEL_REGION = "eu-north-1";
                  mcpServers = {
                    tickets = {
                      command = "tickets-mcp";
                      args = [ "--all" ];
                      approve = [
                        "delete*"
                        "put*"
                      ];
                      claude.args = [ "--some" ];
                      pi.lifecycle = "lazy";
                    };
                    reader = {
                      command = "reader-mcp";
                      approve = false;
                    };
                  };
                };
                pi.rules.pi-only = pkgs.writeText "pi-only.md" "A rule for pi.";
                pi.mcp.settings.approveTools = "destructive";
                claude.rules.claude-only = pkgs.writeText "claude-only.md" "A rule for Claude Code.";
              };
            }
          ];
        }).config;
      script = name: lib.escapeShellArg home.home.activation.${name}.data;
    in
    {
      checks.ai-shared =
        pkgs.runCommand "ai-shared-test"
          {
            nativeBuildInputs = [ pkgs.jq ];
            pi = script "piSettings";
            piMcp = script "piMcpAdapter";
            claude = script "claudeSettings";
            piEnv = home.programs.pi.env.MODEL_REGION;
          }
          ''
            export HOME=$PWD/home
            mkdir -p "$HOME/.pi/agent"

            # Rules: the shared one reaches both, and each harness keeps its own.
            agents=$(grep -o '/nix/store/[^ ]*-pi-agents.md' <<<"$pi")
            grep -q 'A rule for every harness.' "$agents"
            grep -q 'A rule for pi.' "$agents"
            ! grep -q 'Claude Code' "$agents"
            grep -q '/home/test/.claude/rules/shared-do-not-delete.md' <<<"$claude"
            grep -q '/home/test/.claude/rules/claude-only-do-not-delete.md' <<<"$claude"
            ! grep -q 'pi-only' <<<"$claude"

            # Env: pi's wrapper exports it, Claude Code's settings carry it.
            [ "$piEnv" = eu-north-1 ]
            settings=$(grep -o '/nix/store/[^ ]*-claude-settings.json' <<<"$claude")
            jq -e '.env.MODEL_REGION == "eu-north-1"' "$settings"

            # MCP servers: one definition, each harness's own fields and its own way to ask first.
            echo '{"mcpServers": {"old": {"command": "old-mcp"}}, "settings": {"kept": true}}' >"$HOME/.pi/agent/mcp-adapter.json"
            read -r merge config < <(grep -o '/nix/store/[^ ]*/bin/pi-merge-mcp-adapter [^ ]*' <<<"$piMcp")
            "$merge" "$config"
            jq -e '.settings == {"kept": true, "approveTools": "destructive"} and .mcpServers.old.command == "old-mcp"' "$HOME/.pi/agent/mcp-adapter.json"
            jq -e '.mcpServers.tickets == {"command": "tickets-mcp", "args": ["--all"], "approveTools": ["delete*", "put*"], "lifecycle": "lazy"}' "$HOME/.pi/agent/mcp-adapter.json"
            jq -e '.mcpServers.reader == {"command": "reader-mcp", "approveTools": false}' "$HOME/.pi/agent/mcp-adapter.json"

            read -r merge servers < <(grep -o '/nix/store/[^ ]*/bin/claude-merge-mcp-servers [^ ]*' <<<"$claude")
            "$merge" "$servers"
            jq -e '.mcpServers == {"tickets": {"command": "tickets-mcp", "args": ["--some"]}, "reader": {"command": "reader-mcp"}}' "$HOME/.claude.json"
            jq -e '.permissions.ask == ["mcp__tickets__delete*", "mcp__tickets__put*"]' "$settings"
            jq -e '.permissions.allow | index("mcp__reader__*") != null and index("Read") != null' "$settings"
            touch $out
          '';
    };
}
