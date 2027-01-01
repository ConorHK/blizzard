{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      # /storage/data is owned by containers, so a nested tmpfiles rule for
      # /storage/data/ncps/db fails with an unsafe path transition.
      checks.ncps = pkgs.testers.runNixOSTest {
        name = "ncps";

        nodes.machine =
          { lib, ... }:
          {
            imports = with config.flake.modules.nixos; [
              storage
              ncps
            ];

            options.blizzard.backup.jobs = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
            };

            config = {
              users = {
                users.containers = {
                  isNormalUser = true;
                  group = "containers";
                };
                groups.containers = { };
              };

              # 00-nixos.conf runs before ncps.conf, matching leprechaun's /storage/data owner.
              systemd = {
                targets.network-online.wantedBy = [ "multi-user.target" ];
                tmpfiles.rules = [
                  "d /storage 0755 root root -"
                  "d /storage/data 0775 containers containers -"
                ];
              };
            };
          };

        testScript = ''
          machine.wait_for_unit("multi-user.target")
          machine.wait_for_unit("ncps.service")
          machine.wait_for_open_port(8501)

          with subtest("db directory exists with ncps ownership and 0700 mode"):
              stat = machine.succeed("stat -c '%U:%G %a' /storage/data/ncps/db").strip()
              assert stat == "ncps:ncps 700", stat
              machine.succeed("test -f /storage/data/ncps/db/db.sqlite")

          with subtest("tmpfiles setup emits no unsafe path transition for ncps"):
              out = machine.succeed(
                  "journalctl -u systemd-tmpfiles-setup.service --no-pager"
              )
              assert "unsafe path transition" not in out, out
              recheck = machine.succeed("systemd-tmpfiles --create 2>&1")
              assert "unsafe path transition" not in recheck, recheck
        '';
      };
    };
}
