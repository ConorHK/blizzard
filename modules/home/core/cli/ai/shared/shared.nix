topLevel: {
  # What every agent harness is told and given: defined once here, rendered once per harness.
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
      servers = cfg.mcpServersFile;
      render =
        name: filter:
        mergeJson pkgs name {
          fragments = [ servers ];
          inherit filter;
        };
      hasServers = cfg.mcpServerFragments != [ ];
      envFile = pkgs.runCommandLocal "ai-env.json" { nativeBuildInputs = [ pkgs.jq ]; } ''
        jq -n '{env: $ARGS.named}' ${
          lib.escapeShellArgs (
            lib.concatLists (
              lib.mapAttrsToList (name: value: [
                "--arg"
                name
                value
              ]) cfg.env
            )
          )
        } >$out
      '';
    in
    {
      options.programs.ai = {
        rules = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Instruction files every harness reads at the start of a session.";
        };
        env = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "Environment variables every harness runs with, such as the model provider's region.";
        };
        mcpServerFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          example = lib.literalExpression "[ ./tickets-mcp.json ]";
          description = "JSON files of MCP servers by name for every harness, as command, args and env. approve lists tool-name globs that need the user's yes, or is false for a server that only reads. Fields under pi, claude or antigravity reach that harness alone and win over the shared ones.";
        };
        mcpServersFile = lib.mkOption {
          type = lib.types.path;
          readOnly = true;
          internal = true;
          default = mergeJson pkgs "ai-mcp-servers.json" { fragments = cfg.mcpServerFragments; };
          description = "The shared MCP servers, merged, for each harness to render.";
        };
      };

      config.programs = {
        pi = {
          inherit (cfg) rules env;
          mcpAdapterFragments = lib.mkIf hasServers [ (render "pi-ai-mcp-servers.json" ./mcp-pi.jq) ];
        };
        claude = {
          inherit (cfg) rules;
          mcpServerFragments = lib.mkIf hasServers [ (render "claude-ai-mcp-servers.json" ./mcp-claude.jq) ];
          settingsFragments =
            lib.optional (cfg.env != { }) envFile
            ++ lib.optional hasServers (render "claude-ai-mcp-permissions.json" ./mcp-claude-permissions.jq);
        };
      };
    };
}
