#!/usr/bin/env bash
set -euo pipefail
problems=$(mktemp)
trap 'install -m 644 "$problems" "$DRILL_STATUS"' EXIT
alert() {
  echo "$1" >>"$problems"
  alert-send "Restore drill failed" "$BACKUP_NAME: $1" 4 warning
}
snap=$(restic snapshots --json --latest 1 | jq -c 'max_by(.time) // empty' || true)
if [ -z "$snap" ]; then
  alert "No snapshot to restore from"
  exit 0
fi
id=$(jq -r .id <<<"$snap")
taken=$(date -d "$(jq -r .time <<<"$snap")" +%s)

listing=$(mktemp)
if ! restic ls --json "$id" | jq -r 'select(.type == "file") | .path' >"$listing"; then
  alert "Could not list latest snapshot"
  exit 0
fi

checked=0
missing=()
bad=()
mapfile -t roots <"$BACKUP_PATHS"
for root in "${roots[@]}"; do
  if ! jq -e --arg p "$root" 'any(.paths[]; . == $p)' <<<"$snap" >/dev/null; then
    missing+=("$root")
    continue
  fi
  while IFS= read -r f; do
    # Skip files changed, renamed or gone since; ctime
    # catches log rotation, which keeps mtime. The hour
    # covers writes between ZFS snapshot and restic.
    changed=$(stat -c %Z -- "$f" 2>/dev/null) || continue
    [ "$changed" -lt $((taken - 3600)) ] || continue
    if restic dump "$id" "$f" | cmp -s - "$f"; then
      checked=$((checked + 1))
    else
      bad+=("$f")
    fi
  done < <(awk -v p="$root/" 'index($0, p) == 1' "$listing" | shuf -n 3)
done

# Matching bytes can still be a torn database.
work=$(mktemp -d -p /var/tmp)
dbs=0
corrupt=()
while IFS= read -r f; do
  case "$f" in
    *.sql.gz)
      # pg_dump and mariadb-dump write this footer last.
      if restic dump "$id" "$f" | gzip -dc | tail -n 5 | grep -qi 'dump complete'; then
        dbs=$((dbs + 1))
      else
        corrupt+=("$f")
      fi
      ;;
    *)
      rm -f "$work"/check.db*
      if ! restic dump "$id" "$f" >"$work/check.db"; then
        corrupt+=("$f")
        continue
      fi
      # Some apps use .db for other formats.
      printf 'SQLite format 3\0' | cmp -s -n 16 - "$work/check.db" || continue
      if [ "$(sqlite3 "$work/check.db" 'PRAGMA integrity_check' 2>&1)" = ok ]; then
        dbs=$((dbs + 1))
      else
        corrupt+=("$f")
      fi
      ;;
  esac
done < <(grep -E '\.(db|sqlite3?|sql\.gz)$' "$listing")
rm -rf "$work"

if [ "${#missing[@]}" -gt 0 ]; then
  printf 'missing from snapshot: %s\n' "${missing[@]}"
  alert "${#missing[@]} backup paths missing from snapshot"
fi
if [ "${#bad[@]}" -gt 0 ]; then
  printf 'differs from disk: %s\n' "${bad[@]}"
  alert "${#bad[@]} restored files differ from disk"
fi
if [ "${#corrupt[@]}" -gt 0 ]; then
  printf 'corrupt database: %s\n' "${corrupt[@]}"
  alert "${#corrupt[@]} restored databases are corrupt"
fi
if [ "$checked" -eq 0 ] && [ "${#bad[@]}" -eq 0 ] && [ "${#missing[@]}" -eq 0 ]; then
  alert "Restore drill compared no files"
fi
echo "restore drill: $checked files match, $dbs databases intact"
