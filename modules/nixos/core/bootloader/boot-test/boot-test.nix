{
  flake.modules.nixos.boot-test =
    { lib, pkgs, ... }:
    let
      boot-test = pkgs.writeShellApplication {
        name = "boot-test";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.nh
          pkgs.nix
          pkgs.systemd
        ];
        text = builtins.readFile ./boot-test.sh;
      };
    in
    {
      environment.systemPackages = [ boot-test ];

      systemd.services.boot-test-cleanup = {
        description = "Clean up ephemeral boot-test generation after reverting";
        wantedBy = [ "multi-user.target" ];
        after = [
          "local-fs.target"
          "systemd-bless-boot.service"
        ];
        unitConfig.ConditionPathExists = "/var/lib/boot-test/state";
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${lib.getExe boot-test} cleanup";
        };
      };

      system.activationScripts.boot-test-clear.text = "${lib.getExe boot-test} on-activate || true";
    };
}
