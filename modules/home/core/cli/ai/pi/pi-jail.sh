#!/usr/bin/env bash
set -euo pipefail
# Allowlist jail: OS read-only, home hidden; the workspace and ~/.pi/agent stay writable.
# PI_JAIL_ALLOW, PI_JAIL_READ_ONLY and PI_JAIL_BWRAP_ARGS hold one entry per line.
# PI_JAIL_NETWORK, PI_JAIL_HOST_LOOPBACK and PI_JAIL_NEW_SESSION are on when set to 1.

home=$(readlink -f "$HOME")
cwd=$(readlink -f "$PWD")
# Binding home rw would defeat the tmpfs.
case "$home" in
  "$cwd" | "$cwd"/*)
    echo "pi-jail: workspace contains home; refusing" >&2
    exit 1
    ;;
esac
args=(
  --ro-bind / /
  # Hides D-Bus, agent and systemd sockets.
  --tmpfs /run
  --proc /proc
  --dev /dev
  --tmpfs /tmp
  --tmpfs "$home"
  --unshare-all
  --die-with-parent
)
# NixOS PATH and nix-ld live here.
if [ -L /run/current-system ]; then
  args+=(--symlink "$(readlink /run/current-system)" /run/current-system)
fi
resolv=$(readlink -f /etc/resolv.conf)
case "$resolv" in
  /run/*) args+=(--ro-bind "$resolv" "$resolv") ;;
esac
if [ -n "${XDG_RUNTIME_DIR-}" ]; then
  args+=(--perms 0700 --dir "$XDG_RUNTIME_DIR")
fi
# The daemon trusts by caller uid.
proxy=/run/pi-nix-daemon/socket
if [ -S "$proxy" ]; then
  args+=(--ro-bind "$proxy" /nix/var/nix/daemon-socket/socket)
fi
if [ "${PI_JAIL_NEW_SESSION-}" = 1 ]; then
  args+=(--new-session)
fi
lines() {
  [ -n "$1" ] && printf '%s\n' "$1"
}
expand() {
  local p="$1"
  # shellcheck disable=SC2088
  if [[ "$p" == "~/"* ]]; then p="$HOME/${p#"~/"}"; fi
  printf '%s' "$p"
}
# Resolved source, canonical-parent dest: bwrap
# cannot mount through symlinks.
bind() {
  local flag="$1" p="$2" src dest
  if [ ! -e "$p" ]; then
    echo "pi-jail: skipping missing $p" >&2
    return 0
  fi
  src=$(readlink -f "$p")
  dest="$(readlink -f "$(dirname "$p")")/$(basename "$p")"
  args+=("$flag" "$src" "$dest")
}
bind --bind "$cwd"
bind --bind "$HOME/.pi/agent"
# A session cannot rewrite next session's extensions.
bind --ro-bind "$HOME/.pi/agent/extensions"
bind --ro-bind "$HOME/.nix-profile"
mapfile -t allow < <(lines "${PI_JAIL_ALLOW-}")
for p in "${allow[@]}"; do bind --bind "$(expand "$p")"; done
mapfile -t ro < <(lines "${PI_JAIL_READ_ONLY-}")
for p in "${ro[@]}"; do bind --ro-bind "$(expand "$p")"; done
mapfile -t extra < <(lines "${PI_JAIL_BWRAP_ARGS-}")
if [ "${#extra[@]}" -gt 0 ]; then args+=("${extra[@]}"); fi
network=${PI_JAIL_NETWORK-}
loopback=${PI_JAIL_HOST_LOOPBACK-}
unset PI_JAIL_NETWORK PI_JAIL_HOST_LOOPBACK PI_JAIL_NEW_SESSION PI_JAIL_ALLOW PI_JAIL_READ_ONLY PI_JAIL_BWRAP_ARGS

if [ "$network" != 1 ]; then
  exec bwrap "${args[@]}" -- pi "$@"
fi
# No inbound forwards.
pasta_flags=(--config-net --quiet -t none -u none)
if [ "$loopback" != 1 ]; then
  pasta_flags+=(--no-map-gw -T none -U none)
fi
# pasta owns the netns; bwrap maps our uid back.
exec pasta "${pasta_flags[@]}" -- \
  bwrap "${args[@]}" --share-net --uid "$(id -u)" --gid "$(id -g)" -- pi "$@"
