{ config, ... }:
let
  inherit (config.flake.lib) mkPiExtension mergeJson;
in
{
  nixpkgs.allowedUnfreePackages = [ "claude-code" ];

  flake.modules.homeManager.pi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.pi.claudeBridge;
      pi-claude-bridge = mkPiExtension pkgs "pi-claude-bridge" {
        # pkgs.claude-code replaces the bundled binary, as the default for provider.pathToClaudeCodeExecutable.
        prune = map (platform: "@anthropic-ai/claude-agent-sdk-${platform}") [
          "darwin-arm64"
          "darwin-x64"
          "linux-arm64"
          "linux-arm64-musl"
          "linux-x64"
          "linux-x64-musl"
          "win32-arm64"
          "win32-x64"
        ];
        postInstall = ''
          substituteInPlace $out/src/config.ts \
            --replace-fail 'const provider = { ...global.provider };' \
              'const provider = { pathToClaudeCodeExecutable: "${lib.getExe pkgs.claude-code}", ...global.provider };'
        '';
      };
    in
    {
      options.programs.pi.claudeBridge = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install pi-claude-bridge, Claude Code as a provider.";
        };
        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files merged into ~/.pi/agent/claude-bridge.json.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi = {
          packages = { inherit pi-claude-bridge; };
          settingsFragments = [ ./settings.json ];
          # Unlocks 1M context on Opus.
          claudeBridge.settingsFragments = lib.mkBefore [ ./claude-bridge.json ];
          # Hermes cannot reach bridge models in-process.
          hermesMemory.settingsFragments = [ ./hermes-memory.json ];
          # Writable copy: the bridge records its startup notice.
          writableFiles."claude-bridge.json" = mergeJson pkgs "claude-bridge.json" {
            fragments = cfg.settingsFragments;
          };
        };
      };
    };
}
