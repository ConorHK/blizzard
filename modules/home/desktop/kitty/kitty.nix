{ config, ... }:
{
  hyprland.lua.kitty = ''
    hl.bind("SUPER + Return", hl.dsp.exec_cmd("uwsm app -- kitty"))
  '';

  flake.modules.homeManager.kitty = {
    imports = [ config.flake.wrappers.kitty.install ];

    wrappers = {
      kitty.enable = true;
      fish.extraConfig = builtins.readFile ./kitty.fish;
    };

    programs.zsh.initContent = builtins.readFile ./kitty.zsh;
  };
}
