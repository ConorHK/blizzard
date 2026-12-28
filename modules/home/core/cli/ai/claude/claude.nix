topLevel: {
  # pi-claude-bridge already allows claude-code as unfree.
  flake.modules.homeManager.claude =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.claude;
      inherit (topLevel.config.flake.lib) mergeJson;
      home = config.home.homeDirectory;
      worktree = pkgs.writeShellApplication {
        name = "claude-worktree";
        runtimeInputs = [
          pkgs.jq
          pkgs.git
        ];
        text = builtins.readFile ./worktree.sh;
      };
      statusline = pkgs.writeShellApplication {
        name = "claude-statusline";
        runtimeInputs = [ pkgs.jq ];
        text = builtins.readFile ./statusline.sh;
      };
      settingsFile = mergeJson pkgs "claude-settings.json" { fragments = cfg.settingsFragments; };
      mcpFile = mergeJson pkgs "claude-mcp-servers.json" { fragments = cfg.mcpServerFragments; };
      # Claude Code reads user-scope servers only from ~/.claude.json, which also holds its own state.
      mergeMcp = pkgs.writeShellApplication {
        name = "claude-merge-mcp-servers";
        runtimeInputs = [ pkgs.jq ];
        text = builtins.readFile ./merge-mcp-servers.sh;
      };
      # Claude Code reads every ~/.claude/rules/*.md as user memory.
      ruleInstalls = lib.mapAttrsToList (
        name: src: "run install -Dm644 ${src} ${home}/.claude/rules/${name}-do-not-delete.md"
      ) cfg.rules;
    in
    {
      options.programs.claude = {
        enable = lib.mkEnableOption "Claude Code, set up like the other agent harnesses";
        package = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          default = pkgs.claude-code;
          description = "Claude Code package. Null when something else installs it.";
        };
        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          example = lib.literalExpression "[ ./permissions.json ]";
          description = "JSON files merged in order into ~/.claude/settings.json: objects merge, lists join, a later scalar wins and a null removes a key.";
        };
        rules = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Instruction files installed to ~/.claude/rules. The shared ones come from programs.ai.rules; set this for a file only Claude Code should read.";
        };
        commands = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Slash commands installed to ~/.claude/commands/<name>.md.";
        };
        mcpServerFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files of user-scope MCP servers by name, merged into the mcpServers of ~/.claude.json.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.claude.settingsFragments = lib.mkBefore [ ./settings.json ];

        home = {
          packages = [
            worktree
            statusline
          ]
          ++ lib.optional (cfg.package != null) cfg.package;
          file.".claude/sudo-ssh".source = ./sudo-ssh;
          # Copies, not links: Claude Code rewrites settings.json, and a copy replaces a file an older setup left there.
          activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] (
            lib.concatLines (
              [ "run install -Dm644 ${settingsFile} ${home}/.claude/settings.json" ]
              ++ ruleInstalls
              ++ lib.mapAttrsToList (
                name: src: "run install -Dm644 ${src} ${home}/.claude/commands/${name}.md"
              ) cfg.commands
              ++ lib.optional (cfg.mcpServerFragments != [ ]) "run ${lib.getExe mergeMcp} ${mcpFile}"
            )
          );
        };
      };
    };
}
