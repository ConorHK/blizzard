{ config, ... }:
{
  homeModules.core = {
    imports = [ config.flake.wrappers.btop.install ];
    wrappers.btop.enable = true;
  };
  flake.modules.homeManager.desktop =
    { pkgs, ... }:
    {
      wrappers.btop.package = pkgs.btop-rocm;
    };
}
