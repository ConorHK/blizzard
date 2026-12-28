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
      cfg = config.programs.pi.hermesMemory;
      pi-hermes-memory = mkPiExtension pkgs "pi-hermes-memory" {
        postInstall = "rm -rf $out/docs";
      };
    in
    {
      options.programs.pi.hermesMemory = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install the hermes-memory extension.";
        };
        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files merged into ~/.pi/agent/hermes-memory-config.json.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi.extensionDirs.hermes-memory = pi-hermes-memory;
        home.file.".pi/agent/hermes-memory-config.json" = lib.mkIf (cfg.settingsFragments != [ ]) {
          source = mergeJson pkgs "hermes-memory-config.json" { fragments = cfg.settingsFragments; };
        };
      };
    };
}
