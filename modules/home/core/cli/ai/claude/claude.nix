{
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
      settingsFormat = pkgs.formats.json { };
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
      hook = command: [
        {
          hooks = [
            {
              type = "command";
              inherit command;
            }
          ];
        }
      ];
      worktreeHook = event: hook "${lib.getExe worktree} ${event}";
      # A null takes a default away, since a lower module cannot unset a key.
      settingsFile = settingsFormat.generate "claude-settings.json" (
        lib.filterAttrsRecursive (_: value: value != null) cfg.settings
      );
      mcpFile = settingsFormat.generate "claude-mcp-servers.json" cfg.mcpServers;
      # Claude Code reads user-scope servers only from ~/.claude.json, which also holds its own state.
      mergeMcp = pkgs.writeShellApplication {
        name = "claude-merge-mcp-servers";
        runtimeInputs = [ pkgs.jq ];
        text = ''
          target="$HOME/.claude.json"
          [ -f "$target" ] || printf '{}\n' > "$target"
          jq --slurpfile servers ${mcpFile} '.mcpServers = ((.mcpServers // {}) + $servers[0])' "$target" > "$target.tmp"
          mv "$target.tmp" "$target"
        '';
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
        settings = lib.mkOption {
          inherit (settingsFormat) type;
          default = { };
          description = "Contents of ~/.claude/settings.json. Lists set in several places are joined, so hooks and permissions add up; a null removes a default.";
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
        mcpServers = lib.mkOption {
          inherit (settingsFormat) type;
          default = { };
          description = "User-scope MCP servers, merged into ~/.claude.json by name.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.claude.settings = {
          model = lib.mkDefault "claude-opus-5-5";
          effortLevel = lib.mkDefault "medium";
          includeCoAuthoredBy = lib.mkDefault false;
          tui = lib.mkDefault "fullscreen";
          statusLine = {
            type = lib.mkDefault "command";
            command = lib.mkDefault (lib.getExe statusline);
          };
          env = {
            # Auto mode will not engage without this opt-in.
            CLAUDE_CODE_ENABLE_AUTO_MODE = lib.mkDefault "1";
            CLAUDE_CODE_PLUGIN_DIRS = lib.mkDefault "${./sudo-ssh}";
          };
          # Events only Claude Code has; the hooks both harnesses run are in programs.ai.hooks.
          hooks = {
            WorktreeCreate = worktreeHook "create";
            WorktreeRemove = worktreeHook "remove";
          };
          permissions = {
            defaultMode = lib.mkDefault "auto";
            allow = [
              "Read"
              "Grep"
              "Glob"
              "WebFetch"
              "WebSearch"
            ];
          };
        };

        home = {
          packages = lib.optional (cfg.package != null) cfg.package;
          # Copies, not links: Claude Code rewrites settings.json, and a copy replaces a file an older setup left there.
          activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] (
            lib.concatLines (
              [ "run install -Dm644 ${settingsFile} ${home}/.claude/settings.json" ]
              ++ ruleInstalls
              ++ lib.mapAttrsToList (
                name: src: "run install -Dm644 ${src} ${home}/.claude/commands/${name}.md"
              ) cfg.commands
              ++ lib.optional (cfg.mcpServers != { }) "run ${lib.getExe mergeMcp}"
            )
          );
        };
      };
    };
}
