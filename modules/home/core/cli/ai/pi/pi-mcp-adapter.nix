{ config, ... }:
let
  inherit (config.flake.lib) mkPiExtension;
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
      cfg = config.programs.pi.mcp;
      settingsFormat = pkgs.formats.json { };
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
      configFile = settingsFormat.generate "pi-mcp-adapter.json" {
        mcpServers = cfg.servers;
        inherit (cfg) settings;
      };
      # A merge, since the adapter writes to this file too.
      merge = pkgs.writeShellApplication {
        name = "pi-merge-mcp-adapter";
        runtimeInputs = [ pkgs.jq ];
        text = ''
          target="$HOME/.pi/agent/mcp-adapter.json"
          mkdir -p "$(dirname "$target")"
          [ -f "$target" ] || printf '{}\n' > "$target"
          jq --slurpfile cfg ${configFile} '
            .mcpServers = ((.mcpServers // {}) + $cfg[0].mcpServers)
            | .settings = ((.settings // {}) + $cfg[0].settings)
          ' "$target" > "$target.tmp"
          mv "$target.tmp" "$target"
        '';
      };
    in
    {
      options.programs.pi.mcp = {
        servers = lib.mkOption {
          type = lib.types.attrsOf settingsFormat.type;
          default = { };
          description = "MCP servers for pi-mcp-adapter, merged by name into ~/.pi/agent/mcp-adapter.json. The shared ones come from programs.ai.mcpServers.";
        };
        settings = lib.mkOption {
          inherit (settingsFormat) type;
          default = { };
          description = "pi-mcp-adapter settings, merged into the same file.";
        };
      };

      config = {
        programs.pi.settings = {
          # Package entry: loads the manifest extension.
          packages = [ "${pi-mcp-adapter}" ];
          # The adapter replaces built-in MCP.
          extensions = [ "-builtin:mcp" ];
        };
        home.activation.piMcpAdapter = lib.mkIf (cfg.servers != { } || cfg.settings != { }) (
          lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            run ${lib.getExe merge}
          ''
        );
      };
    };
}
