{ lib, config, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      puca = config.flake.nixosConfigurations.puca.config;
      abhartach = config.flake.nixosConfigurations.abhartach.config;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.usbip =
        pkgs.runCommand "usbip-check"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.gawk
            ];
          }
          ''
            # Verify module wiring on puca (server) and abhartach (client).
            ${lib.optionalString (!(builtins.elem "usbip-host" puca.boot.kernelModules)) ''
              echo "puca missing usbip-host kernel module" >&2; exit 1
            ''}
            ${lib.optionalString (!(builtins.elem "vhci-hcd" abhartach.boot.kernelModules)) ''
              echo "abhartach missing vhci-hcd kernel module" >&2; exit 1
            ''}
            ${lib.optionalString (!(puca.systemd.services ? usbipd && puca.systemd.services ? usbip-bind)) ''
              echo "puca missing usbipd or usbip-bind systemd services" >&2; exit 1
            ''}
            ${lib.optionalString (!(abhartach.systemd.services ? usbip-attach-2357-0604)) ''
              echo "abhartach missing usbip-attach-2357-0604 systemd service" >&2; exit 1
            ''}
            ${lib.optionalString (!(lib.hasInfix "power/control" abhartach.services.udev.extraRules)) ''
              echo "abhartach missing udev rule disabling USB autosuspend for usbip devices" >&2; exit 1
            ''}

            # Verify usbip-bind binds only the configured VID:PID and skips already-bound devices.
            tmp=$(mktemp -d)
            cat > "$tmp/usbip" <<'MOCK'
            #!${pkgs.bash}/bin/bash
            if [ "$1" = "list" ]; then
              printf 'busid=3-2#usbid=2357:0604#\nbusid=3-3#usbid=10c4:ea60#\n'
            elif [ "$1" = "bind" ]; then
              printf '%s\n' "$3" >> "$MOCK_LOG"
            fi
            MOCK
            chmod +x "$tmp/usbip"
            PATH="$tmp:$PATH" MOCK_LOG="$tmp/bound.log" USBIP_EXPORT_IDS="2357:0604" \
              bash ${../../../modules/nixos/server/usbip/usbip-bind.sh}
            [ "$(cat "$tmp/bound.log")" = "3-2" ]

            # Verify usbip-attach parses remote busid and detaches cleanly on SIGTERM.
            cat > "$tmp/usbip" <<'MOCK'
            #!${pkgs.bash}/bin/bash
            case "$1" in
              port)
                if [ -f "$MOCK_ATTACHED" ]; then
                  printf 'Port 00: <Port in Use> at Full Speed(12Mbps)\n       TP-Link : TP-Link UB500 Adapter (2357:0604)\n'
                fi
                ;;
              list)
                printf 'Exportable USB devices\n - 192.168.0.165\n        3-2: TP-Link : TP-Link UB500 Adapter (2357:0604)\n'
                ;;
              attach)
                printf 'attach:%s:%s\n' "$3" "$5" >> "$MOCK_LOG"
                touch "$MOCK_ATTACHED"
                ;;
              detach)
                printf 'detach:%s\n' "$3" >> "$MOCK_LOG"
                rm -f "$MOCK_ATTACHED"
                ;;
            esac
            MOCK
            chmod +x "$tmp/usbip"
            PATH="$tmp:$PATH" MOCK_LOG="$tmp/attach.log" MOCK_ATTACHED="$tmp/attached" \
              USBIP_HOST="192.168.0.165" USBIP_USB_ID="2357:0604" \
              bash ${../../../modules/nixos/server/usbip/usbip-attach.sh} &
            pid=$!
            for _ in $(seq 1 20); do
              [ -f "$tmp/attached" ] && break
              sleep 0.1
            done
            kill -TERM "$pid"
            wait "$pid"
            grep -qx 'attach:192.168.0.165:3-2' "$tmp/attach.log"
            grep -qx 'detach:00' "$tmp/attach.log"

            touch $out
          '';
    };
}
