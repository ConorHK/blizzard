{ config, ... }:
let
  inherit (config.flake.lib) syncthingDevices;
in
{
  flake.modules.nixos.syncthing =
    { config, lib, ... }:
    let
      inherit (config.homeEnv) user homeDirectory;
      state = "${homeDirectory}/.local/state/syncthing";
      # A config still in ~/.config would be passed over for a new device ID.
      found = [
        "|${state}/config.xml"
        "|!${homeDirectory}/.config/syncthing/config.xml"
      ];
    in
    {
      services.syncthing = {
        enable = true;
        inherit user;
        inherit (config.users.users.${user}) group;
        dataDir = homeDirectory;
        configDir = state;
        openDefaultPorts = true;
        settings = {
          devices = lib.mapAttrs (_: id: { inherit id; }) syncthingDevices;
          folders.share = {
            path = "~/share";
            devices = lib.attrNames syncthingDevices;
          };
        };
      };

      systemd.services = {
        syncthing.unitConfig.ConditionPathExists = found;
        syncthing-init.unitConfig.ConditionPathExists = found;
      };
    };
}
