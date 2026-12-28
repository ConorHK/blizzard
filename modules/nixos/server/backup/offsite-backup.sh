#!/usr/bin/env bash
set -euo pipefail
alert-send "Offsite backup started" "Leave the drive plugged in" 3 floppy_disk
systemctl start "$OFFSITE_MOUNT_UNIT"
install -d -o "$OFFSITE_OWNER" -g "$OFFSITE_OWNER" -m 0700 "$OFFSITE_MOUNT/restic"
trap 'systemctl stop "$OFFSITE_MOUNT_UNIT"' EXIT
systemctl start restic-backups-offsite.service
systemctl stop "$OFFSITE_MOUNT_UNIT"
trap - EXIT
alert-send "Offsite backup done" "Safe to unplug the drive" 3 white_check_mark
