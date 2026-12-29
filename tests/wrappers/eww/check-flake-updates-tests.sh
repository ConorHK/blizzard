#!/usr/bin/env bash

# Runs check-flake-updates against a local jj repo, bare remote, and mock nixos-version.
# Usage: check-flake-updates-tests <check-flake-updates>

set -euo pipefail

check=$1
dir=$(mktemp -d)
status=0
export HOME=$dir JJ_USER=test JJ_EMAIL=test@example.com
export SYSTEM_PROFILE=$dir/system CURRENT_SYSTEM=$dir/current-system
export PATH=$dir/bin:$PATH

mkdir -p "$dir/bin"
cat >"$dir/bin/nixos-version" <<EOF
#!/bin/sh
if [ "\${1:-}" = "--configuration-revision" ]; then
    if [ -s "$dir/rev" ]; then
        cat "$dir/rev"
        exit 0
    fi
    exit 1
fi
echo "27.05.20261216.test (Axolotl)"
EOF
chmod +x "$dir/bin/nixos-version"
ln -s system-42-link "$dir/system"
touch "$dir/current-system"

set_rev() {
    printf '%s\n' "$1" >"$dir/rev"
}

commit_of() {
    jj -R "$1" --no-pager --color never log --no-graph -r "$2" -T 'commit_id'
}

expect() {
    local want_text=$1 want_tooltip=$2 want_class=${3:-} out
    out=$("$check" "$dir/local" origin main)
    if [ "$(jq -r .text <<<"$out")" != "$want_text" ] \
        || ! jq -r .tooltip <<<"$out" | grep -qF -- "$want_tooltip" \
        || { [ -n "$want_class" ] && [ "$(jq -r .class <<<"$out")" != "$want_class" ]; }; then
        echo "want $want_text ($want_class), '$want_tooltip'; got $out" >&2
        status=1
    fi
}

expect_detail() {
    local out needle
    out=$("$check" --detail "$dir/local" origin main)
    for needle in "$@"; do
        if ! grep -qF -- "$needle" <<<"$out"; then
            echo "detail missing '$needle'; got:" >&2
            echo "$out" >&2
            status=1
        fi
    done
}

upstream() {
    echo "$2" >"$dir/upstream/$1"
    jj -R "$dir/upstream" commit --quiet -m "$1"
    jj -R "$dir/upstream" bookmark set --quiet main -r @-
    jj -R "$dir/upstream" git push --quiet --bookmark main
}

git init --quiet --bare --initial-branch main "$dir/remote.git"
jj git init --quiet --colocate "$dir/upstream"
jj -R "$dir/upstream" git remote add origin "$dir/remote.git"
jj -R "$dir/upstream" bookmark create --quiet main -r @
upstream flake.lock 1

jj git clone --quiet --colocate "$dir/remote.git" "$dir/local"
base_rev=$(commit_of "$dir/upstream" main)
set_rev "$base_rev"
expect FLKOK "Up to date" "up-to-date"
expect_detail "Up to date with main@origin" "gen 42" "flake.lock"

# An empty jj commit directly on top of main has the same built tree as main.
empty_on_main=$(commit_of "$dir/local" @)
set_rev "$empty_on_main"
expect FLKOK "Up to date" "up-to-date"
expect_detail "Up to date with main@origin" "System:  ${base_rev:0:8}"

upstream README 1
expect FKUPD "1 commit behind main" "sync-issue"

upstream flake.lock 2
expect FKUPD "Updates available" "needs-update"
expect_detail "System is 2 commits behind main@origin (flake.lock updated)" "Missing from system (2):" "README" "flake.lock"

# Switching the system to latest main reports FLKOK even if the local working copy @ stays behind.
latest_rev=$(commit_of "$dir/upstream" main)
set_rev "$latest_rev"
expect FLKOK "Up to date" "up-to-date"

# Dirty build on latest main reports FLKOK with sync-issue and dirty details.
set_rev "${latest_rev}-dirty"
expect FLKOK "dirty build" "sync-issue"
expect_detail "Up to date with main@origin (dirty build)" "dirty"

# Local commit ahead of main built into the system.
jj -R "$dir/local" new --quiet main@origin
echo 1 >"$dir/local/notes"
jj -R "$dir/local" commit --quiet -m notes
ahead_rev=$(commit_of "$dir/local" @-)
set_rev "$ahead_rev"
expect FLKOK "1 commit ahead of main" "sync-issue"
expect_detail "System is 1 commit ahead of main@origin" "Built ahead of main@origin (1):" "notes"

# Offline fetch still compares against last known main@origin.
jj -R "$dir/local" git remote set-url origin "$dir/missing.git"
expect FLKOK "offline, last known"

# Unknown system revision reports FKERR and detail still shows latest main.
rm -f "$dir/rev"
expect FKERR "System revision unknown" "error"
expect_detail "System revision unknown" "Latest:  ${latest_rev:0:8}"

# Unknown commit hash not present in the repo reports FKERR.
set_rev "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
expect FKERR "not in repo" "error"

mkdir "$dir/plain"
out=$("$check" "$dir/plain")
if [ "$(jq -r .text <<<"$out")" != FKERR ]; then
    echo "want FKERR outside a repo; got $out" >&2
    status=1
fi

exit "$status"
