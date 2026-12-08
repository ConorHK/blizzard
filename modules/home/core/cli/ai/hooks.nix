{ lib, ... }:
let
  # The events both harnesses have. Claude Code's own (WorktreeCreate, Notification) go in programs.claude.settings.
  events = [
    "SessionStart"
    "UserPromptSubmit"
    "PreToolUse"
    "PostToolUse"
    "Stop"
    "SessionEnd"
  ];
in
{
  # A feature both harnesses should have is one hook here: Claude Code runs it from its settings, pi from an adapter extension.
  flake.modules.homeManager.ai =
    { config, pkgs, ... }:
    let
      cfg = config.programs.ai.hooks;
      set = lib.filterAttrs (_: hooks: hooks != [ ]) cfg;
      hook = lib.types.submodule {
        options = {
          command = lib.mkOption {
            type = lib.types.str;
            description = "Shell command. It gets the event as JSON on stdin, as a Claude Code hook does, and AI_HARNESS names the harness that runs it.";
          };
          matcher = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "Bash|mcp__.*";
            description = "Pattern the whole tool name must match, in Claude Code's names; for the tool events.";
          };
          async = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Start the hook and do not wait for it or read its reply.";
          };
          interactive = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Run only in a session a person sits at: not in print runs or subagents, which borrow a terminal.";
          };
          timeout = lib.mkOption {
            type = lib.types.nullOr lib.types.ints.positive;
            default = null;
            description = "Seconds before the hook is stopped; each harness has its own default.";
          };
        };
      };
      # Null and false fields are the defaults, so they stay out of both renderings.
      extras = entry: lib.filterAttrs (_: value: value != null && value != false) entry;
      claudeHook =
        entry:
        lib.optionalAttrs (entry.matcher != null) { inherit (entry) matcher; }
        // {
          hooks = [
            (
              {
                type = "command";
                command =
                  lib.optionalString entry.interactive ''[ "$CLAUDE_CODE_ENTRYPOINT" = sdk-cli ] && exit 0; ''
                  + "export AI_HARNESS=claude; ${entry.command}";
              }
              // extras { inherit (entry) async timeout; }
            )
          ];
        };
      script =
        name:
        pkgs.writeShellApplication {
          name = "ai-${name}";
          runtimeInputs = [ pkgs.jq ];
          text = builtins.readFile ./hooks/${name}.sh;
        };
      # These call hc and the herdr-* commands from PATH or read what hc types, and do nothing on a host without them.
      herdr = name: {
        command = lib.getExe (script name);
        interactive = true;
      };
    in
    {
      options.programs.ai.hooks = lib.genAttrs events (
        event:
        lib.mkOption {
          type = lib.types.listOf hook;
          default = [ ];
          description = "Hooks every harness runs at ${event}.";
        }
      );

      config = {
        programs = {
          ai.hooks = {
            SessionStart = [
              (herdr "session-label")
              (herdr "workspace-guard")
            ];
            UserPromptSubmit = [
              (herdr "hc-note")
              (herdr "tab-name")
            ];
            SessionEnd = [ (herdr "canvas-clear") ];
          };
          claude.settings.hooks = lib.mapAttrs (_: map claudeHook) set;
          pi.extensions.ai-hooks = ./hooks/pi-adapter.ts;
        };
        home.file.".pi/agent/ai-hooks.json".source = (pkgs.formats.json { }).generate "ai-hooks.json" (
          lib.mapAttrs (_: map extras) set
        );
      };
    };
}
