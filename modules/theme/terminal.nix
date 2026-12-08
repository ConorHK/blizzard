{ config, lib, ... }:
let
  inherit (config.flake.lib) base16Scheme fonts;
  c = base16Scheme;
  # Fish reads a bare # as the start of a comment.
  hex = lib.mapAttrs (_: lib.removePrefix "#") c;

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

  rgb =
    hex:
    let
      h = lib.removePrefix "#" hex;
    in
    "rgb:${lib.substring 0 2 h}/${lib.substring 2 2 h}/${lib.substring 4 2 h}";

  osc = code: value: "printf '\\033]${code};${value}\\033\\\\'";

  paintPalette = lib.concatMapStrings (line: "    ${line}\n") (
    lib.imap0 (i: hex: osc "4;${toString i}" (rgb hex)) palette
    ++ [
      (osc "10" (rgb c.base05))
      (osc "11" (rgb c.base00))
      "printf '\\033]12;7\\033\\\\'"
    ]
  );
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

    # The escape codes garble tmux and zellij.
    wrappers.fish.extraConfig = ''
      if test -z "$TMUX"; and test -z "$ZELLIJ"
      ${paintPalette}          set -g fish_color_autosuggestion ${hex.base03}
          set -g fish_color_cancel -r
          set -g fish_color_command green
          set -g fish_color_comment ${hex.base03}
          set -g fish_color_cwd green
          set -g fish_color_cwd_root red
          set -g fish_color_end brblack
          set -g fish_color_error red
          set -g fish_color_escape yellow
          set -g fish_color_history_current --bold
          set -g fish_color_host normal
          set -g fish_color_match --background=brblue
          set -g fish_color_normal normal
          set -g fish_color_operator blue
          set -g fish_color_param ${hex.base04}
          set -g fish_color_quote yellow
          set -g fish_color_redirection cyan
          set -g fish_color_search_match bryellow --background=${hex.base02}
          set -g fish_color_selection white --bold --background=${hex.base02}
          set -g fish_color_status red
          set -g fish_color_user brgreen
          set -g fish_color_valid_path --underline
          set -g fish_pager_color_completion normal
          set -g fish_pager_color_description yellow --dim
          set -g fish_pager_color_prefix white --bold
          set -g fish_pager_color_progress brwhite --background=cyan
      end
    '';
  };
}
