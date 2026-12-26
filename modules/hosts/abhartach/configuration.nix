{
  flake.modules.nixos."nixosConfigurations/abhartach" =
    { config, pkgs, ... }:
    let
      # Quiet-gaming tuning for the Radeon RX 7900 XT. Lowering the power
      # cap (default 282W) cuts heat at the source so the firmware fan
      # curve ramps less; the small undervolt claws back the lost
      # performance. Fan control is left to firmware so zero-RPM idle
      # (silent) is preserved. GPU key comes from `lact cli list`.
      lactConfig = (pkgs.formats.yaml { }).generate "lact-config.yaml" {
        version = 6;
        daemon = {
          log_level = "info";
          admin_group = "wheel";
          disable_clocks_cleanup = false;
        };
        apply_settings_timer = 5;
        current_profile = null;
        auto_switch_profiles = false;
        gpus."1002:744C-1458:240C-0000:03:00.0" = {
          fan_control_enabled = false;
          power_cap = 255.0;
          voltage_offset = -30;
          # VRAM clock switching flickers the 144Hz LG.
          performance_level = "manual";
          power_states.memory_clock = [ 3 ];
        };
      };
    in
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
      };

      networking = {
        hostName = "abhartach";
        ipv4.address = "192.168.0.38";
        # Lets Moonlight wake the PC.
        interfaces.enp13s0.wakeOnLan.enable = true;
      };

      # Both NICs share the LAN, so otherwise Wi-Fi answers ARP for the wired IP and NetworkManager drops its route as a conflict.
      boot.kernel.sysctl."net.ipv4.conf.all.arp_ignore" = 1;

      # venus advertises our LAN range; keep LAN local.
      services.tailscale.extraSetFlags = [ "--accept-routes=false" ];

      security.sudo.wheelNeedsPassword = false;

      # LACT rewrites its config at runtime, so seed a writable copy each
      # rebuild rather than a read-only /nix/store symlink. This repo is
      # the source of truth; GUI edits persist only until the next switch.
      system.activationScripts.lactConfig.text = ''
        install -Dm644 ${lactConfig} /etc/lact/config.yaml
      '';
      systemd.services.lactd.restartTriggers = [ lactConfig ];

      system = {
        stateVersion = "25.05";
        autoUpgrade.enable = false;
      };
    };
}
