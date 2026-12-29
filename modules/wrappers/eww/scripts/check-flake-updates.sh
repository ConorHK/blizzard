#!/usr/bin/env bash

# Compares the running NixOS system revision against a remote branch.
# Usage: check-flake-updates [--detail] [FLAKE_DIR] [REMOTE] [BRANCH]
# Default mode prints eww JSON and exits 0 so errors still reach the sidebar.

MODE="json"
if [ "${1:-}" = "--detail" ]; then
    MODE="detail"
    shift
fi

FLAKE_DIR="${1:-.}"
REMOTE="${2:-origin}"
BRANCH="${3:-main}"
ICON_UP_TO_DATE="FLKOK"
ICON_OUTDATED="FKUPD"
ICON_ERROR="FKERR"
FETCH_TIMEOUT="${FETCH_TIMEOUT:-15}"
SYSTEM_PROFILE="${SYSTEM_PROFILE:-/nix/var/nix/profiles/system}"
CURRENT_SYSTEM="${CURRENT_SYSTEM:-/run/current-system}"
LOG_LIMIT=20

if [ -t 1 ]; then
    C_DIM=$'\033[2m'
    C_GREEN=$'\033[1;32m'
    C_YELLOW=$'\033[1;33m'
    C_RED=$'\033[1;31m'
    C_BLUE=$'\033[1;34m'
    C_RESET=$'\033[0m'
    JJ_COLOR="always"
else
    C_DIM="" C_GREEN="" C_YELLOW="" C_RED="" C_BLUE="" C_RESET=""
    JJ_COLOR="never"
fi

emit() {
    jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" '{$text, $tooltip, $class}'
    exit 0
}

# Skip the snapshot so a poll never rewrites the working-copy commit under the user.
j() {
    jj --ignore-working-copy --no-pager --color never "$@"
}

count() {
    j log --no-graph -r "$1" -T 'commit_id ++ "\n"' 2>/dev/null | wc -l | tr -d ' '
}

day() {
    j log --no-graph -r "$1" -T 'committer.timestamp().format("%Y-%m-%d")' 2>/dev/null
}

short_id() {
    j log --no-graph -r "$1" -T 'commit_id.short(8)' 2>/dev/null
}

commit_line() {
    j log --no-graph -r "$1" \
        -T 'commit_id.short(8) ++ "  " ++ committer.timestamp().format("%Y-%m-%d %H:%M") ++ "  " ++ if(description, description.first_line(), "(no description)")' \
        2>/dev/null
}

# Unwrap linear empty jj commits so an empty working-copy parent shows the built commit.
effective_rev() {
    local rev=$1 is_empty head
    is_empty=$(j log --no-graph -r "$rev" -T 'if(empty, "1", "0")' 2>/dev/null)
    if [ "$is_empty" = "1" ] && [ "$(count "heads(::$rev ~ empty())")" -eq 1 ]; then
        head=$(j log --no-graph -r "heads(::$rev ~ empty())" -T 'commit_id' 2>/dev/null)
        if [ -n "$head" ]; then
            echo "$head"
            return
        fi
    fi
    echo "$rev"
}

plural() {
    local n=$1 word=$2
    if [ "$n" -eq 1 ]; then
        echo "$n $word"
    else
        echo "$n ${word}s"
    fi
}

