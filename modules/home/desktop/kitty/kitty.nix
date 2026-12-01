{ config, ... }:
let
  inherit (config.flake.wrappers.kitty) install;
in
{
  hyprland.lua.kitty = ''
    hl.bind("SUPER + Return", hl.dsp.exec_cmd("uwsm app -- kitty"))
  '';

  homeModules.kitty =
    { config, ... }:
    {
      imports = [ install ];

      homeEnv.packages = [ config.wrappers.kitty.wrapper ];

      # kitty.conf turns off kitty's own injection, since zmx-open hides the shell from it.
      wrappers.fish.extraConfig = ''
        if set -q KITTY_INSTALLATION_DIR
            set --global KITTY_SHELL_INTEGRATION no-rc
            source "$KITTY_INSTALLATION_DIR/shell-integration/fish/vendor_conf.d/kitty-shell-integration.fish"
            set --prepend fish_complete_path "$KITTY_INSTALLATION_DIR/shell-integration/fish/vendor_completions.d"
        end
      '';
    };

  flake.modules.homeManager.kitty.programs.zsh.initContent = ''
    if test -n "$KITTY_INSTALLATION_DIR"; then
      export KITTY_SHELL_INTEGRATION="no-rc"
      autoload -Uz -- "$KITTY_INSTALLATION_DIR"/shell-integration/zsh/kitty-integration
      kitty-integration
      unfunction kitty-integration
    fi
  '';
}
