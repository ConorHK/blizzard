{ config, ... }:
{
  homeModules.core = {
    imports = [ config.flake.wrappers.bat.install ];
    wrappers.bat.enable = true;
  };
}
