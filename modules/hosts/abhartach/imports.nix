{ config, ... }:
{
  nixosHosts.abhartach = { };

  homeConfigurations.abhartach = { };

  flake.modules.nixos."nixosConfigurations/abhartach" = {
    imports = with config.flake.modules.nixos; [
      amdgpu
      backup
      backup-b2
      backup-home
      backup-secrets
      beeper
      bitbang
      cachix
      clip
      cnvim
      desktop
      gh
      gaming
      github-nix-access
      home-manager
      kubernetes
      kvm-amd
      logitech
      ncps-client
      nixbuild
      pi
      secure-boot
      ssh-client
      sunshine
      usbip-client
      virtualization
    ];
  };
}
