{
  flake.modules.nixos.sunshine =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.sunshine;

      # 256-byte HDMI 2.1 EDID (4K@120/60, 1440p@144/120/60, 1080p@120/60, HDR10)
      # validated at build time so the kernel accepts it cleanly.
      sunshineEdid =
        pkgs.runCommand "sunshine-edid"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.v4l-utils
            ];
          }
          ''
            mkdir -p $out/lib/firmware/edid
            python3 ${./edid.py} > $out/lib/firmware/edid/sunshine.bin
            edid-decode --check $out/lib/firmware/edid/sunshine.bin >/dev/null
          '';

      autoSuspend = pkgs.writeShellApplication {
        name = "sunshine-auto-suspend";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.procps
          pkgs.systemd
        ];
        text = builtins.readFile ./auto-suspend.sh;
      };

      streamMode = pkgs.writeShellApplication {
        name = "stream-mode";
        runtimeInputs = [
          autoSuspend
          config.programs.hyprland.package
          pkgs.coreutils
          pkgs.gnused
          pkgs.jq
          pkgs.libnotify
          pkgs.pipewire
          pkgs.procps
          pkgs.systemd
          pkgs.util-linux
          pkgs.wireplumber
        ]
        ++ lib.optional (config.wrappers.dunst.enable or false) config.wrappers.dunst.wrapper
        ++ lib.optional (config.wrappers.eww.enable or false) config.wrappers.eww.wrapper
        ++ lib.optional config.programs.steam.enable config.programs.steam.package;
        runtimeEnv = {
          STREAM_VIRTUAL_OUTPUT = if cfg.virtualOutput != null then cfg.virtualOutput else "";
          STREAM_FALLBACK_OUTPUT = cfg.fallbackOutput;
          STREAM_SUSPEND_DELAY = if cfg.suspendDelay != null then cfg.suspendDelay else "";
          STREAM_PHYSICAL_OUTPUTS = toString cfg.physicalOutputs;
        };
        text = builtins.readFile ./stream-mode.sh;
      };

      sunshineBigPicture = pkgs.writeShellApplication {
        name = "sunshine-big-picture";
        runtimeInputs = [
          config.programs.hyprland.package
          pkgs.coreutils
          pkgs.jq
          pkgs.procps
          pkgs.socat
          pkgs.util-linux
        ]
        ++ lib.optional config.programs.gamescope.enable config.programs.gamescope.package
        ++ lib.optional config.programs.steam.enable config.programs.steam.package;
        text = builtins.readFile ./big-picture.sh;
      };
    in
    {
      options.blizzard.sunshine = {
        virtualOutput = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "HDMI-A-2";
          description = "Unused GPU connector to enable with a virtual 4K120 HDR EDID for KMS streaming.";
        };
        physicalOutputs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [
            "DP-1"
            "DP-2"
          ];
          description = "Physical desktop monitors to disable while a stream is active.";
        };
        fallbackOutput = lib.mkOption {
          type = lib.types.str;
          default = "DP-1";
          description = "Monitor to stream if virtualOutput is unavailable.";
        };
        suspendDelay = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "15m";
          description = "Delay before suspending after a remote stream that started while locked. Null disables auto-suspend.";
        };
        edidPackage = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          default = sunshineEdid;
          description = "Generated virtual display EDID package.";
        };
        streamModePackage = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          default = streamMode;
          description = "stream-mode helper package.";
        };
        bigPicturePackage = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          default = sunshineBigPicture;
          description = "sunshine-big-picture watcher package.";
        };
      };

      config = {
        hardware.firmware = lib.mkIf (cfg.virtualOutput != null) [ sunshineEdid ];
        boot = {
          # Preload uhid so Sunshine's udev rule sets uaccess on /dev/uhid at boot.
          kernelModules = [ "uhid" ];
          # Reserve Sunshine's port block so outbound sockets cannot claim 47984 from Linux's ephemeral range at boot.
          kernel.sysctl."net.ipv4.ip_local_reserved_ports" = "47984-48010";
          initrd.extraFirmwarePaths = lib.mkIf (cfg.virtualOutput != null) [ "edid/sunshine.bin" ];
          kernelParams = lib.mkIf (cfg.virtualOutput != null) [
            "drm.edid_firmware=${cfg.virtualOutput}:edid/sunshine.bin"
            "video=${cfg.virtualOutput}:e"
          ];
        };

        services.sunshine = {
          enable = true;
          autoStart = true;
          capSysAdmin = true;
          openFirewall = true;
          settings = {
            # Portal capture pops the share picker at login.
            capture = "kms";
            # Vulkan encoding streams a black desktop on abhartach.
            encoder = "vaapi";
            # Sunshine default; resilient on WAN/Wi-Fi with zero latency penalty on wired LAN.
            fec_percentage = 20;
            # Advertise HEVC Main and Main10 (HDR).
            hevc_mode = 3;
            global_prep_cmd = builtins.toJSON [
              {
                do = "${lib.getExe streamMode} start";
                undo = "${lib.getExe streamMode} stop --remote";
              }
            ];
          };
          applications.apps = lib.mkDefault [
            {
              name = "Desktop";
              image-path = "desktop.png";
            }
            {
              name = "Steam Big Picture";
              image-path = "steam.png";
              cmd = "${lib.getExe sunshineBigPicture}";
              auto-detach = false;
              wait-all = false;
            }
          ];
        };

        # Grant cap_sys_nice alongside cap_sys_admin so VAAPI EGL keeps high GPU priority under load.
        security.wrappers.sunshine.capabilities = lib.mkForce "cap_sys_admin,cap_sys_nice+p";

        environment.systemPackages = [
          streamMode
          sunshineBigPicture
        ];
      };
    };
}
