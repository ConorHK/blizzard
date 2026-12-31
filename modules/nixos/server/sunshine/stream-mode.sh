#!/usr/bin/env bash
set -euo pipefail
state_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"
state_file="$state_dir/state"
display_file="$state_dir/display"
lock_file="$state_dir/lock"
breakout_flag="$state_dir/local-breakout"
watcher_pid_file="$state_dir/watcher.pid"
suspend_unit="sunshine-post-stream-suspend"

virtual_output=$STREAM_VIRTUAL_OUTPUT
fallback_output=$STREAM_FALLBACK_OUTPUT
suspend_delay=$STREAM_SUSPEND_DELAY
read -ra physical_outputs <<<"$STREAM_PHYSICAL_OUTPUTS"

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

  local was_locked=0 prev_ws=1 prev_sink="" inhibit_pid=""
  if [ ! -f "$state_file" ]; then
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
  else
    read_state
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

  local w="${SUNSHINE_CLIENT_WIDTH:-2560}"
  local h="${SUNSHINE_CLIENT_HEIGHT:-1440}"
  local f="${SUNSHINE_CLIENT_FPS:-60}"
  local hdr="${SUNSHINE_CLIENT_HDR:-false}"
  local mode
  mode=$(select_mode "$target" "$w" "$h" "$f")
  [ -n "$mode" ] || mode=preferred

  if [ "$hdr" = "true" ] || [ "$hdr" = "1" ]; then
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

  local actual_w="$w" actual_h="$h" actual_fps="$f" hdr_flag=0
  if [ "$hdr" = "true" ] || [ "$hdr" = "1" ]; then
    hdr_flag=1
  fi
  local mon_dims
  mon_dims=$(hctl monitors -j 2>/dev/null | jq -r --arg o "$target" \
    '.[] | select(.name == $o) | "\(.width) \(.height) \(.refreshRate | round)"' | head -n1 || true)
  if [ -n "$mon_dims" ]; then
    read -r actual_w actual_h actual_fps <<<"$mon_dims"
  fi
  printf 'STREAM_WIDTH=%s\nSTREAM_HEIGHT=%s\nSTREAM_FPS=%s\nSTREAM_HDR=%s\n' \
    "$actual_w" "$actual_h" "$actual_fps" "$hdr_flag" > "$display_file"

  for out in "${physical_outputs[@]}"; do
    [ "$out" = "$target" ] && continue
    hctl eval "hl.monitor({ output = \"$out\", disabled = true })" >/dev/null || true
  done

  hctl eval "hl.workspace_rule({ workspace = \"name:stream\", monitor = \"$target\", default = true })" >/dev/null
  hctl eval 'hl.config({ misc = { vrr = 0 }, input = { follow_mouse = 1 }, cursor = { inactive_timeout = 3 }, general = { gaps_in = 0, gaps_out = 0, border_size = 0 }, animations = { enabled = false } })' >/dev/null
  # Keep GNOME Keyring unlock prompts off the stream workspace without unlocking the keyring.
  hctl eval 'hl.window_rule({ match = { class = "^([Gg]cr-prompter|org\\.gnome\\.Gcr\\.Prompter)$" }, workspace = "'"$prev_ws"' silent", no_initial_focus = true })' >/dev/null
  hctl eval 'hl.window_rule({ match = { class = "^(gamescope)$" }, workspace = "name:stream", fullscreen = true })' >/dev/null
  hctl eval 'hl.window_rule({ match = { class = "^(steam)$", initial_title = "^(Steam Big Picture Mode)$" }, workspace = "name:stream", fullscreen = true })' >/dev/null
  hctl eval 'hl.window_rule({ match = { workspace = "name:stream", class = "negative:^(gamescope)$", initial_title = "negative:^(Steam Big Picture Mode)$" }, float = true, center = true })' >/dev/null
  while read -r addr pinned; do
    [ -n "$addr" ] || continue
    if [ "$pinned" = "true" ]; then
      hctl dispatch "hl.dsp.window.pin({ window = \"$addr\" })" >/dev/null || true
    fi
    hctl dispatch "hl.dsp.window.move({ workspace = \"$prev_ws\", window = \"$addr\", silent = true })" >/dev/null || true
  done < <(hctl clients -j 2>/dev/null | jq -r '.[] | select((.class // "") | test("^(gcr-prompter|org\\.gnome\\.gcr\\.prompter)$"; "i")) | "\(.address) \(.pinned)"' || true)
  hctl dispatch 'hl.dsp.focus({ workspace = "name:stream" })' >/dev/null
}

cmd_stop() {
  local mode="${1:---remote}"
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

  if command -v steam >/dev/null 2>&1 && pgrep -x -u "$UID" steam >/dev/null && ! pgrep -x -u "$UID" gamescope >/dev/null; then
    setsid steam steam://close/bigpicture </dev/null >/dev/null 2>&1 9>&- || true
  fi

  # Re-enable physical outputs before reload so Hyprland never transitions through 0 outputs.
  for out in "${physical_outputs[@]}"; do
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

  rm -f "$state_file" "$display_file" "$breakout_flag"

  if [ "$is_local" -eq 1 ]; then
    systemctl --user stop "$suspend_unit.timer" 2>/dev/null || true
    notify-send "Stream ended" "Desktop restored" 2>/dev/null || true
  elif [ "$was_locked" -eq 1 ]; then
    hctl dispatch 'hl.dsp.exec_cmd("loginctl lock-session")' >/dev/null || true
    hctl dispatch 'hl.dsp.dpms({ action = "disable" })' >/dev/null || true
    if [ -n "$suspend_delay" ]; then
      systemctl --user stop "$suspend_unit.timer" 2>/dev/null || true
      systemd-run --user --unit="$suspend_unit" --on-active="$suspend_delay" \
        "$(command -v sunshine-auto-suspend)" >/dev/null 2>&1 || true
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

case "${1:-}" in
  start|on)
    exec 9>"$lock_file"
    flock 9
    cmd_start
    ;;
  stop|off)
    exec 9>"$lock_file"
    flock 9
    cmd_stop "${2:---remote}"
    ;;
  breakout)
    cmd_breakout
    ;;
  *)
    echo "usage: stream-mode start|stop [--local|--remote]|breakout" >&2
    exit 1
    ;;
esac
