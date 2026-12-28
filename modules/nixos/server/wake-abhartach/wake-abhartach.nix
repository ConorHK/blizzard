{
  flake.modules.nixos.wake-abhartach =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "wake-abhartach";
          runtimeInputs = [ pkgs.wakeonlan ];
          text = builtins.readFile ./wake-abhartach.sh;
        })
      ];
    };
}
