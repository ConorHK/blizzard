{
  flake.modules.nixos.desktop =
    { pkgs, ... }:
    {
      programs = {
        dconf.enable = true;
      };
      environment.systemPackages = [
        pkgs.pwvucontrol
        pkgs.qpwgraph
        pkgs.wiremix
      ];

      services = {
        fwupd.enable = true;
        udisks2.enable = true;
      };
    };
}
