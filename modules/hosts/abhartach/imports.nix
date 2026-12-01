{ config, ... }:
{
  nixosHosts.abhartach = { };

  hyprland.perHost.abhartach = ''
    hl.config({ input = { kb_layout = "us" } })
    hl.monitor({ output = "DP-1", mode = "2560x1440@144.00Hz", position = "0x0", scale = "1" })
    hl.monitor({ output = "DP-2", mode = "2560x1440@59.95Hz", position = "2560x0", scale = "1" })
    for i = 1, 8 do hl.workspace_rule({ workspace = tostring(i), monitor = "DP-1" }) end
    for i = 9, 10 do hl.workspace_rule({ workspace = tostring(i), monitor = "DP-2" }) end
  '';

  flake.modules.nixos."nixosConfigurations/abhartach" = {
    imports =
      with config.flake.modules.nixos;
      [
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
        gaming
        git-identity
        github-nix-access
        hass
        herdr
        kubernetes
        kvm-amd
        ncps-client
        nixbuild
        ntfy
        pi
        secure-boot
        ssh-client
        sunshine
        syncthing
        virtualization
        xdg
        zai
      ]
      ++ (with config.flake.modules.generic; [
        claude
        cnvim
        jujutsu
        zellij
      ]);
  };
}
