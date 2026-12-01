{ config, ... }:
let
  inherit (config.flake.wrappers.git) install;
in
{
  homeModules.core =
    { config, pkgs, ... }:
    {
      imports = [ install ];

      homeEnv.packages = [
        config.wrappers.git.wrapper
        pkgs.difftastic
        pkgs.git-absorb
        pkgs.pre-commit
      ];
    };
}
