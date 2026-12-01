{ config, ... }:
let
  inherit (config.flake.lib) mkPiExtension;
in
{
  homeModules.pi =
    {
      pkgs,
      ...
    }:
    let
      pi-messenger = mkPiExtension pkgs "pi-messenger" { };
    in
    {
      # Package entry: loads manifest extensions and skills.
      programs.pi.settings.packages = [ "${pi-messenger}" ];
    };
}
