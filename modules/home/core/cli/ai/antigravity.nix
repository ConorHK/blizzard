{
  nixpkgs.allowedUnfreePackages = [ "antigravity-cli" ];

  flake.modules.homeManager.ai =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      shared = config.programs.ai;
      cfg = shared.antigravity;
      settingsFormat = pkgs.formats.json { };
      toggle = lib.types.attrsOf (
        lib.types.submodule {
          options.enabled = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether Antigravity gets this one.";
          };
        }
      );
      pick = toggles: lib.filterAttrs (name: _: toggles.${name}.enabled or true);
      rules = pick cfg.rules shared.rules;
      skills = pick cfg.skills shared.skills;

      # Files in rules/ without a trigger are dropped silently.
      ruleFile =
        name: source:
        pkgs.concatText "antigravity-rule-${name}.md" [
          ./antigravity/rule-header.md
          source
        ];

      package =
        if shared.env == { } then
          cfg.package
        else
          pkgs.symlinkJoin {
            name = "${cfg.package.name}-wrapped";
            paths = [ cfg.package ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram $out/bin/${cfg.package.meta.mainProgram} ${
                lib.concatStringsSep " " (
                  lib.mapAttrsToList (k: v: "--set ${k} ${lib.escapeShellArg v}") shared.env
                )
              }
            '';
          };

      mcpServers = lib.mapAttrs (
        _: server:
        removeAttrs server [
          "approve"
          "pi"
          "claude"
          "antigravity"
          "type"
        ]
        // server.antigravity or { }
      ) shared.mcpServers;

      adapter = pkgs.writeShellApplication {
        name = "ai-antigravity-adapter";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = builtins.readFile ./hooks/antigravity-adapter.sh;
      };
      # Antigravity matches its own tool names, so every tool hook runs and the adapter matches Claude Code's names.
      handler =
        event: entry:
        {
          type = "command";
          command = lib.escapeShellArgs [
            (lib.getExe adapter)
            event
            (if entry.matcher == null then "" else entry.matcher)
            (if entry.interactive then "1" else "0")
            (if entry.async then "1" else "0")
            entry.command
          ];
        }
        // lib.optionalAttrs (entry.timeout != null) { inherit (entry) timeout; };
      native = {
        SessionStart = "SessionStart";
        UserPromptSubmit = "PreInvocation";
        PreToolUse = "PreToolUse";
        PostToolUse = "PostToolUse";
        Stop = "Stop";
      };
      tool = event: event == "PreToolUse" || event == "PostToolUse";
      hooks = lib.foldlAttrs (
        acc: event: entries:
        let
          handlers = map (handler event) entries;
          to = native.${event} or null;
        in
        if to == null || entries == [ ] then
          acc
        else
          acc
          // {
            ${to} =
              (acc.${to} or [ ])
              ++ (
                if tool event then
                  [
                    {
                      matcher = "*";
                      hooks = handlers;
                    }
                  ]
                else
                  handlers
              );
          }
      ) { } shared.hooks;

      mcpFile = settingsFormat.generate "antigravity-mcp-servers.json" mcpServers;
      hooksFile = settingsFormat.generate "antigravity-hooks.json" { ai = hooks; };
      # agy edits both files itself (agy mcp add, hook toggles), so merge ours in by name.
      merge = pkgs.writeShellApplication {
        name = "antigravity-merge-config";
        runtimeInputs = [ pkgs.jq ];
        text = builtins.readFile ./antigravity/merge-config.sh;
      };
    in
    {
      options.programs.ai.antigravity = {
        enable = lib.mkEnableOption "the Antigravity CLI (agy), with the shared rules, skills, MCP servers, hooks and env";
        package = lib.mkPackageOption pkgs "antigravity-cli" { };
        rules = lib.mkOption {
          type = toggle;
          default = { };
          example.adhd-output.enabled = false;
          description = "Per-rule switches for which programs.ai.rules Antigravity reads.";
        };
        skills = lib.mkOption {
          type = toggle;
          default = { };
          example.simple-english.enabled = false;
          description = "Per-skill switches for which programs.ai.skills Antigravity gets.";
        };
      };

      config = lib.mkIf cfg.enable {
        home = {
          packages = [ package ];
          file =
            lib.mapAttrs' (
              name: source: lib.nameValuePair ".gemini/config/rules/${name}.md" { source = ruleFile name source; }
            ) rules
            // lib.mapAttrs' (
              name: source:
              lib.nameValuePair ".gemini/config/skills/${name}" {
                inherit source;
                recursive = true;
              }
            ) skills;
          activation.antigravityConfig = lib.hm.dag.entryAfter [
            "writeBoundary"
          ] "run ${lib.getExe merge} ${mcpFile} ${hooksFile}";
        };
      };
    };
}
