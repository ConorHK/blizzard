#!/usr/bin/env bash

# Tests boot-test arming, status, cancel, keep, cleanup on revert, and switch clearing.
# Usage: boot-test-tests <boot-test>

set -euo pipefail

boot_test=$1
dir=$(mktemp -d)
export PATH=$dir/bin:$PATH
export BOOT_TEST_NO_SUDO=1
export BOOT_TEST_STATE_FILE=$dir/state/state
export BOOT_TEST_PROFILE=$dir/profiles/system
export BOOT_TEST_BOOTED_SYSTEM=$dir/run/booted-system
export BOOT_TEST_CURRENT_SYSTEM=$dir/run/current-system
export BOOT_TEST_BOOT_ID_FILE=$dir/boot_id

mkdir -p "$dir/bin" "$dir/profiles" "$dir/run" "$dir/sys/10/bin" "$dir/sys/11/bin" "$dir/sys/12/bin" "$dir/efi"

cat >"$dir/sys/10/bin/switch-to-configuration" <<EOF
#!/bin/sh
echo "switch-to-configuration 10 \$*" >>"$dir/log"
EOF
cat >"$dir/sys/11/bin/switch-to-configuration" <<EOF
#!/bin/sh
echo "switch-to-configuration 11 \$*" >>"$dir/log"
EOF
cat >"$dir/sys/12/bin/switch-to-configuration" <<EOF
#!/bin/sh
echo "switch-to-configuration 12 \$*" >>"$dir/log"
EOF
chmod +x "$dir/sys/10/bin/switch-to-configuration" "$dir/sys/11/bin/switch-to-configuration" "$dir/sys/12/bin/switch-to-configuration"

ln -s "$dir/sys/10" "$dir/profiles/system-10-link"
ln -s system-10-link "$dir/profiles/system"
ln -s "$dir/sys/10" "$dir/run/booted-system"
ln -s "$dir/sys/10" "$dir/run/current-system"
echo "boot-1" >"$dir/boot_id"
echo "10" >"$dir/next_gen"

cat >"$dir/bin/nh" <<EOF
#!/bin/sh
set -eu
echo "nh \$*" >>"$dir/log"
next=\$(cat "$dir/next_gen")
ln -sfn "$dir/sys/\$next" "$dir/profiles/system-\${next}-link"
ln -sfn "system-\${next}-link" "$dir/profiles/system"
EOF

cat >"$dir/bin/bootctl" <<EOF
#!/bin/sh
set -eu
case "\$1" in
    list)
        first=1
        printf '['
        for link in "$dir/profiles"/system-*-link; do
            [ -L "\$link" ] || continue
            name=\${link##*/}
            gen=\${name#system-}
            gen=\${gen%-link}
            [ "\$first" -eq 1 ] || printf ','
            first=0
            if [ "\$gen" = "10" ]; then
                printf '{"id":"nixos-generation-10-abc123.efi"},{"id":"nixos-generation-10-specialisation-alt-abc123.efi"}'
            elif [ "\$gen" = "11" ]; then
                printf '{"id":"nixos-generation-11-def456+2.efi"}'
            else
                printf '{"id":"nixos-generation-%s.conf"}' "\$gen"
            fi
        done
        printf ']\n'
        ;;
    set-default)
        printf '%s' "\${2:-}" >"$dir/efi/default"
        ;;
    set-oneshot)
        printf '%s' "\${2:-}" >"$dir/efi/oneshot"
        ;;
esac
EOF

cat >"$dir/bin/nix-env" <<EOF
#!/bin/sh
set -eu
shift 2
case "\$1" in
    --switch-generation)
        ln -sfn "system-\${2}-link" "$dir/profiles/system"
        ;;
    --delete-generations)
        rm -f "$dir/profiles/system-\${2}-link"
        ;;
esac
EOF

chmod +x "$dir/bin/nh" "$dir/bin/bootctl" "$dir/bin/nix-env"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

assert_eq() {
    if [ "$1" != "$2" ]; then
        fail "$3: want '$2', got '$1'"
    fi
}

assert_contains() {
    if ! grep -qF -- "$2" <<<"$1"; then
        fail "$3: missing '$2' in '$1'"
    fi
}

# 1. No-op when nh os boot does not create a new generation.
out=$("$boot_test")
assert_contains "$out" "No new generation created" "no-op build"
[ ! -f "$BOOT_TEST_STATE_FILE" ] || fail "no-op created state file"

