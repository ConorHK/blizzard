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
            python3 - > $out/lib/firmware/edid/sunshine.bin <<'PY'
            import struct, sys

            def checksum(block: bytearray) -> bytearray:
                assert len(block) == 128
                block[127] = (-sum(block[:127])) & 0xFF
                return block

            def dtd(
                pclk_khz,
                h_act,
                h_blank,
                v_act,
                v_blank,
                h_fp,
                h_sync,
                v_fp,
                v_sync,
                h_mm=1210,
                v_mm=680,
                h_pol=1,
                v_pol=1,
            ):
                b = bytearray(18)
                struct.pack_into("<H", b, 0, pclk_khz // 10)
                b[2] = h_act & 0xFF
                b[3] = h_blank & 0xFF
                b[4] = ((h_act >> 8) & 0xF) << 4 | ((h_blank >> 8) & 0xF)
                b[5] = v_act & 0xFF
                b[6] = v_blank & 0xFF
                b[7] = ((v_act >> 8) & 0xF) << 4 | ((v_blank >> 8) & 0xF)
                b[8] = h_fp & 0xFF
                b[9] = h_sync & 0xFF
                b[10] = ((v_fp & 0xF) << 4) | (v_sync & 0xF)
                b[11] = (
                    (((h_fp >> 8) & 0x3) << 6)
                    | (((h_sync >> 8) & 0x3) << 4)
                    | (((v_fp >> 4) & 0x3) << 2)
                    | ((v_sync >> 4) & 0x3)
                )
                b[12] = h_mm & 0xFF
                b[13] = v_mm & 0xFF
                b[14] = (((h_mm >> 8) & 0xF) << 4) | ((v_mm >> 8) & 0xF)
                b[17] = 0x18 | ((v_pol & 1) << 2) | ((h_pol & 1) << 1)
                return b

            b0 = bytearray(128)
            b0[0:8] = bytes([0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00])
            mfg = ((ord("B") - 64) << 10) | ((ord("L") - 64) << 5) | (ord("Z") - 64)
            struct.pack_into(">H", b0, 8, mfg)
            struct.pack_into("<H", b0, 10, 0x0001)
            struct.pack_into("<I", b0, 12, 0)
            b0[16] = 1
            b0[17] = 2026 - 1990
            b0[18] = 1
            b0[19] = 3
            b0[20] = 0x80
            b0[21] = 121
            b0[22] = 68
            b0[23] = 120
            b0[24] = 0x0E

            rx, ry = round(0.640 * 1024), round(0.330 * 1024)
            gx, gy = round(0.300 * 1024), round(0.600 * 1024)
            bx, by = round(0.150 * 1024), round(0.060 * 1024)
            wx, wy = round(0.3127 * 1024), round(0.3290 * 1024)
            b0[25] = ((rx & 3) << 6) | ((ry & 3) << 4) | ((gx & 3) << 2) | (gy & 3)
            b0[26] = ((bx & 3) << 6) | ((by & 3) << 4) | ((wx & 3) << 2) | (wy & 3)
            b0[27:35] = bytes([rx >> 2, ry >> 2, gx >> 2, gy >> 2, bx >> 2, by >> 2, wx >> 2, wy >> 2])
            b0[35:38] = bytes([0x20, 0x00, 0x00])

            std = [
                (1920, 3, 60),
                (1680, 0, 60),
                (1600, 3, 60),
                (1440, 0, 60),
                (1280, 0, 60),
                (1280, 3, 60),
            ]
            for i in range(8):
                if i < len(std):
                    w, ar, hz = std[i]
                    b0[38 + 2 * i] = (w // 8) - 31
                    b0[39 + 2 * i] = (ar << 6) | (hz - 60)
                else:
                    b0[38 + 2 * i] = 0x01
                    b0[39 + 2 * i] = 0x01

            b0[54:72] = dtd(594000, 3840, 560, 2160, 90, 176, 88, 8, 10, h_pol=1, v_pol=1)
            b0[72:90] = dtd(241500, 2560, 160, 1440, 41, 48, 32, 3, 5, h_pol=1, v_pol=0)
            b0[90:108] = bytes([
                0x00, 0x00, 0x00, 0xFD, 0x00,
                24, 144,
                30, 255,
                120,
                0x00,
                0x0A, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20,
            ])
            b0[108:126] = bytes([0x00, 0x00, 0x00, 0xFC, 0x00]) + b"Blizzard TV\n "
            b0[126] = 1
            checksum(b0)

            b1 = bytearray(128)
            b1[0] = 0x02
            b1[1] = 0x03

            dbc = bytearray()
            vics = [97, 118, 95, 63, 16, 4]
            dbc.append((2 << 5) | len(vics))
            dbc.extend(vics)
            audio = [0x09, 0x06, 0x05, 0x0D, 0x06, 0x05]
            dbc.append((1 << 5) | len(audio))
            dbc.extend(audio)
            sadb = [0x0F, 0x00, 0x00]
            dbc.append((4 << 5) | len(sadb))
            dbc.extend(sadb)
            hdmi_vsdb = [0x03, 0x0C, 0x00, 0x10, 0x00, 0x10, 0x3C]
            dbc.append((3 << 5) | len(hdmi_vsdb))
            dbc.extend(hdmi_vsdb)
            hf_vsdb = [0xD8, 0x5D, 0xC4, 0x01, 0x78, 0x80, 0x50]
            dbc.append((3 << 5) | len(hf_vsdb))
            dbc.extend(hf_vsdb)
            vcdb = [0x00, 0xCE]
            dbc.append((7 << 5) | len(vcdb))
            dbc.extend(vcdb)
            col_db = [0x05, 0xC0, 0x00]
            dbc.append((7 << 5) | len(col_db))
            dbc.extend(col_db)
            hdr_db = [0x06, 0x05, 0x01, 0x89, 0x64, 0x10]
            dbc.append((7 << 5) | len(hdr_db))
            dbc.extend(hdr_db)

            dtd_offset = 4 + len(dbc)
            b1[2] = dtd_offset
            b1[3] = 0xF1
            b1[4:dtd_offset] = dbc

            pos = dtd_offset
            extra_dtds = [
                dtd(497760, 2560, 160, 1440, 85, 48, 32, 3, 5, h_pol=1, v_pol=0),
                dtd(568720, 2560, 80, 1440, 56, 8, 48, 16, 8, h_pol=1, v_pol=0),
                dtd(297000, 1920, 280, 1080, 45, 88, 44, 4, 5, h_pol=1, v_pol=1),
            ]
            for d in extra_dtds:
                if pos + 18 <= 127:
                    b1[pos : pos + 18] = d
                    pos += 18
            checksum(b1)

            sys.stdout.buffer.write(b0 + b1)
            PY
            edid-decode --check $out/lib/firmware/edid/sunshine.bin >/dev/null
          '';

      autoSuspend = pkgs.writeShellApplication {
        name = "sunshine-auto-suspend";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.procps
          pkgs.systemd
        ];
        text = ''
          state_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"

          # Abort if a new stream started or someone unlocked the desk.
          [ -e "$state_dir/state" ] && exit 0
          pgrep -x -u "$UID" hyprlock >/dev/null || exit 0

          while read -r sid _; do
            [ -n "$sid" ] || continue
            if [ "$(loginctl show-session "$sid" -p Remote --value 2>/dev/null || true)" = "yes" ]; then
              exit 0
            fi
          done < <(loginctl list-sessions --no-legend)

          systemctl suspend
        '';
      };

      physicalOutputsLiteral = lib.concatMapStringsSep " " lib.escapeShellArg cfg.physicalOutputs;

      streamMode = pkgs.writeShellApplication {
        name = "stream-mode";
        runtimeInputs = [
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
        text = ''
          state_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"
          state_file="$state_dir/state"
          lock_file="$state_dir/lock"
          breakout_flag="$state_dir/local-breakout"
          watcher_pid_file="$state_dir/watcher.pid"
          suspend_unit="sunshine-post-stream-suspend"

          virtual_output=${lib.escapeShellArg (if cfg.virtualOutput != null then cfg.virtualOutput else "")}
          fallback_output=${lib.escapeShellArg cfg.fallbackOutput}
          suspend_delay=${lib.escapeShellArg (if cfg.suspendDelay != null then cfg.suspendDelay else "")}
          physical_outputs=(${physicalOutputsLiteral})

          mkdir -p "$state_dir"

          hctl() {
            hyprctl -i 0 "$@"
          }

          wait_for_session() {
            local deadline=$((SECONDS + 60))
            until systemctl --user --quiet is-active graphical-session.target; do
              if (( SECONDS >= deadline )); then
                echo "No desktop session is running." >&2
                exit 1
              fi
              sleep 1
            done
          }

          select_mode() {
            local out="$1" w="$2" h="$3" f="$4"
            hctl monitors all -j | jq -r \
              --arg o "$out" --argjson w "$w" --argjson h "$h" --argjson f "$f" '
                .[] | select(.name == $o) | .availableModes
                | map(capture("(?<w>[0-9]+)x(?<h>[0-9]+)@(?<r>[0-9.]+)Hz") | {w: (.w | tonumber), h: (.h | tonumber), r: (.r | tonumber)})
                | map(select(.w <= $w and .h <= $h and .r <= $f + 1))
                | max_by([.w * .h, .r]) // empty
                | "\(.w)x\(.h)@\(.r)"'
          }

          read_state() {
            was_locked=0
            prev_ws=1
            prev_sink=""
            inhibit_pid=""
            [ -f "$state_file" ] || return 0
            while IFS='=' read -r k v; do
              case "$k" in
                WAS_LOCKED) was_locked="$v" ;;
                PREV_WS) prev_ws="$v" ;;
                PREV_SINK) prev_sink="$v" ;;
                INHIBIT_PID) inhibit_pid="$v" ;;
              esac
            done < "$state_file"
          }

          cmd_start() {
            wait_for_session
            systemctl --user stop "$suspend_unit.timer" 2>/dev/null || true
            rm -f "$breakout_flag"

            if [ ! -f "$state_file" ]; then
              local was_locked=0 prev_ws=1 prev_sink="" inhibit_pid=""
              if pgrep -x -u "$UID" hyprlock >/dev/null; then
                was_locked=1
              fi

              prev_ws=$(hctl activeworkspace -j 2>/dev/null | jq -r '.id // 1' || echo 1)
              if ! [[ "$prev_ws" =~ ^[0-9]+$ ]] || [ "$prev_ws" -le 0 ]; then
                prev_ws=1
              fi

              prev_sink=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null \
                | sed -n 's/.*node\.name = "\([^"]*\)".*/\1/p' | head -n1 || true)
              case "$prev_sink" in
                sink-sunshine-*) prev_sink="" ;;
              esac

              # Gamepad uinput events do not reset Wayland idle timers, so hold a sleep/idle inhibitor.
              # Close FD 9 and detach so the inhibitor never holds flock or Sunshine's prep-cmd pipes.
              setsid systemd-inhibit --what=idle:sleep --who=sunshine --why="Active Moonlight stream" sleep infinity </dev/null >/dev/null 2>&1 9>&- &
              inhibit_pid=$!

              printf 'WAS_LOCKED=%s\nPREV_WS=%s\nPREV_SINK=%s\nINHIBIT_PID=%s\n' \
                "$was_locked" "$prev_ws" "$prev_sink" "$inhibit_pid" > "$state_file"
            fi

            hctl dispatch 'hl.dsp.dpms({ action = "enable" })' >/dev/null || true
            pkill -USR1 -x -u "$UID" hyprlock || true

            if command -v dunstctl >/dev/null 2>&1; then
              dunstctl set-paused true 2>/dev/null || true
            fi
            if command -v eww >/dev/null 2>&1; then
              eww close-all 2>/dev/null || true
            fi

            local target="$fallback_output"
            if [ -n "$virtual_output" ] && hctl monitors all -j | jq -e --arg o "$virtual_output" 'any(.[]; .name == $o)' >/dev/null; then
              target="$virtual_output"
            fi

            # Enable a previously disabled output at "auto" first so it never overlaps DP-1 at 0x0.
            if hctl monitors all -j | jq -e --arg o "$target" 'any(.[]; .name == $o and .disabled == true)' >/dev/null; then
              hctl eval "hl.monitor({ output = \"$target\", disabled = false, mode = \"preferred\", position = \"auto\", scale = \"1\" })" >/dev/null
              for _ in $(seq 1 15); do
                if hctl monitors all -j | jq -e --arg o "$target" 'any(.[]; .name == $o and (.availableModes | length) > 0)' >/dev/null; then
                  break
                fi
                sleep 0.1
              done
            fi

            local w="''${SUNSHINE_CLIENT_WIDTH:-2560}"
            local h="''${SUNSHINE_CLIENT_HEIGHT:-1440}"
            local f="''${SUNSHINE_CLIENT_FPS:-60}"
            local hdr="''${SUNSHINE_CLIENT_HDR:-false}"
            local mode
            mode=$(select_mode "$target" "$w" "$h" "$f")
            [ -n "$mode" ] || mode=preferred

            if [ "$hdr" = "true" ]; then
              hctl eval "hl.monitor({ output = \"$target\", disabled = false, mode = \"$mode\", position = \"auto\", scale = \"1\", bitdepth = 10, cm = \"hdr\" })" >/dev/null
            else
              hctl eval "hl.monitor({ output = \"$target\", disabled = false, mode = \"$mode\", position = \"auto\", scale = \"1\" })" >/dev/null
            fi

            # Confirm target is active before disabling physical monitors so Hyprland never spawns FALLBACK.
            local target_active=0
            for _ in $(seq 1 20); do
              if hctl monitors -j | jq -e --arg o "$target" 'any(.[]; .name == $o and (.disabled | not))' >/dev/null; then
                target_active=1
                break
              fi
              sleep 0.1
            done

            if [ "$target_active" -eq 0 ] && [ "$target" != "$fallback_output" ]; then
              target="$fallback_output"
              mode=$(select_mode "$target" "$w" "$h" "$f")
              [ -n "$mode" ] || mode=preferred
              hctl eval "hl.monitor({ output = \"$target\", disabled = false, mode = \"$mode\", position = \"auto\", scale = \"1\" })" >/dev/null
            fi

            for out in "''${physical_outputs[@]}"; do
              [ "$out" = "$target" ] && continue
              hctl eval "hl.monitor({ output = \"$out\", disabled = true })" >/dev/null || true
            done

            hctl eval "hl.workspace_rule({ workspace = \"name:stream\", monitor = \"$target\", default = true })" >/dev/null
            hctl eval 'hl.config({ misc = { vrr = 0 }, input = { follow_mouse = 1 }, cursor = { inactive_timeout = 3 }, general = { gaps_in = 0, gaps_out = 0, border_size = 0 }, animations = { enabled = false } })' >/dev/null
            hctl eval 'hl.window_rule({ match = { class = "^(steam)$", initial_title = "^(Steam Big Picture Mode)$" }, workspace = "name:stream", fullscreen = true })' >/dev/null
            hctl eval 'hl.window_rule({ match = { workspace = "name:stream", initial_title = "negative:^(Steam Big Picture Mode)$" }, float = true, center = true })' >/dev/null
            hctl dispatch 'hl.dsp.focus({ workspace = "name:stream" })' >/dev/null
          }

          cmd_stop() {
            local mode="''${1:---remote}"
            local is_local=0
            if [ "$mode" = "--local" ] || [ -e "$breakout_flag" ]; then
              is_local=1
            fi

            if [ ! -f "$state_file" ] && [ "$is_local" -eq 0 ]; then
              exit 0
            fi

            local was_locked=0 prev_ws=1 prev_sink="" inhibit_pid=""
            read_state

            if [ -n "$inhibit_pid" ]; then
              kill "$inhibit_pid" 2>/dev/null || true
            fi
            if [ -f "$watcher_pid_file" ]; then
              local wpid
              wpid=$(cat "$watcher_pid_file" 2>/dev/null || true)
              [ -n "$wpid" ] && kill "$wpid" 2>/dev/null || true
              rm -f "$watcher_pid_file"
            fi

            if command -v steam >/dev/null 2>&1 && pgrep -x -u "$UID" steam >/dev/null; then
              setsid steam steam://close/bigpicture </dev/null >/dev/null 2>&1 9>&- || true
            fi

            # Re-enable physical outputs before reload so Hyprland never transitions through 0 outputs.
            for out in "''${physical_outputs[@]}"; do
              hctl eval "hl.monitor({ output = \"$out\", disabled = false, mode = \"preferred\", position = \"auto\", scale = \"1\" })" >/dev/null || true
            done

            hctl reload >/dev/null || true
            hctl dispatch 'hl.dsp.dpms({ action = "enable" })' >/dev/null || true
            hctl dispatch "hl.dsp.focus({ workspace = $prev_ws })" >/dev/null || true

            if [ -n "$prev_sink" ]; then
              local sink_id
              sink_id=$(pw-dump 2>/dev/null | jq -r --arg name "$prev_sink" \
                '[.[] | select(.info.props."media.class" == "Audio/Sink" and .info.props."node.name" == $name) | .id][0] // empty' || true)
              if [ -n "$sink_id" ]; then
                wpctl set-default "$sink_id" 2>/dev/null || true
              fi
            fi

            if command -v dunstctl >/dev/null 2>&1; then
              dunstctl set-paused false 2>/dev/null || true
            fi
            systemctl --user restart sidebar.service 2>/dev/null || true

            rm -f "$state_file" "$breakout_flag"

            if [ "$is_local" -eq 1 ]; then
              systemctl --user stop "$suspend_unit.timer" 2>/dev/null || true
              notify-send "Stream ended" "Desktop restored" 2>/dev/null || true
            elif [ "$was_locked" -eq 1 ]; then
              hctl dispatch 'hl.dsp.exec_cmd("loginctl lock-session")' >/dev/null || true
              hctl dispatch 'hl.dsp.dpms({ action = "disable" })' >/dev/null || true
              if [ -n "$suspend_delay" ]; then
                systemctl --user stop "$suspend_unit.timer" 2>/dev/null || true
                systemd-run --user --unit="$suspend_unit" --on-active="$suspend_delay" \
                  ${lib.getExe autoSuspend} >/dev/null 2>&1 || true
              fi
            fi
          }

          cmd_breakout() {
            touch "$breakout_flag"
            if [ -f "$watcher_pid_file" ]; then
              local wpid
              wpid=$(cat "$watcher_pid_file" 2>/dev/null || true)
              [ -n "$wpid" ] && kill "$wpid" 2>/dev/null || true
            fi
            systemctl --user restart sunshine.service 2>/dev/null || true
            exec 9>"$lock_file"
            flock 9
            cmd_stop --local
          }

          case "''${1:-}" in
            start|on)
              exec 9>"$lock_file"
              flock 9
              cmd_start
              ;;
            stop|off)
              exec 9>"$lock_file"
              flock 9
              cmd_stop "''${2:---remote}"
              ;;
            breakout)
              cmd_breakout
              ;;
            *)
              echo "usage: stream-mode start|stop [--local|--remote]|breakout" >&2
              exit 1
              ;;
          esac
        '';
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
        ++ lib.optional config.programs.steam.enable config.programs.steam.package;
        text = ''
          state_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"
          watcher_pid_file="$state_dir/watcher.pid"
          mkdir -p "$state_dir"
          printf '%s\n' "$$" > "$watcher_pid_file"
          trap 'rm -f "$watcher_pid_file"; exit 0' INT TERM EXIT

          hctl() {
            hyprctl -i 0 "$@"
          }

          find_bp() {
            hctl clients -j 2>/dev/null | jq -r \
              '[.[] | select(.class == "steam" and .initialTitle == "Steam Big Picture Mode") | .address][0] // empty'
          }

          if pgrep -x -u "$UID" steam >/dev/null; then
            setsid steam steam://open/bigpicture >/dev/null 2>&1 &
          else
            setsid steam -gamepadui >/dev/null 2>&1 &
          fi

          addr=""
          for _ in $(seq 1 90); do
            addr=$(find_bp)
            [ -n "$addr" ] && break
            sleep 0.5
          done
          [ -n "$addr" ] || exit 1

          hctl dispatch "hl.dsp.window.move({ workspace = \"name:stream\", window = \"$addr\" })" >/dev/null || true
          hctl dispatch 'hl.dsp.focus({ workspace = "name:stream" })' >/dev/null || true

          sig="''${HYPRLAND_INSTANCE_SIGNATURE:-$(hctl instances -j | jq -r '.[0].instance // empty')}"
          sock="''${XDG_RUNTIME_DIR}/hypr/''${sig}/.socket2.sock"
          [ -S "$sock" ] || exit 1

          watched="''${addr#0x}"
          while read -r line; do
            case "$line" in
              "closewindow>>$watched")
                # Steam briefly recreates the Big Picture window on resolution switches.
                sleep 1.5
                next_addr=$(find_bp)
                if [ -z "$next_addr" ]; then
                  exit 0
                fi
                watched="''${next_addr#0x}"
                ;;
            esac
          done < <(socat -u UNIX-CONNECT:"$sock" -)
        '';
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
        boot = lib.mkIf (cfg.virtualOutput != null) {
          initrd.extraFirmwarePaths = [ "edid/sunshine.bin" ];
          kernelParams = [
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

        environment.systemPackages = [
          streamMode
          sunshineBigPicture
        ];
      };
    };
}
