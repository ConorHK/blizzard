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
      cfg = config.programs.pi.hermesMemory;
      settingsFormat = pkgs.formats.json { };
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
        settings = lib.mkOption {
          inherit (settingsFormat) type;
          default = { };
          description = "Contents of ~/.pi/agent/hermes-memory-config.json.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi.extensionDirs.hermes-memory = pi-hermes-memory;
        home.file.".pi/agent/hermes-memory-config.json" = lib.mkIf (cfg.settings != { }) {
          source = settingsFormat.generate "hermes-memory-config.json" cfg.settings;
        };
      };
    };
}
