{
  homeModules.nh =
    { lib, config, ... }:
    {
      programs.nh = {
        enable = true;

        flake = lib.mkDefault "${config.homeEnv.homeDirectory}/repositories/blizzard";
      };
    };
}
