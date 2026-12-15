{
  flake.modules.nixos.desktop = {
    # The user manager starts before the session sets XDG_CONFIG_DIRS, where NixOS puts the rules.
    systemd.user.services.systemd-tmpfiles-setup.environment.XDG_CONFIG_DIRS =
      "/etc/xdg:/etc/profiles/per-user/%u/etc/xdg:/run/current-system/sw/etc/xdg";
  };
}
