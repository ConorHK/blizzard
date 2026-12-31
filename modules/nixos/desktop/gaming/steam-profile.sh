# shellcheck shell=bash
# Default to Wayland + HDR outside gamescope while letting gamescope sessions override them.
export PROTON_ENABLE_WAYLAND="${PROTON_ENABLE_WAYLAND:-1}"
export PROTON_ENABLE_HDR="${PROTON_ENABLE_HDR:-1}"
