{ config, ... }:
let
  inherit (config.flake.wrappers.fzf) install;
in
{
  homeModules.core = {
    imports = [ install ];
    wrappers.fzf.enable = true;
  };

  flake.modules.homeManager.core =
    { config, lib, ... }:
    let
      share = "${config.wrappers.fzf.wrapper}/share/fzf";
    in
    {
      # The widgets load early, so a history manager loaded later can take Ctrl-R.
      programs.zsh.initContent = lib.mkOrder 910 ''
        if [[ $options[zle] = on ]]; then
          source ${share}/key-bindings.zsh
          source ${share}/completion.zsh
        fi
      '';
    };
}
