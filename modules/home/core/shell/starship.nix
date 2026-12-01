{ config, ... }:
let
  inherit (config.flake.wrappers.starship) install;
in
{
  homeModules.core =
    { config, ... }:
    {
      imports = [ install ];
      homeEnv.packages = [ config.wrappers.starship.wrapper ];
    };

  flake.modules.homeManager.core =
    { config, lib, ... }:
    {
      programs.zsh.initContent = ''
        if [[ $TERM != "dumb" ]]; then
          eval "$(${lib.getExe config.wrappers.starship.wrapper} init zsh)"
        fi
      '';
    };
}
