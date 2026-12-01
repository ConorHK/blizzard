{
  flake.modules.nixos.hass =
    { config, ... }:
    let
      token = config.age.secrets.hass-token.path;
    in
    {
      age.secrets.hass-token = {
        rekeyFile = ./hass-token.age;
        owner = config.homeEnv.user;
      };

      # The pi jail hides /run; bind read-only.
      programs.pi.jail.readOnly = [ token ];

      homeEnv.files.".config/hass/token" = token;
    };
}
