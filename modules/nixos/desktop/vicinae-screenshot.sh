#!/usr/bin/env bash
# @vicinae.schemaVersion 1
# @vicinae.title Screenshot
# @vicinae.mode silent

# Wait for Vicinae's overlay to close before slurp grabs input.
setsid -f bash -c 'sleep 0.25 && exec screenshot' >/dev/null 2>&1
