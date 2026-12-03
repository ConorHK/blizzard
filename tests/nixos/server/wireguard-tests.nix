{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks.wireguard-gateway = pkgs.testers.runNixOSTest {
        name = "wireguard-gateway";

        nodes.machine.imports = [ config.flake.modules.nixos.wireguard-gateway ];

        testScript = ''
          PSK = "/var/lib/wireguard/wg0-phone-psk"
          PEER_USES_PSK = (
              f"test -s {PSK} && "
              f'[[ "$(wg show wg0 preshared-keys | cut -f2)" == "$(cat {PSK})" ]]'
          )


          def wait_for_psk():
              machine.wait_for_unit("wireguard-wg0.service")
              machine.wait_until_succeeds(PEER_USES_PSK, timeout=60)
              return machine.succeed(f"cat {PSK}").strip()


          with subtest("the phone peer uses a generated, root-only key"):
              psk = wait_for_psk()
              mode = machine.succeed(f"stat -c %a:%U {PSK}").strip()
              assert mode == "600:root", mode

          with subtest("a restart keeps the key"):
              machine.succeed("systemctl restart wireguard-wg0.service")
              assert wait_for_psk() == psk
        '';
      };
    };
}
