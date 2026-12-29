#!/usr/bin/env bash

# Arms a NixOS generation for one reboot only via systemd-boot oneshot entries.
# Usage: boot-test [nh os boot args...] | status | keep | cancel

STATE_FILE="${BOOT_TEST_STATE_FILE:-/var/lib/boot-test/state}"
SYSTEM_PROFILE="${BOOT_TEST_PROFILE:-/nix/var/nix/profiles/system}"
BOOTED_SYSTEM="${BOOT_TEST_BOOTED_SYSTEM:-/run/booted-system}"
CURRENT_SYSTEM="${BOOT_TEST_CURRENT_SYSTEM:-/run/current-system}"
BOOT_ID_FILE="${BOOT_TEST_BOOT_ID_FILE:-/proc/sys/kernel/random/boot_id}"

usage() {
    cat <<'EOF'
Usage:
  boot-test [nh os boot args...]   Build and arm a generation for one reboot
  boot-test status                 Show current boot-test state
  boot-test keep                   Promote the test generation to default
  boot-test cancel                 Cancel a pending test before rebooting
EOF
}

as_root() {
    if [ "${EUID:-$(id -u)}" -eq 0 ] || [ -n "${BOOT_TEST_NO_SUDO:-}" ]; then
        "$@"
    else
        sudo "$@"
    fi
}

profile_gen() {
    local link
    link=$(readlink "$SYSTEM_PROFILE")
    link=${link##*/}
    if [[ "$link" =~ ^system-([0-9]+)-link$ ]]; then
        echo "${BASH_REMATCH[1]}"
        return
    fi
    echo "Unexpected system profile link: $link" >&2
    return 1
}

entry_id_for_gen() {
    local gen=$1 entries count
    entries=$(
        as_root bootctl list --json=short | jq -r --arg gen "$gen" '
            .[]
            | select(.id | test("^nixos-generation-" + $gen + "(\\.conf$|-[0-9a-zA-Z]+(\\+[0-9]+(-[0-9]+)?)?\\.efi$)"))
            | .id
        '
    )
    if [ -z "$entries" ]; then
        count=0
    else
        count=$(printf '%s\n' "$entries" | wc -l | tr -d ' ')
    fi
    if [ "$count" -ne 1 ]; then
        echo "Expected 1 bootctl entry for generation $gen, found $count" >&2
        return 1
    fi
    printf '%s\n' "$entries"
}

OLD_GEN=""
OLD_SYSTEM=""
OLD_ENTRY=""
TEST_GEN=""
TEST_SYSTEM=""
TEST_ENTRY=""
ARMED_BOOT_ID=""

read_state() {
    local key val
    while IFS='=' read -r key val; do
        case "$key" in
            OLD_GEN) OLD_GEN=$val ;;
            OLD_SYSTEM) OLD_SYSTEM=$val ;;
            OLD_ENTRY) OLD_ENTRY=$val ;;
            TEST_GEN) TEST_GEN=$val ;;
            TEST_SYSTEM) TEST_SYSTEM=$val ;;
            TEST_ENTRY) TEST_ENTRY=$val ;;
            ARMED_BOOT_ID) ARMED_BOOT_ID=$val ;;
        esac
    done <"$STATE_FILE"
}

write_state() {
    local dir tmp
    dir=$(dirname "$STATE_FILE")
    tmp="${STATE_FILE}.tmp.$$"
    as_root install -d -m 0755 "$dir"
    as_root tee "$tmp" >/dev/null <<EOF
OLD_GEN=$OLD_GEN
OLD_SYSTEM=$OLD_SYSTEM
OLD_ENTRY=$OLD_ENTRY
TEST_GEN=$TEST_GEN
TEST_SYSTEM=$TEST_SYSTEM
TEST_ENTRY=$TEST_ENTRY
ARMED_BOOT_ID=$ARMED_BOOT_ID
EOF
    as_root mv -f "$tmp" "$STATE_FILE"
}

clear_efi() {
    as_root bootctl set-default "" >/dev/null 2>&1 || true
    as_root bootctl set-oneshot "" >/dev/null 2>&1 || true
}

revert_test() {
    local current_gen profile_dir booted current
    clear_efi
    current_gen=$(profile_gen)
    profile_dir=$(dirname "$SYSTEM_PROFILE")
    if [ "$current_gen" = "$TEST_GEN" ] && [ -L "$profile_dir/system-${OLD_GEN}-link" ]; then
        as_root nix-env -p "$SYSTEM_PROFILE" --switch-generation "$OLD_GEN"
    fi
    booted=$(readlink -f "$BOOTED_SYSTEM" 2>/dev/null || true)
    current=$(readlink -f "$CURRENT_SYSTEM" 2>/dev/null || true)
    if [ -L "$profile_dir/system-${TEST_GEN}-link" ] \
        && [ "$TEST_SYSTEM" != "$booted" ] \
        && [ "$TEST_SYSTEM" != "$current" ]; then
        as_root nix-env -p "$SYSTEM_PROFILE" --delete-generations "$TEST_GEN"
    fi
    if [ -x "$SYSTEM_PROFILE/bin/switch-to-configuration" ]; then
        as_root "$SYSTEM_PROFILE/bin/switch-to-configuration" boot
    fi
    as_root rm -f "$STATE_FILE"
}

