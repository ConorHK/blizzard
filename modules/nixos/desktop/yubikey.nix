{
  flake.modules.nixos.yubikey =
    { pkgs, ... }:
    {
      services = {
        pcscd.enable = true;
        udev.packages = [ pkgs.yubikey-personalization ];
      };
      environment.systemPackages = [
        pkgs.age-plugin-yubikey
        pkgs.yubikey-manager
        pkgs.yubioath-flutter
      ];
    };
}
