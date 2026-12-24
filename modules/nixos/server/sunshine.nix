{
  flake.modules.nixos.sunshine =
    { config, pkgs, ... }:
    {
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
          # Wired LAN rarely drops packets, so spend less bitrate on recovery.
          fec_percentage = 10;
        };
      };

      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "stream-mode";
          runtimeInputs = [
            config.programs.hyprland.package
            pkgs.coreutils
            pkgs.procps
            pkgs.systemd
          ];
          text = ''
            dispatch() {
              hyprctl -i 0 dispatch "$1" >/dev/null
            }

            case "''${1:-}" in
              on)
                until systemctl --user --quiet is-active graphical-session.target; do
                  if (( SECONDS >= 60 )); then
                    echo "No desktop session is running." >&2
                    exit 1
                  fi
                  sleep 1
                done
                dispatch 'hl.dsp.dpms({ action = "enable" })'
                # hyprlock unlocks on this signal.
                pkill -USR1 -x -u "$UID" hyprlock || true
                systemctl --user start sunshine
                ;;
              off)
                # An ssh session cannot lock the desktop's session itself.
                dispatch 'hl.dsp.exec_cmd("loginctl lock-session")'
                ;;
              *)
                echo "usage: stream-mode on|off" >&2
                exit 1
                ;;
            esac
          '';
        })
      ];
    };
}
