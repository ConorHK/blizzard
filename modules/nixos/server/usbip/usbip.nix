{
  flake.modules.nixos = {
    usbip-server =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.blizzard.usbip;
        inherit (config.boot.kernelPackages) usbip;

        usbipBind = pkgs.writeShellApplication {
          name = "usbip-bind";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.gawk
            usbip
          ];
          runtimeEnv.USBIP_EXPORT_IDS = toString cfg.export;
          text = builtins.readFile ./usbip-bind.sh;
        };

        udevRule =
          usbId:
          let
            parts = lib.splitString ":" (lib.toLower usbId);
            vid = builtins.elemAt parts 0;
            pid = builtins.elemAt parts 1;
          in
          ''ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${vid}", ATTR{idProduct}=="${pid}", TAG+="systemd", ENV{SYSTEMD_WANTS}="usbip-bind.service"'';
      in
      {
        options.blizzard.usbip = {
          export = lib.mkOption {
            type = lib.types.listOf (lib.types.strMatching "[0-9a-fA-F]{4}:[0-9a-fA-F]{4}");
            default = [ ];
            example = [ "2357:0604" ];
            description = "USB VID:PID pairs to bind and export over USB/IP.";
          };
          allowedClients = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            example = [ "192.168.0.37" ];
            description = "IPv4 addresses allowed to connect to usbipd on TCP port 3240.";
          };
          bindPackage = lib.mkOption {
            type = lib.types.package;
            readOnly = true;
            default = usbipBind;
            description = "usbip-bind helper package.";
          };
        };

        config = {
          boot.kernelModules = [
            "usbip-core"
            "usbip-host"
          ];

          environment.systemPackages = [ usbip ];

          networking.firewall = lib.mkIf (cfg.allowedClients != [ ]) {
            extraCommands = lib.concatMapStringsSep "\n" (
              ip: "iptables -A nixos-fw -p tcp -s ${ip} --dport 3240 -j nixos-fw-accept"
            ) cfg.allowedClients;
            extraStopCommands = lib.concatMapStringsSep "\n" (
              ip: "iptables -D nixos-fw -p tcp -s ${ip} --dport 3240 -j nixos-fw-accept 2>/dev/null || true"
            ) cfg.allowedClients;
          };

          services.udev.extraRules = lib.concatMapStringsSep "\n" udevRule cfg.export;

          systemd.services = {
            usbipd = {
              description = "USB/IP host daemon";
              after = [ "network-online.target" ];
              wants = [ "network-online.target" ];
              wantedBy = [ "multi-user.target" ];
              serviceConfig = {
                ExecStart = "${usbip}/bin/usbipd";
                Restart = "always";
                RestartSec = "5s";
              };
            };

            usbip-bind = {
              description = "Bind configured USB devices to usbip-host";
              after = [ "usbipd.service" ];
              requires = [ "usbipd.service" ];
              wantedBy = [ "multi-user.target" ];
              serviceConfig = {
                Type = "oneshot";
                ExecStart = lib.getExe usbipBind;
              };
            };
          };
        };
      };

    usbip-client =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.blizzard.usbip;
        inherit (config.boot.kernelPackages) usbip;

        sanitize = s: lib.replaceStrings [ ":" "." ] [ "-" "-" ] s;

        mkAttachService =
          entry:
          let
            unitName = "usbip-attach-${sanitize entry.usbId}";
            attachScript = pkgs.writeShellApplication {
              name = unitName;
              runtimeInputs = [
                pkgs.coreutils
                pkgs.gawk
                usbip
              ];
              runtimeEnv = {
                USBIP_HOST = entry.host;
                USBIP_USB_ID = entry.usbId;
              };
              text = builtins.readFile ./usbip-attach.sh;
            };
          in
          lib.nameValuePair unitName {
            description = "Attach USB/IP device ${entry.usbId} from ${entry.host}";
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              Type = "simple";
              ExecStart = lib.getExe attachScript;
              Restart = "always";
              RestartSec = "5s";
            };
          };

        attachUnits = map (entry: "usbip-attach-${sanitize entry.usbId}.service") cfg.attach;

        # vhci_hcd does not propagate USB remote wakeup, so disable runtime
        # autosuspend after interface drivers like btusb finish binding.
        noAutosuspendRule =
          entry:
          let
            parts = lib.splitString ":" (lib.toLower entry.usbId);
            vid = builtins.elemAt parts 0;
            pid = builtins.elemAt parts 1;
          in
          ''ACTION=="add|change|bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", ATTRS{idVendor}=="${vid}", ATTRS{idProduct}=="${pid}", RUN+="/bin/sh -c 'test -w /sys$devpath/../power/control && echo on > /sys$devpath/../power/control || true'"'';
      in
      {
        options.blizzard.usbip.attach = lib.mkOption {
          type = lib.types.listOf (
            lib.types.submodule {
              options = {
                host = lib.mkOption {
                  type = lib.types.str;
                  example = "192.168.0.165";
                  description = "USB/IP server IP or hostname.";
                };
                usbId = lib.mkOption {
                  type = lib.types.strMatching "[0-9a-fA-F]{4}:[0-9a-fA-F]{4}";
                  example = "2357:0604";
                  description = "USB VID:PID to attach from the server.";
                };
              };
            }
          );
          default = [ ];
          description = "Remote USB/IP devices to attach to this host.";
        };

        config = {
          boot.kernelModules = [
            "usbip-core"
            "vhci-hcd"
          ];

          environment.systemPackages = [ usbip ];

          services.udev.extraRules = lib.concatMapStringsSep "\n" noAutosuspendRule cfg.attach;

          systemd.services = lib.listToAttrs (map mkAttachService cfg.attach);

          # Detach cleanly before sleep so vhci_hcd never stalls on a dead TCP socket after resume.
          powerManagement = lib.mkIf (attachUnits != [ ]) {
            powerDownCommands = lib.concatMapStringsSep "\n" (
              u: "${pkgs.systemd}/bin/systemctl stop ${u} || true"
            ) attachUnits;
            resumeCommands = lib.concatMapStringsSep "\n" (
              u: "${pkgs.systemd}/bin/systemctl start --no-block ${u} || true"
            ) attachUnits;
          };
        };
      };
  };
}
