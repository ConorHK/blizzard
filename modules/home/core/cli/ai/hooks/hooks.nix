topLevel: {
  # A feature both harnesses should have is one hook here: Claude Code runs it from its settings, pi from an adapter extension.
  flake.modules.homeManager.ai =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.ai;
      inherit (topLevel.config.flake.lib) mergeJson;
      script =
        name:
        pkgs.writeShellApplication {
          name = "ai-${name}";
          runtimeInputs = [ pkgs.jq ];
          text = builtins.readFile ./${name}.sh;
        };
    in
    {
      options.programs.ai = {
        hookFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          example = lib.literalExpression "[ ./guard-hooks.json ]";
          description = "JSON files of hooks by event (SessionStart, UserPromptSubmit, PreToolUse, PostToolUse, Stop, SessionEnd) that every harness runs. Each hook has a command, which gets the event as JSON on stdin as a Claude Code hook does, and optional matcher, async, interactive and timeout.";
        };
        hooksFile = lib.mkOption {
          type = lib.types.path;
          readOnly = true;
          internal = true;
          default = mergeJson pkgs "ai-hooks.json" {
            fragments = cfg.hookFragments;
            filter = ./check.jq;
          };
          description = "The shared hooks, merged and checked, for each harness to render.";
        };
      };

      config = {
        programs = {
          # These call hc and the herdr-* commands from PATH or read what hc types, and do nothing on a host without them.
          ai.hookFragments = lib.mkBefore [ ./herdr.json ];
          claude.settingsFragments = [
            (mergeJson pkgs "claude-ai-hooks.json" {
              fragments = [ cfg.hooksFile ];
              filter = ./claude.jq;
            })
          ];
          pi.extensions.ai-hooks = ./pi-adapter.ts;
        };
        home = {
          packages = map script [
            "session-label"
            "workspace-guard"
            "hc-note"
            "tab-name"
            "canvas-clear"
          ];
          file.".pi/agent/ai-hooks.json".source = cfg.hooksFile;
        };
      };
    };
}
