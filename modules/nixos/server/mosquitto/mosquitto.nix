_: {
  flake.modules.nixos = {
    mosquitto =
      { config, lib, ... }:
      let
        cfg = config.blizzard.mosquitto;
      in
      {
        options.blizzard.mosquitto = {
          port = lib.mkOption {
            type = lib.types.port;
            default = 1883;
          };

          user = lib.mkOption {
            type = lib.types.str;
            default = "homeassistant";
          };

          passwordFile = lib.mkOption {
            type = lib.types.path;
            description = "Password file for the MQTT user.";
          };
        };

        config = {
          services.mosquitto = {
            enable = true;
            listeners = [
              {
                inherit (cfg) port;
                users.${cfg.user} = {
                  inherit (cfg) passwordFile;
                  acl = [ "readwrite #" ];
                };
              }
            ];
          };

          networking.firewall.allowedTCPPorts = [ cfg.port ];
          systemd.services.mosquitto.unitConfig.OnFailure = "alert-failure@mosquitto.service";
        };
      };

    mosquitto-secrets =
      { config, ... }:
      {
        age.secrets.mosquitto-password = {
          rekeyFile = ./secrets/mosquitto-password.age;
          generator.script = "alnum";
        };

        blizzard.mosquitto.passwordFile = config.age.secrets.mosquitto-password.path;
      };
  };
}
