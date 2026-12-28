{ config, ... }:
{
  nixosHosts.dullahan = { };

  homeConfigurations.dullahan = { };

  flake.modules.nixos."nixosConfigurations/dullahan" = {
    imports = with config.flake.modules.nixos; [
      backup
      backup-b2
      backup-home
      backup-secrets
      battery
      bitbang
      cachix
      clip
      cnvim
      desktop
      gh
      github-nix-access
      home-manager
      intgpu
      moonlight
      nixbuild
      pi
      secure-boot
      ssh-client
    ];
  };
}
