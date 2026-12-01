{ config, ... }:
let
  inherit (config.flake.wrappers.ripgrep) install;
in
{
  homeModules.core =
    { config, ... }:
    {
      imports = [ install ];
      homeEnv.packages = [ config.wrappers.ripgrep.wrapper ];
    };
}
