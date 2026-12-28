{ lib, ... }:
{
  # What every agent harness is told and given: defined once here, rendered once per harness.
  flake.modules.homeManager.ai =
    { config, pkgs, ... }:
    let
      cfg = config.programs.ai;
      settingsFormat = pkgs.formats.json { };
      # The fields that start a server, without those that say how one harness gates or changes it.
      start =
        server:
        removeAttrs server [
          "approve"
          "pi"
          "claude"
          "antigravity"
        ];
      rulesFor =
        pick:
        lib.concatLists (
          lib.mapAttrsToList (name: server: pick name (server.approve or null)) cfg.mcpServers
        );
      # Claude Code asks before a tool an ask rule names, in every permission mode.
      asks = rulesFor (
        name: approve: map (tool: "mcp__${name}__${tool}") (lib.optionals (builtins.isList approve) approve)
      );
      allows = rulesFor (name: approve: lib.optional (approve == false) "mcp__${name}__*");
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
        mcpServers = lib.mkOption {
          type = lib.types.attrsOf settingsFormat.type;
          default = { };
          example = {
            tickets = {
              command = "tickets-mcp";
              approve = [ "delete*" ];
              claude.args = [ "--read-only" ];
            };
          };
          description = "MCP servers for every harness, as command, args and env. approve lists tool-name globs that need the user's yes, or is false for a server that only reads. Fields under pi, claude or antigravity reach that harness alone and win over the shared ones.";
        };
      };

      config.programs = {
        pi = {
          inherit (cfg) rules env;
          mcp.servers = lib.mapAttrs (
            _: server:
            start server
            // lib.optionalAttrs (server ? approve) { approveTools = server.approve; }
            // server.pi or { }
          ) cfg.mcpServers;
        };
        claude = {
          inherit (cfg) rules;
          mcpServers = lib.mapAttrs (_: server: start server // server.claude or { }) cfg.mcpServers;
          settings = {
            inherit (cfg) env;
            permissions = {
              ask = lib.mkIf (asks != [ ]) asks;
              allow = allows;
            };
          };
        };
      };
    };
}
