{ inputs, ... }:
{
  homeModules.core =
    { pkgs, ... }:
    {
      homeEnv.packages = [
        pkgs.zmx
        (inputs.blizzard or inputs.self).packages.${pkgs.stdenv.hostPlatform.system}.zmx-open
      ];
    };
}