# 2. Arm a lanzaboote boot-counted generation (11) while keeping gen 10 default.
echo "11" >"$dir/next_gen"
out=$("$boot_test")
assert_contains "$out" "Armed ephemeral boot test: gen 11" "arm output"
assert_eq "$(<"$dir/efi/default")" "nixos-generation-10-abc123.efi" "default pinned to gen 10"
assert_eq "$(<"$dir/efi/oneshot")" "nixos-generation-11-def456+2.efi" "oneshot set to gen 11"
assert_contains "$("$boot_test" status)" "Pending: gen 11" "pending status"

# Refuses double arm while pending.
if "$boot_test" 2>/dev/null; then
    fail "expected second boot-test to fail while pending"
fi

# Cleanup in the same boot (before reboot) is a no-op.
"$boot_test" cleanup
[ -f "$BOOT_TEST_STATE_FILE" ] || fail "cleanup should not fire before reboot"

# 3. Simulate reboot INTO test gen 11: cleanup keeps state, status is Active, cancel refuses.
echo "boot-2" >"$dir/boot_id"
ln -sfn "$dir/sys/11" "$dir/run/booted-system"
ln -sfn "$dir/sys/11" "$dir/run/current-system"
assert_contains "$("$boot_test" status)" "Active: booted into test gen 11" "active status"
"$boot_test" cleanup >/dev/null
[ -f "$BOOT_TEST_STATE_FILE" ] || fail "cleanup must not revert while booted into test gen"
if "$boot_test" cancel 2>/dev/null; then
    fail "cancel must fail while booted into test gen"
fi

# 4. Simulate second reboot BACK into gen 10: cleanup clears EFI vars, deletes gen 11, refreshes bootloader.
echo "boot-3" >"$dir/boot_id"
ln -sfn "$dir/sys/10" "$dir/run/booted-system"
ln -sfn "$dir/sys/10" "$dir/run/current-system"
out=$("$boot_test" cleanup)
assert_contains "$out" "Cleaned up ephemeral boot-test gen 11" "cleanup output"
assert_eq "$(<"$dir/efi/default")" "" "default EFI var cleared"
assert_eq "$(<"$dir/efi/oneshot")" "" "oneshot EFI var cleared"
assert_eq "$(readlink "$dir/profiles/system")" "system-10-link" "profile reverted to gen 10"
[ ! -L "$dir/profiles/system-11-link" ] || fail "ephemeral gen 11 link should be deleted"
[ ! -f "$BOOT_TEST_STATE_FILE" ] || fail "state file should be removed"
grep -qF "switch-to-configuration 10 boot" "$dir/log" || fail "bootloader refresh not called"

# 5. Arm systemd-boot (.conf) gen 12, then cancel before rebooting.
echo "12" >"$dir/next_gen"
"$boot_test" >/dev/null
assert_eq "$(<"$dir/efi/oneshot")" "nixos-generation-12.conf" "systemd-boot .conf oneshot"
out=$("$boot_test" cancel)
assert_contains "$out" "Cancelled boot-test gen 12" "cancel output"
assert_eq "$(readlink "$dir/profiles/system")" "system-10-link" "cancel restored gen 10"
[ ! -L "$dir/profiles/system-12-link" ] || fail "cancel should delete gen 12"
[ ! -f "$BOOT_TEST_STATE_FILE" ] || fail "cancel should remove state"

# 6. Arm gen 12, boot into it, and keep it.
"$boot_test" >/dev/null
echo "boot-4" >"$dir/boot_id"
ln -sfn "$dir/sys/12" "$dir/run/booted-system"
ln -sfn "$dir/sys/12" "$dir/run/current-system"
out=$("$boot_test" keep)
assert_contains "$out" "Kept gen 12 as default" "keep output"
assert_eq "$(<"$dir/efi/default")" "" "keep cleared default EFI var"
[ ! -f "$BOOT_TEST_STATE_FILE" ] || fail "keep should remove state"
assert_eq "$(readlink "$dir/profiles/system")" "system-12-link" "keep preserved gen 12"

# 7. on-activate clears state on NIXOS_ACTION=switch, ignores other actions.
echo "11" >"$dir/next_gen"
"$boot_test" >/dev/null
NIXOS_ACTION=boot "$boot_test" on-activate
[ -f "$BOOT_TEST_STATE_FILE" ] || fail "on-activate must ignore boot action"
NIXOS_ACTION=switch "$boot_test" on-activate
[ ! -f "$BOOT_TEST_STATE_FILE" ] || fail "on-activate must clear state on switch"
assert_eq "$(<"$dir/efi/default")" "" "on-activate cleared default EFI var"
