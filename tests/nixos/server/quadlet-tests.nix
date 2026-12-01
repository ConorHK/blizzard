{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      # podman generates the units, so NixOS never restarts them: without the switch
      # script in quadlet.nix a container keeps its old definition, silently.
      checks.quadlet-switch = pkgs.testers.runNixOSTest {
        name = "quadlet-switch";

        nodes.machine =
          { pkgs, lib, ... }:
          let
            image = pkgs.dockerTools.buildImage {
              name = "demo";
              tag = "latest";
              copyToRoot = pkgs.buildEnv {
                name = "demo-root";
                paths = [ pkgs.coreutils ];
                pathsToLink = [ "/bin" ];
              };
              config.Cmd = [
                "/bin/sleep"
                "infinity"
              ];
            };

            container = marker: {
              image = "localhost/demo:latest";
              environments.MARKER = marker;
              networks = [ "demo.network" ];
            };
          in
          {
            imports = with config.flake.modules.nixos; [
              podman
              quadlet
            ];

            virtualisation.diskSize = 4096;

            # Nothing pulls this in inside a test VM, and podman's user-level wait
            # polls it for 90s before every container start.
            systemd.targets.network-online.wantedBy = [ "multi-user.target" ];

            # quadlet.nix puts `driver` in the containers group; server-users defines it.
            users.users.driver = {
              isNormalUser = true;
              group = "driver";
            };
            users.groups.driver = { };

            blizzard.quadlet = {
              containers.demo.containerConfig = container "one";
              # Off by choice, like a game server started by hand.
              containers.manual = {
                autoStart = false;
                containerConfig = container "one";
              };
              networks.demo.networkConfig.labels.marker = "one";
            };

            specialisation = {
              changed.configuration = {
                blizzard.quadlet.containers = {
                  demo.containerConfig = lib.mkForce (container "two");
                  manual.containerConfig = lib.mkForce (container "two");
                };
              };
              # A nixpkgs bump rewrites every network unit.
              network-changed.configuration = {
                blizzard.quadlet = {
                  containers.demo.containerConfig = lib.mkForce (container "two");
                  containers.manual.containerConfig = lib.mkForce (container "two");
                  networks.demo.networkConfig.labels.marker = lib.mkForce "two";
                };
              };
              removed.configuration = {
                blizzard.quadlet.containers = lib.mkForce { };
              };
            };

            environment.etc."demo-image.tar".source = image;
          };

        testScript = ''
          def as_containers(command):
              return machine.succeed(
                  "su containers -s /bin/sh -c "
                  f"'XDG_RUNTIME_DIR=/run/user/$(id -u containers) {command}'"
              )


          def invocation():
              return as_containers(
                  "systemctl --user show demo.service -p InvocationID --value"
              ).strip()


          def active(unit):
              status, _ = machine.execute(
                  "su containers -s /bin/sh -c "
                  "'XDG_RUNTIME_DIR=/run/user/$(id -u containers) "
                  f"systemctl --user is-active {unit}'"
              )
              return status == 0


          machine.wait_for_unit("multi-user.target")
          machine.wait_for_unit("user@1000.service")
          base = machine.succeed("readlink -f /run/current-system").strip()

          with subtest("a home with no config directory yet gets its units"):
              machine.wait_until_succeeds(
                  "test -L /home/containers/.config/containers/systemd/demo.container",
                  timeout=120,
              )
              machine.wait_until_succeeds(
                  "test -e /home/containers/.local/state/blizzard/quadlet-units",
                  timeout=120,
              )

          as_containers("podman load -i /etc/demo-image.tar")

          with subtest("the container starts from its declared definition"):
              # The first start ran before the image was loaded.
              as_containers("systemctl --user restart nixos-activation.service")
              machine.wait_for_unit("demo.service", user="containers")
              unit = as_containers("systemctl --user cat demo.service")
              assert "MARKER=one" in unit, unit
              assert not active("manual.service"), "a container that is off by choice started"

          before = invocation()

          with subtest("switching to a changed definition restarts the container"):
              machine.succeed(f"{base}/specialisation/changed/bin/switch-to-configuration switch")
              machine.wait_for_unit("demo.service", user="containers")

              unit = as_containers("systemctl --user cat demo.service")
              assert "MARKER=two" in unit, unit

              after = invocation()
              assert after != before, f"container was not restarted ({after})"
              # Its definition changed too, and it was not running.
              assert not active("manual.service"), "a changed container that was off started"

          with subtest("a changed network brings its containers back"):
              # Stopping the network stops its containers too.
              machine.succeed(
                  f"{base}/specialisation/network-changed/bin/switch-to-configuration switch"
              )
              machine.wait_until_succeeds(
                  "su containers -s /bin/sh -c "
                  "'XDG_RUNTIME_DIR=/run/user/$(id -u containers) "
                  "systemctl --user is-active demo.service'",
                  timeout=60,
              )

          with subtest("with no record of what runs, only running units restart"):
              machine.wait_for_unit("demo.service", user="containers")
              before = invocation()
              machine.succeed("rm /home/containers/.local/state/blizzard/quadlet-units")
              as_containers("systemctl --user restart nixos-activation.service")
              machine.wait_for_unit("demo.service", user="containers")
              assert invocation() != before, "a running container kept its old definition"
              assert not active("manual.service"), "a container that is off by choice started"

          with subtest("a removed container stops"):
              machine.succeed(f"{base}/specialisation/removed/bin/switch-to-configuration switch")
              assert not active("demo.service"), "a removed container still runs"
              assert "demo.container" not in machine.succeed(
                  "ls /home/containers/.config/containers/systemd"
              )
        '';
      };
    };
}
