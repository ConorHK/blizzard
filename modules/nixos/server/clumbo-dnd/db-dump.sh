#!/usr/bin/env bash
set -euo pipefail
db="$CLUMBO_STATE_DIR/clumbo.sqlite"
# sqlite3 would create an empty file.
[ -s "$db" ] || { echo "missing $db" >&2; exit 1; }
sqlite3 "$db" ".backup '$CLUMBO_DUMP_DIR/clumbo.sqlite.tmp'"
mv -f "$CLUMBO_DUMP_DIR/clumbo.sqlite.tmp" "$CLUMBO_DUMP_DIR/clumbo.sqlite"
