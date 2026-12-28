#!/usr/bin/env bash
set -euo pipefail
read -ra dbs <<<"$HISTER_DBS"
for db in "${dbs[@]}"; do
  # sqlite3 would create an empty file.
  [ -s "$HISTER_STATE_DIR/$db" ] || { echo "missing $HISTER_STATE_DIR/$db" >&2; exit 1; }
  sqlite3 "$HISTER_STATE_DIR/$db" ".backup '$HISTER_DUMP_DIR/$db.tmp'"
  mv -f "$HISTER_DUMP_DIR/$db.tmp" "$HISTER_DUMP_DIR/$db"
done
