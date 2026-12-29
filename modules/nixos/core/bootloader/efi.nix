{
  flake.modules.nixos.efi =
    { inputs, pkgs, ... }:
    {
      imports = [
        inputs.self.modules.nixos.boot-test
      ];

      environment.systemPackages = with pkgs; [
        efibootmgr
        efitools
        efivar
        fwupd
      ];
      boot.loader.efi.canTouchEfiVariables = true;
    };
}
