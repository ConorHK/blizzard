#!/usr/bin/env bash
set -euo pipefail
state=${STATE_DIRECTORY:?}

mapfile -t failed < <(systemctl list-units --state=failed --plain --no-legend --full | cut -d' ' -f1)

for unit in "${failed[@]}"; do
  # Units with an OnFailure hook already paged when they failed.
  if [ -n "$(systemctl show -P OnFailure "$unit")" ] || [ -e "$state/$unit" ]; then
    continue
  fi
  alert-send "Unit failed" "$unit failed, check journalctl -u $unit" 4 warning
  touch "$state/$unit"
done

for stamp in "$state"/*; do
  [ -e "$stamp" ] || break
  unit=${stamp##*/}
  if ! printf '%s\n' "${failed[@]}" | grep -qxF "$unit"; then
    rm "$stamp"
  fi
done
