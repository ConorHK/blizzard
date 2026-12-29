{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      boot-test = pkgs.writeShellApplication {
        name = "boot-test";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
        ];
        text = builtins.readFile ../../../../../modules/nixos/core/bootloader/boot-test/boot-test.sh;
      };
    in
    {
      checks.boot-test = pkgs.runCommand "boot-test" { nativeBuildInputs = [ pkgs.jq ]; } ''
        ${pkgs.writeShellScript "boot-test-tests" (builtins.readFile ./boot-test-tests.sh)} ${lib.getExe boot-test}
        touch $out
      '';
    };
}
