{
  homeModules.core =
    { pkgs, ... }:
    {
      homeEnv.packages = [ pkgs.fastfetch ];
    };
}
