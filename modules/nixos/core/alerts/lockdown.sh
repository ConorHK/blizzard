#!/usr/bin/env bash
# usage: lockdown on|off|status
set -euo pipefail

case ${1:-status} in
  on)
    mkdir -p "$(dirname "$LOCKDOWN_FLAG")"
    touch "$LOCKDOWN_FLAG"
    # Spends tty1's one autologin so a bare getty cannot hand it out.
    touch /run/agetty.autologged

    systemctl stop sshd.service || true
    if [ "$LOCKDOWN_TAILSCALE" = true ]; then tailscale set --ssh=false || true; fi

    # Sent first, since ending sessions may end the caller too.
    ALERT_ACTION=unlock alert-send "Locked down" \
      "Sessions ended, SSH off until unlock." 5 rotating_light

    # Ending the whole user also kills tmux and other processes that outlive a session.
    loginctl list-sessions --json=short \
      | jq -r '.[] | select(.class == "user") | "\(.uid) \(.session)"' \
      | while read -r uid session; do
          if [ "$uid" = 0 ]; then
            loginctl terminate-session "$session" < /dev/null || true
          else
            loginctl terminate-user "$uid" < /dev/null || true
          fi
        done
    ;;
  off)
    rm -f "$LOCKDOWN_FLAG"
    if [ "$LOCKDOWN_TAILSCALE" = true ]; then tailscale set --ssh="$LOCKDOWN_TAILSCALE_SSH" || true; fi
    if [ "$LOCKDOWN_SSHD" = true ]; then systemctl start sshd.service; fi
    ALERT_ACTION=lockdown alert-send "Lockdown lifted" "SSH is back on." 3 unlock
    ;;
  status)
    if [ -e "$LOCKDOWN_FLAG" ]; then echo "locked down"; else echo "open"; fi
    ;;
  *)
    echo "usage: lockdown on|off|status" >&2
    exit 2
    ;;
esac
