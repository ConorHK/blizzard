{ config, ... }:
{
  homeModules.core.imports = with config.flake.modules.generic; [
    ai
    nh
    nix
  ];

  flake.modules.homeManager.core.imports = with config.flake.modules.homeManager; [
    home-manager
    nix-index-database
  ];
}
