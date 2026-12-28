topLevel: {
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
      inherit (topLevel.config.flake.lib) mergeJson;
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
          ./rule-header.md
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

      adapter = pkgs.writeShellApplication {
        name = "ai-antigravity-adapter";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = builtins.readFile ../hooks/antigravity-adapter.sh;
      };
      mcpFile = mergeJson pkgs "antigravity-mcp-servers.json" {
        fragments = [ shared.mcpServersFile ];
        filter = ./mcp.jq;
      };
      hooksFile = mergeJson pkgs "antigravity-hooks.json" {
        fragments = [ shared.hooksFile ];
        filter = ./hooks.jq;
      };
      # agy edits both files itself (agy mcp add, hook toggles), so merge ours in by name.
      merge = pkgs.writeShellApplication {
        name = "antigravity-merge-config";
        runtimeInputs = [ pkgs.jq ];
        text = builtins.readFile ./merge-config.sh;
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
          packages = [
            package
            adapter
          ];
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
