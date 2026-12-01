{ config, ... }:
let
  inherit (config.flake.wrappers.git) install;
in
{
  homeModules.core =
    { pkgs, ... }:
    {
      imports = [ install ];
      wrappers.git.enable = true;

      homeEnv.packages = [
        pkgs.difftastic
        pkgs.git-absorb
        pkgs.pre-commit
      ];
    };
}
