{ config, ... }:
let
  inherit (config.flake.lib) mkPiExtension mergeJson;
in
{
  flake.modules.homeManager.pi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      fragments = config.programs.pi.mcpAdapterFragments;
      pi-mcp-adapter = mkPiExtension pkgs "pi-mcp-adapter" {
        # recheck natives skipped: pure JS fallback.
        prune = [
          "recheck-jar"
          "recheck-linux-arm64"
          "recheck-linux-x64"
          "recheck-macos-arm64"
          "recheck-macos-x64"
          "recheck-windows-x64"
        ];
      };
      configFile = mergeJson pkgs "pi-mcp-adapter.json" { inherit fragments; };
      # A merge, since the adapter writes to this file too.
      merge = pkgs.writeShellApplication {
        name = "pi-merge-mcp-adapter";
        runtimeInputs = [ pkgs.jq ];
        text = builtins.readFile ./merge-mcp-adapter.sh;
      };
    in
    {
      options.programs.pi.mcpAdapterFragments = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        default = [ ];
        description = "JSON files merged into pieces of ~/.pi/agent/mcp-adapter.json, whose mcpServers and settings then win by name over what the file holds. The shared servers come from programs.ai.mcpServerFragments.";
      };

      config = {
        programs.pi = {
          packages = { inherit pi-mcp-adapter; };
          # The adapter replaces built-in MCP.
          settingsFragments = [ ./settings.json ];
        };
        home.activation.piMcpAdapter = lib.mkIf (fragments != [ ]) (
          lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            run ${lib.getExe merge} ${configFile}
          ''
        );
      };
    };
}
