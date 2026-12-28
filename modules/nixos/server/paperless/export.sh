#!/usr/bin/env bash
set -euo pipefail
podman exec paperless document_exporter /usr/src/paperless/export \
  --delete --no-thumbnail --no-progress-bar
