{ config, ... }:
{
  homeModules.jujutsu = {
    imports = [ config.flake.wrappers.jujutsu.install ];
    wrappers.jujutsu.enable = true;
  };
}
