{ config, ... }:
{
  homeModules.core = {
    imports = [ config.flake.wrappers.ripgrep.install ];
    wrappers.ripgrep.enable = true;
  };
}
