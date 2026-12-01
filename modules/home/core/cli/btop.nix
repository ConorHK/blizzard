{ config, ... }:
let
  inherit (config.flake.wrappers.btop) install;
in
{
  homeModules.core =
    { config, ... }:
    {
      imports = [ install ];
      homeEnv.packages = [ config.wrappers.btop.wrapper ];
    };
  flake.modules.nixos.desktop =
    { pkgs, ... }:
    {
      wrappers.btop.package = pkgs.btop-rocm;
    };
}
