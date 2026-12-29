{ inputs, lib, ... }:
let
  shortRev = inputs.self.shortRev or inputs.self.dirtyShortRev or null;
in
{
  flake.modules.nixos.core = {
    system = {
      configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
      nixos.tags = lib.optional (shortRev != null) shortRev;
    };

    time.timeZone = "Europe/Dublin";
    i18n.defaultLocale = "en_IE.UTF-8";

    boot.tmp.cleanOnBoot = true;
    zramSwap.enable = true;

    services = {
      fstrim.enable = true;
      irqbalance.enable = true;
    };

    systemd.oomd = {
      enable = true;
      enableSystemSlice = true;
      enableUserSlices = true;
    };
  };
}
