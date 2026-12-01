{ config, ... }:
{
  nixosHosts.dullahan = { };

  hyprland.perHost.dullahan = ''
    hl.config({ input = { kb_layout = "gb" } })
    hl.monitor({ output = "eDP-1", mode = "1920x1080@60Hz", position = "0x0", scale = "1" })
    for i = 1, 10 do hl.workspace_rule({ workspace = tostring(i), monitor = "eDP-1" }) end
  '';

  flake.modules.nixos."nixosConfigurations/dullahan" = {
    imports =
      with config.flake.modules.nixos;
      [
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
        git-identity
        github-nix-access
        herdr
        intgpu
        nixbuild
        ntfy
        pi
        secure-boot
        ssh-client
        syncthing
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
