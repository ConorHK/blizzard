{ config, ... }:
let
  inherit (config.flake.wrappers.jujutsu) install;
in
{
  homeModules.jujutsu =
    { config, ... }:
    {
      imports = [ install ];
      homeEnv.packages = [ config.wrappers.jujutsu.wrapper ];
    };
}
