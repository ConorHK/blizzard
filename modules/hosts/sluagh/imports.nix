{ config, ... }:
{
  nixosHosts.sluagh = { };

  flake = {
    tailnetAddresses.sluagh = "100.101.94.114";

    modules.nixos."nixosConfigurations/sluagh".imports = with config.flake.modules.nixos; [
      ci-runner
      ncps-client
      home-manager
      server-users
      systemd-boot
      users
      wake-abhartach
    ];
  };
}
