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
      cfg = config.programs.pi.askUser;
    in
    {
      options.programs.pi.askUser = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install the pi-ask-user package.";
        };

        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files merged into ~/.pi/agent/ask-user.json.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi = {
          packages.pi-ask-user = mkPiExtension pkgs "pi-ask-user" { };
          # Package entry: loads manifest extensions and skills.
          settingsFragments = [ ./settings.json ];
          # Overlays cannot draw over terminal images, so prompts render inline.
          askUser.settingsFragments = lib.mkBefore [ ./ask-user.json ];
        };
        home.file.".pi/agent/ask-user.json".source = mergeJson pkgs "pi-ask-user.json" {
          fragments = cfg.settingsFragments;
        };
      };
    };
}
