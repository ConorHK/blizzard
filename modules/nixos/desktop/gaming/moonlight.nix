{
  flake.modules.nixos.moonlight =
    { lib, pkgs, ... }:
    let
      remotePlay = pkgs.writeShellApplication {
        name = "remote-play";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.libnotify
          pkgs.moonlight-qt
          pkgs.netcat
          pkgs.openssh
        ];
        text = ''
          lan_ip="192.168.0.38"
          moonlight_conf="$HOME/.config/Moonlight Game Streaming Project/Moonlight.conf"

          lan_ready() {
            nc -z -w 1 "$lan_ip" 47984 2>/dev/null
          }

          sunshine_ready() {
            lan_ready || nc -z -w 2 abhartach 47984 2>/dev/null
          }

          if ! sunshine_ready; then
            echo "Waking abhartach..."
            notify-send -a "RemotePlay" "Waking abhartach…" "Starting Sunshine stream once online" 2>/dev/null || true
            ssh sluagh wake-abhartach
            until sunshine_ready; do
              if (( SECONDS >= 180 )); then
                echo "abhartach Sunshine did not become reachable." >&2
                notify-send -u critical -a "RemotePlay" "Failed to wake abhartach" "Sunshine did not become reachable" 2>/dev/null || true
                exit 1
              fi
              sleep 2
            done
          fi

          host="abhartach"
          if lan_ready; then
            if [ -f "$moonlight_conf" ] && grep -Fq "$lan_ip" "$moonlight_conf"; then
              host="$lan_ip"
            fi
            profile=(--bitrate 30000)
          else
            # 1200B fits inside Tailscale's 1280B MTU without pushing keyframes past Sunshine's 4-block FEC limit.
            profile=(--packet-size 1200 --bitrate 10000 --video-codec HEVC)
          fi

          moonlight stream "$host" "Steam Big Picture" "''${profile[@]}" --quit-after "$@"
        '';
      };

      remotePlayDesktop = pkgs.makeDesktopItem {
        name = "remote-play";
        desktopName = "RemotePlay";
        genericName = "Game Streaming";
        comment = "Wake abhartach and stream Steam Big Picture via Moonlight";
        exec = lib.getExe remotePlay;
        icon = "moonlight";
        categories = [
          "Game"
          "Network"
        ];
        keywords = [
          "remoteplay"
          "remote play"
          "steam"
          "big picture"
          "moonlight"
          "stream"
          "abhartach"
          "gaming"
        ];
      };
    in
    {
      environment.systemPackages = [
        pkgs.moonlight-qt
        remotePlay
        remotePlayDesktop
      ];
    };
}