system_meta() {
    local parts=() link mtime switched nixos_ver out="" part
    if [ -L "$SYSTEM_PROFILE" ]; then
        link=$(readlink "$SYSTEM_PROFILE" 2>/dev/null || true)
        link=${link##*/}
        if [[ "$link" =~ ^system-([0-9]+)-link$ ]]; then
            parts+=("gen ${BASH_REMATCH[1]}")
        fi
    fi
    if [ -e "$CURRENT_SYSTEM" ]; then
        mtime=$(stat -c '%Y' "$CURRENT_SYSTEM" 2>/dev/null || true)
        if [ -n "$mtime" ]; then
            switched=$(date -d "@$mtime" '+%Y-%m-%d %H:%M' 2>/dev/null || true)
            [ -n "$switched" ] && parts+=("switched $switched")
        fi
    fi
    nixos_ver=$(nixos-version 2>/dev/null || true)
    if [ -n "$nixos_ver" ]; then
        parts+=("NixOS ${nixos_ver%% *}")
    fi
    if [ "$DIRTY" -eq 1 ]; then
        parts+=("dirty")
    fi
    for part in "${parts[@]}"; do
        out="${out:+$out, }$part"
    done
    echo "$out"
}

print_header() {
    local color=$1 status_text=$2 sys_line=$3 latest_line=$4 meta
    meta=$(system_meta)
    printf 'Status:  %s%s%s\n' "$color" "$status_text" "$C_RESET"
    printf 'System:  %s\n' "$sys_line"
    if [ -n "$meta" ]; then
        printf '         %s%s%s\n' "$C_DIM" "$meta" "$C_RESET"
    fi
    printf 'Latest:  %s\n' "$latest_line"
    printf '         %s%s@%s%s\n' "$C_DIM" "$BRANCH" "$REMOTE" "$C_RESET"
}

print_log_section() {
    local title=$1 revset=$2 total=$3
    printf '\n%s%s (%s):%s\n' "$C_BLUE" "$title" "$total" "$C_RESET"
    jj --ignore-working-copy --no-pager --color "$JJ_COLOR" log --limit "$LOG_LIMIT" -r "$revset"
    if [ "$total" -gt "$LOG_LIMIT" ]; then
        printf '%s... and %d more%s\n' "$C_DIM" "$((total - LOG_LIMIT))" "$C_RESET"
    fi
}

RAW_REV=$(nixos-version --configuration-revision 2>/dev/null || true)
DIRTY=0
SYSTEM_REV=""
if [ -n "$RAW_REV" ]; then
    if [[ "$RAW_REV" == *-dirty ]]; then
        DIRTY=1
        SYSTEM_REV="${RAW_REV%-dirty}"
    else
        SYSTEM_REV="$RAW_REV"
    fi
fi

if ! cd "$FLAKE_DIR" 2>/dev/null; then
    if [ "$MODE" = "json" ]; then
        emit "$ICON_ERROR" "No such directory: $FLAKE_DIR" "error"
    fi
    printf '%sError:%s No such directory: %s\n' "$C_RED" "$C_RESET" "$FLAKE_DIR"
    exit 1
fi

if ! j root > /dev/null 2>&1; then
    if [ "$MODE" = "json" ]; then
        emit "$ICON_ERROR" "Not a jj repository" "error"
    fi
    printf '%sError:%s Not a jj repository: %s\n' "$C_RED" "$C_RESET" "$FLAKE_DIR"
    exit 1
fi

# Never block on a dead network or an interactive credential prompt.
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o ConnectTimeout=5 -o BatchMode=yes}"
export GIT_TERMINAL_PROMPT=0

STALE=""
if ! timeout -k 5 "$FETCH_TIMEOUT" jj --ignore-working-copy git fetch --quiet --remote "exact:$REMOTE" --branch "exact:$BRANCH" 2>/dev/null; then
    STALE=", offline, last known"
fi

UPSTREAM="remote_bookmarks(exact:\"$BRANCH\", exact:\"$REMOTE\")"
if [ "$(count "$UPSTREAM")" -ne 1 ]; then
    if [ "$MODE" = "json" ]; then
        emit "$ICON_ERROR" "No commit for $BRANCH@$REMOTE" "error"
    fi
    printf '%sError:%s No commit for %s@%s\n' "$C_RED" "$C_RESET" "$BRANCH" "$REMOTE"
    exit 1
fi

UPSTREAM_SHORT=$(short_id "$UPSTREAM")
UPSTREAM_DAY=$(day "$UPSTREAM")
LATEST_LINE=$(commit_line "$UPSTREAM")

if [ -z "$SYSTEM_REV" ]; then
    if [ "$MODE" = "json" ]; then
        emit "$ICON_ERROR" "System revision unknown" "error"
    fi
    print_header "$C_RED" "System revision unknown (rebuild to record)$STALE" "unknown" "$LATEST_LINE"
    exit 0
fi

if [ "$(count "($SYSTEM_REV) ~ root()")" -ne 1 ]; then
    if [ "$MODE" = "json" ]; then
        emit "$ICON_ERROR" "System commit ${SYSTEM_REV:0:8} not in repo$STALE" "error"
    fi
    print_header "$C_RED" "System commit ${SYSTEM_REV:0:8} not in repo$STALE" "${SYSTEM_REV:0:8}" "$LATEST_LINE"
    exit 0
fi

BUILT_REV=$(effective_rev "$SYSTEM_REV")
BUILT_SHORT=$(short_id "$BUILT_REV")
SYSTEM_LINE=$(commit_line "$BUILT_REV")

BEHIND="::$UPSTREAM ~ ::$SYSTEM_REV"
AHEAD="(::$SYSTEM_REV ~ ::$UPSTREAM) ~ empty()"
COMMITS_BEHIND=$(count "$BEHIND")
COMMITS_AHEAD=$(count "$AHEAD")
LOCK_UPDATES=$(count "($BEHIND) & files(root:\"flake.lock\")")

