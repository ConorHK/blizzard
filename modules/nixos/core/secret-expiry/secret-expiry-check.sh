#!/usr/bin/env bash
# usage: secret-expiry-check MANIFEST WARN_DAYS
set -euo pipefail

manifest=$1
warn_days=$2
now=$(date +%s)
broken=0

# Unit separator keeps empty fields.
while IFS=$'\x1f' read -r name file expires probe; do
  problems=()
  priority=3
  exp=""

  if [ -n "$probe" ]; then
    rc=0
    out=$("$probe" "$file" </dev/null) || rc=$?
    case $rc in
      0)
        if [ -n "$out" ] && ! exp=$(date -u -d "$out" +%s); then
          echo "$name: probe printed a bad date: $out"
          broken=1
          continue
        fi
        ;;
      3)
        alert-send "$name secret" "$out" 4 warning
        continue
        ;;
      *)
        echo "$name: probe failed with exit $rc"
        broken=1
        continue
        ;;
    esac
  fi

  if [ -z "$exp" ] && [ -n "$expires" ] && [ "$expires" != never ] \
    && ! exp=$(date -u -d "$expires" +%s); then
    echo "$name: bad expires date: $expires"
    broken=1
    continue
  fi

  if [ -n "$exp" ]; then
    day=$(date -u -d "@$exp" +%F)
    left=$(( (exp - now) / 86400 ))
    unit=days
    if (( left == 1 )); then unit=day; fi
    if (( exp <= now )); then
      problems+=("Expired on $day.")
      priority=4
    elif (( left < warn_days )); then
      problems+=("Expires in $left $unit, on $day.")
      if (( left <= 3 )); then priority=4; fi
    else
      echo "$name: expires on $day, in $left $unit"
    fi
  elif [ "$expires" != never ]; then
    problems+=("Expiry unknown. Set blizzard.secretExpiry.secrets.$name.expires.")
  fi

  if (( ${#problems[@]} )); then
    alert-send "$name secret" "${problems[*]}" "$priority" warning
  fi
done < <(jq -r '.[] | [.name, .file, .expires, .probe] | join("\u001f")' "$manifest")

exit "$broken"
