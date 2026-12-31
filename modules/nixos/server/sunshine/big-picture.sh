#!/usr/bin/env bash
set -euo pipefail
state_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"
display_file="$state_dir/display"
watcher_pid_file="$state_dir/watcher.pid"
mkdir -p "$state_dir"
printf '%s\n' "$$" > "$watcher_pid_file"

gs_pid=""
cleanup() {
  if [ -n "$gs_pid" ] && kill -0 "$gs_pid" 2>/dev/null; then
    kill -TERM "$gs_pid" 2>/dev/null || true
    for _ in $(seq 1 20); do
      kill -0 "$gs_pid" 2>/dev/null || break
      sleep 0.25
    done
    kill -KILL "$gs_pid" 2>/dev/null || true
  fi
  rm -f "$watcher_pid_file"
}
trap 'cleanup; exit 0' INT TERM
trap 'rm -f "$watcher_pid_file"' EXIT

hctl() {
  hyprctl -i 0 "$@"
}

read_display() {
  stream_w=""
  stream_h=""
  stream_fps=""
  stream_hdr=""
  [ -f "$display_file" ] || return 0
  while IFS='=' read -r k v; do
    case "$k" in
      STREAM_WIDTH) stream_w="$v" ;;
      STREAM_HEIGHT) stream_h="$v" ;;
      STREAM_FPS) stream_fps="$v" ;;
      STREAM_HDR) stream_hdr="$v" ;;
    esac
  done < "$display_file"
}

find_window() {
  local filter="$1"
  hctl clients -j 2>/dev/null | jq -r "[.[] | select($filter) | .address][0] // empty"
}

run_gamescope() {
  local stream_w="" stream_h="" stream_fps="" stream_hdr=""
  read_display
  local w="${stream_w:-${SUNSHINE_CLIENT_WIDTH:-2560}}"
  local h="${stream_h:-${SUNSHINE_CLIENT_HEIGHT:-1440}}"
  local fps="${stream_fps:-${SUNSHINE_CLIENT_FPS:-60}}"
  local hdr="${stream_hdr:-${SUNSHINE_CLIENT_HDR:-0}}"

  if [ -z "${WAYLAND_DISPLAY:-}" ]; then
    for sock in "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/wayland-[0-9]*; do
      if [ -S "$sock" ]; then
        export WAYLAND_DISPLAY="${sock##*/}"
        break
      fi
    done
  fi

  # A running desktop Steam instance would hijack `-gamepadui` outside gamescope.
  if pgrep -x -u "$UID" steam >/dev/null; then
    steam -shutdown >/dev/null 2>&1 || true
    for _ in $(seq 1 30); do
      pgrep -x -u "$UID" steam >/dev/null || break
      sleep 0.5
    done
    if pgrep -x -u "$UID" steam >/dev/null; then
      pkill -TERM -x -u "$UID" steam 2>/dev/null || true
      for _ in $(seq 1 10); do
        pgrep -x -u "$UID" steam >/dev/null || break
        sleep 0.5
      done
    fi
  fi

  local gs_args=(
    --backend wayland
    -W "$w"
    -H "$h"
    -w "$w"
    -h "$h"
    -r "$fps"
    -f
    -e
  )

  # Keep Proton on gamescope's XWayland + WSI path so -e composites the overlay and HDR natively.
  export PROTON_ENABLE_WAYLAND=0
  if [ "$hdr" = "1" ] || [ "$hdr" = "true" ]; then
    gs_args+=(--hdr-enabled)
    export ENABLE_GAMESCOPE_WSI=1
    export DXVK_HDR=1
    export PROTON_ENABLE_HDR=1
  fi

  gamescope "${gs_args[@]}" -- steam -gamepadui &
  gs_pid=$!

  local addr=""
  for _ in $(seq 1 60); do
    kill -0 "$gs_pid" 2>/dev/null || break
    addr=$(find_window '.class == "gamescope"')
    [ -n "$addr" ] && break
    sleep 0.25
  done

  if [ -n "$addr" ]; then
    hctl dispatch "hl.dsp.window.move({ workspace = \"name:stream\", window = \"$addr\" })" >/dev/null || true
    hctl dispatch 'hl.dsp.focus({ workspace = "name:stream" })' >/dev/null || true
  fi

  wait "$gs_pid"
}

run_direct() {
  if pgrep -x -u "$UID" steam >/dev/null; then
    setsid steam steam://open/bigpicture >/dev/null 2>&1 &
  else
    setsid steam -gamepadui >/dev/null 2>&1 &
  fi

  local addr=""
  for _ in $(seq 1 90); do
    addr=$(find_window '.class == "steam" and .initialTitle == "Steam Big Picture Mode"')
    [ -n "$addr" ] && break
    sleep 0.5
  done
  [ -n "$addr" ] || exit 1

  hctl dispatch "hl.dsp.window.move({ workspace = \"name:stream\", window = \"$addr\" })" >/dev/null || true
  hctl dispatch 'hl.dsp.focus({ workspace = "name:stream" })' >/dev/null || true

  local sig="${HYPRLAND_INSTANCE_SIGNATURE:-$(hctl instances -j | jq -r '.[0].instance // empty')}"
  local sock="${XDG_RUNTIME_DIR}/hypr/${sig}/.socket2.sock"
  [ -S "$sock" ] || exit 1

  local watched="${addr#0x}"
  while read -r line; do
    case "$line" in
      "closewindow>>$watched")
        # Steam briefly recreates the Big Picture window on resolution switches.
        sleep 1.5
        local next_addr
        next_addr=$(find_window '.class == "steam" and .initialTitle == "Steam Big Picture Mode"')
        if [ -z "$next_addr" ]; then
          exit 0
        fi
        watched="${next_addr#0x}"
        ;;
    esac
  done < <(socat -u UNIX-CONNECT:"$sock" -)
}

if command -v gamescope >/dev/null 2>&1; then
  run_gamescope
else
  run_direct
fi