DIRTY_NOTE=""
[ "$DIRTY" -eq 1 ] && DIRTY_NOTE=", dirty"

if [ "$MODE" = "json" ]; then
    if [ "$COMMITS_BEHIND" -eq 0 ] && [ "$COMMITS_AHEAD" -eq 0 ]; then
        if [ "$DIRTY" -eq 1 ]; then
            emit "$ICON_UP_TO_DATE" "Up to date, dirty build ($BUILT_SHORT)$STALE" "sync-issue"
        fi
        emit "$ICON_UP_TO_DATE" "Up to date ($BUILT_SHORT, $UPSTREAM_DAY)$STALE" "up-to-date"
    elif [ "$LOCK_UPDATES" -gt 0 ]; then
        if [ "$COMMITS_AHEAD" -gt 0 ]; then
            emit "$ICON_OUTDATED" "Updates available ($COMMITS_BEHIND behind, $COMMITS_AHEAD ahead, $BUILT_SHORT -> $UPSTREAM_SHORT)$DIRTY_NOTE$STALE" "needs-update"
        fi
        emit "$ICON_OUTDATED" "Updates available ($COMMITS_BEHIND behind, $UPSTREAM_DAY)$DIRTY_NOTE$STALE" "needs-update"
    elif [ "$COMMITS_BEHIND" -gt 0 ]; then
        if [ "$COMMITS_AHEAD" -gt 0 ]; then
            emit "$ICON_OUTDATED" "$COMMITS_BEHIND behind, $COMMITS_AHEAD ahead ($BUILT_SHORT -> $UPSTREAM_SHORT)$DIRTY_NOTE$STALE" "sync-issue"
        fi
        emit "$ICON_OUTDATED" "$(plural "$COMMITS_BEHIND" commit) behind $BRANCH ($BUILT_SHORT -> $UPSTREAM_SHORT)$DIRTY_NOTE$STALE" "sync-issue"
    else
        emit "$ICON_UP_TO_DATE" "$(plural "$COMMITS_AHEAD" commit) ahead of $BRANCH ($BUILT_SHORT)$DIRTY_NOTE$STALE" "sync-issue"
    fi
fi

if [ "$COMMITS_BEHIND" -eq 0 ] && [ "$COMMITS_AHEAD" -eq 0 ]; then
    if [ "$DIRTY" -eq 1 ]; then
        STATUS_COLOR="$C_YELLOW"
        STATUS_TEXT="Up to date with $BRANCH@$REMOTE (dirty build)$STALE"
    else
        STATUS_COLOR="$C_GREEN"
        STATUS_TEXT="Up to date with $BRANCH@$REMOTE$STALE"
    fi
elif [ "$COMMITS_BEHIND" -gt 0 ]; then
    STATUS_COLOR="$C_YELLOW"
    if [ "$COMMITS_AHEAD" -gt 0 ]; then
        STATUS_TEXT="System is $(plural "$COMMITS_BEHIND" commit) behind, $(plural "$COMMITS_AHEAD" commit) ahead of $BRANCH@$REMOTE"
    else
        STATUS_TEXT="System is $(plural "$COMMITS_BEHIND" commit) behind $BRANCH@$REMOTE"
    fi
    [ "$LOCK_UPDATES" -gt 0 ] && STATUS_TEXT="$STATUS_TEXT (flake.lock updated)"
    [ "$DIRTY" -eq 1 ] && STATUS_TEXT="$STATUS_TEXT (dirty build)"
    STATUS_TEXT="$STATUS_TEXT$STALE"
else
    STATUS_COLOR="$C_YELLOW"
    STATUS_TEXT="System is $(plural "$COMMITS_AHEAD" commit) ahead of $BRANCH@$REMOTE"
    [ "$DIRTY" -eq 1 ] && STATUS_TEXT="$STATUS_TEXT (dirty build)"
    STATUS_TEXT="$STATUS_TEXT$STALE"
fi

print_header "$STATUS_COLOR" "$STATUS_TEXT" "$SYSTEM_LINE" "$LATEST_LINE"

if [ "$COMMITS_BEHIND" -gt 0 ]; then
    print_log_section "Missing from system" "$BEHIND" "$COMMITS_BEHIND"
fi

if [ "$COMMITS_AHEAD" -gt 0 ]; then
    print_log_section "Built ahead of $BRANCH@$REMOTE" "$AHEAD" "$COMMITS_AHEAD"
fi
