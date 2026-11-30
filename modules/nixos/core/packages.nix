{
  flake.modules.nixos.core =
    { lib, pkgs, ... }:
    {
      environment.systemPackages = lib.attrValues {
        inherit (pkgs)
          dig
          dix
          file
          git
          killall
          lsof
          pciutils
          ripgrep
          tree
          unzip
          usbutils
          wget
          zip
          ;
      };

      programs.htop.enable = true;
    };
}
