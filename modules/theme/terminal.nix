{ config, lib, ... }:
let
  inherit (config.flake.lib) base16Scheme fonts renderScheme;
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
    xresources.properties = {
      "*.faceName" = fonts.monospace;
      "*.faceSize" = toString fonts.sizes.terminal;
      "*.renderFont" = true;
      "*foreground" = c.base05;
      "*background" = c.base00;
      "*cursorColor" = c.base05;
    }
    // lib.listToAttrs (
      lib.imap0 (i: hex: lib.nameValuePair "*color${toString i}" hex) (
        lib.sublist 0 8 palette ++ [ c.base02 ] ++ lib.drop 9 palette
      )
    );

    home.pointerCursor.x11.enable = true;

    wrappers.fish.extraConfig = renderScheme (builtins.readFile ./terminal.fish);
  };
}
