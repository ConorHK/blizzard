{ config, lib, ... }:
let
  inherit (config.flake.lib) base16Scheme renderScheme;
  c = base16Scheme;

  # The 22-colour base16 terminal palette, indexed by colour number.
  palette = with c; [
    base00
    base08
    base0B
    base0A
    base0D
    base0E
    base0C
    base05
    base03
    base08
    base0B
    base0A
    base0D
    base0E
    base0C
    base07
    base09
    base0F
    base01
    base02
    base04
    base06
  ];
in
{
  flake.modules.nixos.desktop.console.colors = map (lib.removePrefix "#") (lib.sublist 0 16 palette);

  flake.modules.homeManager.desktop = {
    xresources.extraConfig = renderScheme (builtins.readFile ./terminal.Xresources);

    home.pointerCursor.x11.enable = true;

    wrappers.fish.extraConfig = renderScheme (builtins.readFile ./terminal.fish);
  };
}
