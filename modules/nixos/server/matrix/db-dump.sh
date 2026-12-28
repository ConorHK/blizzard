#!/usr/bin/env bash
set -euo pipefail
dir=$MATRIX_DUMP_DIR
mkdir -p "$dir"

runuser -u matrix-synapse -- pg_dump --clean --if-exists matrix-synapse \
  | gzip >"$dir/synapse.sql.gz.tmp"
mv -f "$dir/synapse.sql.gz.tmp" "$dir/synapse.sql.gz"

# Live SQLite copies tear; .backup does not.
snapshot() {
  [ -f "$1" ] || return 0
  sqlite3 "$1" ".backup '$2'"
}
snapshot /var/lib/mautrix-whatsapp/mautrix-whatsapp.db "$dir/whatsapp.db"
snapshot /var/lib/mautrix-discord/mautrix-discord.db "$dir/discord.db"
snapshot /var/lib/mautrix-meta-facebook/mautrix-meta.db "$dir/facebook.db"
snapshot /var/lib/mautrix-meta-instagram/mautrix-meta.db "$dir/instagram.db"
