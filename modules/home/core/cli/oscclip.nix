{
  homeModules.core =
    { pkgs, ... }:
    {
      homeEnv.packages = [ pkgs.oscclip ];
    };
}
