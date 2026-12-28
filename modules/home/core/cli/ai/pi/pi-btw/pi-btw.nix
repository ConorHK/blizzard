{ config, ... }:
let
  inherit (config.flake.lib) mkPiExtension;
in
{
  flake.modules.homeManager.pi =
    { pkgs, ... }:
    {
      programs.pi = {
        packages.pi-btw = mkPiExtension pkgs "pi-btw" { };
        # Package entry: loads manifest extensions and skills.
        settingsFragments = [ ./settings.json ];
      };
    };
}
