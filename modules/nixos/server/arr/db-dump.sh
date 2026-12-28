#!/usr/bin/env bash
set -euo pipefail
dump() {
  local app=$1 db=$2 conf=$3
  local out=$ARR_DUMP_DIR/$app
  mkdir -p "$out"
  # Online backup API: consistent while the app writes.
  sqlite3 "$ARR_DATA/$app/$db" ".backup '$out/db.sqlite.tmp'"
  mv -f "$out/db.sqlite.tmp" "$out/db.sqlite"
  cp -f "$ARR_DATA/$app/$conf" "$out/"
}

# Paths relative to each app's config dir.
dump autobrr autobrr.db config.toml
dump bazarr db/bazarr.db config/config.yaml
dump lidarr lidarr.db config.xml
dump prowlarr prowlarr.db config.xml
dump qui qui.db config.toml
dump radarr radarr.db config.xml
dump sonarr sonarr.db config.xml
