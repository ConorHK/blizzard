{
  # sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=0+2+7+12 --wipe-slot=tpm2 /dev/nvme0n1p2 --tpm2-with-pin=<yes/omit>
  flake.modules.nixos.secure-boot =
    {
      inputs,
      pkgs,
      lib,
      ...
    }:
    {
      imports = [
        inputs.lanzaboote.nixosModules.lanzaboote
        inputs.self.modules.nixos.efi
      ];

      environment.systemPackages = [
        pkgs.sbctl
      ];

      # Requires:
      # sbctl create-keys
      # sbctl enroll-keys --microsoft
      boot.loader.systemd-boot.enable = lib.mkForce false;
      boot.lanzaboote = {
        enable = true;
        pkiBundle = "/var/lib/sbctl";
        bootCounting.initialTries = 2;
      };

      # Bless a new boot entry only after multi-user services come up.
      systemd.targets.boot-complete.after = [ "multi-user.target" ];
    };
}
