{ config, inputs, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (pkgs) lib;
      pi = inputs.pi.packages.${system}.default;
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
                ai.hooks.PreToolUse = [
                  {
                    matcher = "Bash|mcp__.*";
                    command = "guard --strict";
                    timeout = 5;
                  }
                ];
                ai.hooks.PostToolUse = [
                  {
                    command = "after";
                    async = true;
                  }
                ];
              };
            }
          ];
        }).config;
    in
    {
      checks.ai-hooks =
        pkgs.runCommand "ai-hooks-test"
          {
            nativeBuildInputs = [
              pkgs.nodejs-slim_24
              pkgs.jq
            ];
            PI_BIN = "${pi}/bin/pi";
            manifest = home.home.file.".pi/agent/ai-hooks.json".source;
            adapter = home.home.file.".pi/agent/extensions/ai-hooks.ts".source;
            claude = lib.escapeShellArg home.home.activation.claudeSettings.data;
          }
          ''
            export HOME=$PWD/home
            mkdir -p "$HOME" bin

            # The adapter, against a stand-in pi and the real one.
            cp -r ${../../../../../modules/home/core/cli/ai/hooks} hooks
            cp ${./hooks-test.ts} hooks.test.ts
            cp ${./hooks-fake-provider.ts} fake-provider.ts
            ln -s ${pi}/lib/pi/node_modules node_modules
            node --test hooks.test.ts
            cmp "$adapter" hooks/pi-adapter.ts

            # One definition, two renderings.
            jq -e '.PreToolUse == [{"command": "guard --strict", "matcher": "Bash|mcp__.*", "timeout": 5}]' "$manifest"
            jq -e '.PostToolUse == [{"command": "after", "async": true}]' "$manifest"
            jq -e '[.SessionStart[].interactive] == [true, true] and [.UserPromptSubmit[].interactive] == [true, true] and (.SessionEnd | length) == 1' "$manifest"
            settings=$(grep -o '/nix/store/[^ ]*-claude-settings.json' <<<"$claude")
            jq -e '.hooks.PreToolUse == [{"matcher": "Bash|mcp__.*", "hooks": [{"type": "command", "command": "export AI_HARNESS=claude; guard --strict", "timeout": 5}]}]' "$settings"
            jq -e '.hooks.PostToolUse[0].hooks[0] == {"type": "command", "command": "export AI_HARNESS=claude; after", "async": true}' "$settings"
            jq -e '.hooks | keys == ["PostToolUse", "PreToolUse", "SessionEnd", "SessionStart", "UserPromptSubmit", "WorktreeCreate", "WorktreeRemove"]' "$settings"

            # The session label hook, as each harness runs it, with a stand-in hc.
            printf '#!/bin/sh\necho "$*" >> %s/hc.log\n' "$PWD" >bin/hc
            chmod +x bin/hc
            export PATH=$PWD/bin:$PATH HC_TERMINAL_ID=t7
            event='{"hook_event_name": "SessionStart", "session_id": "abc", "transcript_path": "/sessions/abc.jsonl"}'
            label=$(jq -r '.SessionStart[0].command' "$manifest")
            AI_HARNESS=pi "$label" <<<"$event"
            byClaude=$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$settings")
            sh -c "$byClaude" <<<"$event"
            # A print run borrows the terminal, so it leaves the label alone.
            CLAUDE_CODE_ENTRYPOINT=sdk-cli sh -c "$byClaude" <<<"$event"
            HC_TERMINAL_ID= AI_HARNESS=pi "$label" <<<"$event"
            printf 'label t7 pi.session=/sessions/abc.jsonl\nlabel t7 claude.session=abc\n' | cmp - hc.log

            # The note hook as packaged: only a note keeps the run from starting.
            note=$(jq -r '.UserPromptSubmit[0].command' "$manifest")
            prompt() { jq -n --arg prompt "$1" '{prompt: $prompt}' | "$note"; }
            prompt '<hc from="t7 review">FYI: main moved</hc>' | jq -e '. == {continue: false, stopReason: "Note from t7 review kept, no run started."}'
            [ -z "$(prompt '<hc from="t7 review">Review x.rs</hc>')" ]
            touch $out
          '';
    };
}
