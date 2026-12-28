#!/usr/bin/env bash
set -euo pipefail
state_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"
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

sig="${HYPRLAND_INSTANCE_SIGNATURE:-$(hctl instances -j | jq -r '.[0].instance // empty')}"
sock="${XDG_RUNTIME_DIR}/hypr/${sig}/.socket2.sock"
[ -S "$sock" ] || exit 1

watched="${addr#0x}"
while read -r line; do
  case "$line" in
    "closewindow>>$watched")
      # Steam briefly recreates the Big Picture window on resolution switches.
      sleep 1.5
      next_addr=$(find_bp)
      if [ -z "$next_addr" ]; then
        exit 0
      fi
      watched="${next_addr#0x}"
      ;;
  esac
done < <(socat -u UNIX-CONNECT:"$sock" -)