cmd_status() {
    if [ ! -f "$STATE_FILE" ]; then
        echo "No active boot-test."
        return 0
    fi
    read_state
    local booted boot_id
    booted=$(readlink -f "$BOOTED_SYSTEM" 2>/dev/null || true)
    boot_id=$(<"$BOOT_ID_FILE")
    if [ "$booted" = "$TEST_SYSTEM" ]; then
        echo "Active: booted into test gen $TEST_GEN (next reboot reverts to gen $OLD_GEN)."
    elif [ "$boot_id" = "$ARMED_BOOT_ID" ]; then
        echo "Pending: gen $TEST_GEN armed for next boot (default remains gen $OLD_GEN)."
    else
        echo "Reverted: gen $TEST_GEN waiting for cleanup (off test build)."
    fi
}

cmd_keep() {
    if [ ! -f "$STATE_FILE" ]; then
        echo "No active boot-test to keep." >&2
        return 1
    fi
    read_state
    clear_efi
    as_root rm -f "$STATE_FILE"
    echo "Kept gen $TEST_GEN as default."
}

cmd_cancel() {
    if [ ! -f "$STATE_FILE" ]; then
        echo "No pending boot-test to cancel." >&2
        return 1
    fi
    read_state
    local booted
    booted=$(readlink -f "$BOOTED_SYSTEM" 2>/dev/null || true)
    if [ "$booted" = "$TEST_SYSTEM" ]; then
        echo "Currently booted into test gen $TEST_GEN; reboot to revert or run 'boot-test keep'." >&2
        return 1
    fi
    revert_test
    echo "Cancelled boot-test gen $TEST_GEN; restored gen $OLD_GEN."
}

cmd_cleanup() {
    if [ ! -f "$STATE_FILE" ]; then
        return 0
    fi
    read_state
    local booted boot_id
    boot_id=$(<"$BOOT_ID_FILE")
    if [ "$boot_id" = "$ARMED_BOOT_ID" ]; then
        return 0
    fi
    booted=$(readlink -f "$BOOTED_SYSTEM" 2>/dev/null || true)
    if [ "$booted" = "$TEST_SYSTEM" ]; then
        echo "Booted into ephemeral test gen $TEST_GEN; next reboot reverts to gen $OLD_GEN unless kept."
        return 0
    fi
    revert_test
    echo "Cleaned up ephemeral boot-test gen $TEST_GEN; restored gen $OLD_GEN."
}

cmd_on_activate() {
    if [ "${NIXOS_ACTION:-}" != "switch" ] || [ ! -f "$STATE_FILE" ]; then
        return 0
    fi
    clear_efi
    rm -f "$STATE_FILE"
}

cmd_arm() {
    if [ -f "$STATE_FILE" ]; then
        read_state
        local booted
        booted=$(readlink -f "$BOOTED_SYSTEM" 2>/dev/null || true)
        if [ "$booted" = "$TEST_SYSTEM" ]; then
            echo "Currently booted into test gen $TEST_GEN; run 'boot-test keep' or reboot to revert." >&2
        else
            echo "Pending boot-test gen $TEST_GEN; run 'boot-test cancel' first." >&2
        fi
        return 1
    fi

    OLD_GEN=$(profile_gen)
    OLD_SYSTEM=$(readlink -f "$SYSTEM_PROFILE")
    OLD_ENTRY=$(entry_id_for_gen "$OLD_GEN")

    if [ "$#" -eq 0 ] && [ -f ./flake.nix ]; then
        nh os boot .
    else
        nh os boot "$@"
    fi

    TEST_GEN=$(profile_gen)
    TEST_SYSTEM=$(readlink -f "$SYSTEM_PROFILE")
    if [ "$TEST_GEN" = "$OLD_GEN" ]; then
        echo "No new generation created (still gen $OLD_GEN); nothing to test."
        return 0
    fi

    TEST_ENTRY=$(entry_id_for_gen "$TEST_GEN")
    ARMED_BOOT_ID=$(<"$BOOT_ID_FILE")

    write_state
    if ! as_root bootctl set-default "$OLD_ENTRY" || ! as_root bootctl set-oneshot "$TEST_ENTRY"; then
        as_root rm -f "$STATE_FILE"
        return 1
    fi

    echo "Armed ephemeral boot test: gen $TEST_GEN (reverts to gen $OLD_GEN after one reboot)"
    echo "Reboot to test; run 'boot-test keep' to promote or 'boot-test cancel' to abort."
}

case "${1:-}" in
    -h | --help | help) usage ;;
    status) cmd_status ;;
    keep) cmd_keep ;;
    cancel) cmd_cancel ;;
    cleanup) cmd_cleanup ;;
    on-activate) cmd_on_activate ;;
    *) cmd_arm "$@" ;;
esac
