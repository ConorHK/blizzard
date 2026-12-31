{
  flake.modules.nixos."nixosConfigurations/abhartach" =
    { config, ... }:
    {
      age.rekey.hostPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOBeGvQMzAFPToh87kRuK4ogdA3OCFXIiEPuohfcLPWx";

      wrappers.hyprlock.monitor = "DP-1";
      wrappers.eww.output = "DP-1";

      age.secrets = {
        home-backup-password = {
          rekeyFile = ./secrets/home-backup-password.age;
          generator.script = "alnum";
        };
        # B2 key scoped to the bucket.
        home-backup-b2.rekeyFile = ./secrets/home-backup-b2.age;
      };

      blizzard = {
        bitbang.shareMembers = [ "goose" ];
        backup.jobs.home = {
          passwordFile = config.age.secrets.home-backup-password.path;
          environmentFile = config.age.secrets.home-backup-b2.path;
        };
        sunshine = {
          # HDMI-A-2 exists only on the RX 7900 XT (not the Ryzen iGPU), avoiding multi-GPU connector collisions.
          virtualOutput = "HDMI-A-2";
          physicalOutputs = [
            "DP-1"
            "DP-2"
          ];
          fallbackOutput = "DP-1";
          suspendDelay = "15m";
        };
        usbip.attach = [
          {
            host = "192.168.0.165";
            usbId = "2357:0604";
          }
        ];
      };

      networking = {
        hostName = "abhartach";
        ipv4.address = "192.168.0.37";
        # Lets Moonlight wake the PC.
        interfaces.enp13s0.wakeOnLan.enable = true;
      };

      # Both NICs share the LAN, so otherwise Wi-Fi answers ARP for the wired IP and NetworkManager drops its route as a conflict.
      boot.kernel.sysctl."net.ipv4.conf.all.arp_ignore" = 1;

      services = {
        # Advertise Sunshine on wired Ethernet only so Moonlight learns enp13s0's WoL MAC instead of Wi-Fi's.
        avahi.settings.server.allow-interfaces = [ "enp13s0" ];
        # venus advertises our LAN range; keep LAN local.
        tailscale.extraSetFlags = [ "--accept-routes=false" ];
      };

      security.sudo.wheelNeedsPassword = false;

      # LACT rewrites its config at runtime, so seed a writable copy each
      # rebuild rather than a read-only /nix/store symlink. This repo is
      # the source of truth; GUI edits persist only until the next switch.
      system.activationScripts.lactConfig.text = ''
        install -Dm644 ${./lact.yaml} /etc/lact/config.yaml
      '';
      systemd.services.lactd.restartTriggers = [ ./lact.yaml ];

      system = {
        stateVersion = "25.05";
        autoUpgrade.enable = false;
      };
    };
}
