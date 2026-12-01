{ config, ... }:
let
  inherit (config.flake.wrappers.bat) install;
in
{
  homeModules.core =
    { config, ... }:
    {
      imports = [ install ];
      homeEnv.packages = [ config.wrappers.bat.wrapper ];
    };
}
