{ config, ... }:
{
  flake.modules.nixos.desktop.imports =
    with config.flake.modules.nixos;
    [
      auto-login
      beeper
      bluetooth
      home
      keyring
      sound
      users
      yubikey
    ]
    ++ [ config.flake.modules.generic.kitty ];
}
