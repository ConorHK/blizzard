topLevel: {
  hyprland.perHost.dullahan = ''
    hl.config({ input = { kb_layout = "gb" } })
    hl.monitor({ output = "eDP-1", mode = "1920x1080@60Hz", position = "0x0", scale = "1" })
    for i = 1, 10 do hl.workspace_rule({ workspace = tostring(i), monitor = "eDP-1" }) end
  '';

  flake.modules.homeManager."homeConfigurations/dullahan" =
    { pkgs, inputs, ... }:
    {
      home.packages = [
        inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.serve-here
        inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.kindle-send
      ];

      age = {
        rekey = {
          localStorageDir = ../../../.secrets/homes/dullahan;
          hostPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGvnibFml4dw8uL++ghBdXSCfEfb4ZDAPD6uLcXZBvWn";
        };
      };

      programs.claude.enable = true;

      imports = with topLevel.config.flake.modules.homeManager; [
        agenix
        cnvim
        desktop
        git-identity
        herdr
        jujutsu
        ntfy
        syncthing
        xdg
        zai
        zellij
      ];
    };
}
