{ config, ... }:
let
  inherit (config.flake) wrappers;
in
{
  nixpkgs.allowedUnfreePackages = [ "spotify" ];

  flake.modules.nixos.desktop =
    { pkgs, ... }:
    {
      imports = [
        wrappers.mpv.install
        wrappers.supersonic.install
        wrappers.zathura.install
      ];
      wrappers = {
        mpv.enable = true;
        supersonic.enable = true;
        zathura.enable = true;
      };

      environment.systemPackages = [ pkgs.spotify ];

      xdg.mime.defaultApplications."application/pdf" = "org.pwmt.zathura.desktop";
    };
}
