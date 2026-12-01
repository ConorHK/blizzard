{ inputs, ... }:
{
  homeModules.core =
    { pkgs, ... }:
    {
      homeEnv.packages = [
        (inputs.blizzard or inputs.self).packages.${pkgs.stdenv.hostPlatform.system}.git-url
      ];
    };
}
