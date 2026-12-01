let
  # Below the home directory.
  cache = ".local/cache";
  dirs = {
    desktop = "desktop";
    documents = "docs";
    download = "dl";
    music = "media/music";
    pictures = "media/pictures";
    videos = "media/videos";
  };
  extra = {
    SCREENSHOTS = "media/pictures/screenshots";
    REPOSITORIES = "repositories";
  };
in
{
  flake.modules.homeManager.xdg =
    { lib, config, ... }:
    let
      home = config.home.homeDirectory;
    in
    {
      home.sessionVariables = {
        GTK2_RC_FILES = lib.mkForce "${config.xdg.configHome}/gtk-2.0/gtkrc";
      };

      xdg = {
        enable = true;
        cacheHome = "${home}/${cache}";
        userDirs = {
          enable = true;
          createDirectories = true;
          setSessionVariables = false;

          projects = null;
          publicShare = null;
          templates = null;

          extraConfig = lib.mapAttrs (_: dir: "${home}/${dir}") extra;
        }
        // lib.mapAttrs (_: dir: lib.mkDefault "${home}/${dir}") dirs;
      };
    };

  flake.modules.nixos.xdg =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      home = config.homeEnv.homeDirectory;
      base = {
        XDG_BIN_HOME = "${home}/.local/bin";
        XDG_CACHE_HOME = "${home}/${cache}";
        XDG_CONFIG_HOME = "${home}/.config";
        XDG_DATA_HOME = "${home}/.local/share";
        XDG_STATE_HOME = "${home}/.local/state";
      };
      userDirs =
        lib.mapAttrs' (name: dir: lib.nameValuePair "XDG_${lib.toUpper name}_DIR" "${home}/${dir}") dirs
        // lib.mapAttrs' (name: dir: lib.nameValuePair "XDG_${name}_DIR" "${home}/${dir}") extra;
      lines = lib.mapAttrsToList (name: value: ''${name}="${value}"'') userDirs;
    in
    {
      homeEnv = {
        sessionVariables = base // {
          GTK2_RC_FILES = "${home}/.config/gtk-2.0/gtkrc";
        };
        files.".config/user-dirs.dirs" = pkgs.writeText "user-dirs.dirs" (lib.concatLines lines);
        setup.xdgDirs.text = ''
          mkdir -p ${lib.escapeShellArgs (lib.attrValues base ++ lib.attrValues userDirs)}
        '';
      };

      environment = {
        systemPackages = [ pkgs.xdg-user-dirs ];
        etc = {
          # Programs a user service starts follow the same layout.
          "environment.d/10-xdg.conf".text = lib.concatStrings (
            lib.mapAttrsToList (name: value: "${name}=${value}\n") base
          );
          # No login may move the directories back to the stock names.
          "xdg/user-dirs.conf".text = "enabled=False\n";
        };
      };
    };
}
