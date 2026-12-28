{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks.mosquitto = pkgs.testers.runNixOSTest {
        name = "mosquitto";

        nodes.machine = {
          imports = [ config.flake.modules.nixos.mosquitto ];

          environment = {
            systemPackages = [ pkgs.mosquitto ];
            etc.mosquitto-password = {
              text = "test-mqtt-password\n";
              mode = "0400";
            };
          };

          blizzard.mosquitto.passwordFile = "/etc/mosquitto-password";
        };

        testScript = ''
          machine.wait_for_unit("mosquitto.service")
          machine.wait_for_open_port(1883)

          with subtest("anonymous publish is rejected"):
              machine.fail(
                  "mosquitto_pub -h 127.0.0.1 -p 1883 -t tasmota/test -m hello"
              )

          with subtest("wrong password is rejected"):
              machine.fail(
                  "mosquitto_pub -h 127.0.0.1 -p 1883 "
                  "-u homeassistant -P wrong -t tasmota/test -m hello"
              )

          with subtest("valid credentials publish and receive retained discovery"):
              machine.succeed(
                  "mosquitto_pub -h 127.0.0.1 -p 1883 "
                  "-u homeassistant -P test-mqtt-password "
                  "-r -t tasmota/discovery/test/config -m ok"
              )
              out = machine.succeed(
                  "mosquitto_sub -h 127.0.0.1 -p 1883 "
                  "-u homeassistant -P test-mqtt-password "
                  "-t tasmota/discovery/test/config -C 1 -W 5"
              ).strip()
              assert out == "ok", out

          with subtest("retained messages survive restart"):
              machine.systemctl("restart mosquitto.service")
              machine.wait_for_open_port(1883)
              out = machine.succeed(
                  "mosquitto_sub -h 127.0.0.1 -p 1883 "
                  "-u homeassistant -P test-mqtt-password "
                  "-t tasmota/discovery/test/config -C 1 -W 5"
              ).strip()
              assert out == "ok", out
        '';
      };
    };
}
