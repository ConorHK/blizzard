{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      inherit (config.flake.testSupport) alertRecorder alertHelpers;
    in
    {
      checks.lockdown = pkgs.testers.runNixOSTest {
        name = "lockdown";

        nodes.machine = nodeArgs: {
          environment.systemPackages = [
            nodeArgs.config.blizzard.alerts.send
            pkgs.curl
          ];
          imports = [
            alertRecorder
            config.flake.modules.nixos.lockdown
          ];

          services.openssh.enable = true;
          users.users.conor.isNormalUser = true;
        };

        testScript = alertHelpers + ''
          def tap(body):
              machine.succeed(f"curl -sSf -d '{body}' http://127.0.0.1:8080/blizzard-test-lockdown")


          def titles():
              return [a["title"] for a in posts()]


          start_recorder()
          machine.wait_for_unit("lockdown-listen.service")
          machine.wait_for_unit("sshd.service")

          with subtest("an alert can carry a lockdown button for this host"):
              seen = len(posts())
              machine.succeed("ALERT_ACTION=lockdown ALERT_HOST=other alert-send Login 'someone'")
              alert = wait_for_posts(seen + 1)[seen]
              assert alert["actions"] == [{
                  "action": "http",
                  "label": "Lock down",
                  "url": "http://127.0.0.1:8080/blizzard-test-lockdown",
                  "method": "POST",
                  "body": "lockdown machine",
                  "clear": True,
              }], alert

          with subtest("alerts without an action carry no buttons"):
              seen = len(posts())
              machine.succeed("alert-send Plain 'no buttons'")
              alert = wait_for_posts(seen + 1)[seen]
              assert "actions" not in alert, alert

          with subtest("the button ends sessions and stops ssh"):
              machine.succeed('ssh-keygen -q -t ed25519 -N "" -f /root/id_test')
              machine.succeed(
                  "install -d -o conor -g users -m 700 /home/conor/.ssh && "
                  "install -o conor -g users -m 600 /root/id_test.pub "
                  "/home/conor/.ssh/authorized_keys"
              )
              machine.succeed(
                  "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "
                  "-i /root/id_test conor@127.0.0.1 'sleep 300' >/dev/null 2>&1 &"
              )
              machine.wait_until_succeeds("loginctl list-sessions --no-legend | grep -q conor")

              seen = len(posts())
              tap("lockdown elsewhere")
              tap("lockdown machine")
              alert = wait_for_posts(seen + 1)[seen]
              assert alert["title"] == "machine: Locked down", alert
              assert alert["priority"] == 5, alert
              assert alert["actions"][0]["body"] == "unlock machine", alert

              machine.wait_until_fails("loginctl list-sessions --no-legend | grep -q conor")
              machine.wait_until_fails("systemctl is-active sshd.service")
              assert machine.succeed("lockdown status").strip() == "locked down"
              assert titles().count("machine: Locked down") == 1, posts()

          with subtest("sshd will not start while locked down"):
              machine.succeed("systemctl start sshd.service")
              machine.fail("systemctl is-active sshd.service")

          with subtest("lockdown survives a reboot"):
              machine.shutdown()
              machine.start()
              start_recorder()
              machine.wait_for_unit("lockdown-boot.service")
              machine.succeed("test -e /run/agetty.autologged")
              machine.fail("systemctl is-active sshd.service")
              machine.wait_for_unit("lockdown-listen.service")

          with subtest("the unlock button restores ssh"):
              seen = len(posts())
              tap("unlock machine")
              alert = wait_for_posts(seen + 1)[seen]
              assert alert["title"] == "machine: Lockdown lifted", alert
              assert alert["actions"][0]["body"] == "lockdown machine", alert
              machine.wait_for_unit("sshd.service")
              assert machine.succeed("lockdown status").strip() == "open"
        '';
      };
    };
}
