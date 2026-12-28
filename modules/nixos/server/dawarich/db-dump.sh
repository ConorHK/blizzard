#!/usr/bin/env bash
set -euo pipefail
dir=$DAWARICH_DUMP_DIR
mkdir -p "$dir"
podman exec dawarich-db pg_dumpall --clean --if-exists --username=postgres \
  | gzip >"$dir/dawarich.sql.gz.tmp"
mv -f "$dir/dawarich.sql.gz.tmp" "$dir/dawarich.sql.gz"
