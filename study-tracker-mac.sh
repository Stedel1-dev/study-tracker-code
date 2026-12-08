#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
    echo "Warning: This script is intended for macOS (Darwin); current OS is $(uname -s)." >&2
fi

# Resolve the directory containing this script even when invoked via symlink or relative path on macOS
resolve_script_dir() {
    local source="${BASH_SOURCE[0]}"
    local dir
    while [ -L "$source" ]; do
        dir="$(cd -P "$(dirname -- "$source")" && pwd)"
        source="$(readlink "$source")"
        [[ "$source" != /* ]] && source="$dir/$source"
    done
    cd -P "$(dirname -- "$source")" && pwd
}

find_python3() {
    if command -v python3 >/dev/null 2>&1; then
        command -v python3
        return 0
    fi
    for candidate in /opt/homebrew/bin/python3 /usr/local/bin/python3 /Library/Frameworks/Python.framework/Versions/Current/bin/python3 /usr/bin/python3; do
        if [ -x "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

SCRIPT_DIR="$(resolve_script_dir)"
DATA_REPO="${DATA_REPO:-$(cd -P -- "$SCRIPT_DIR/.." && pwd)/study-tracker-data}"
REMOTE_NAME="${REMOTE_NAME:-origin}"
BRANCH_NAME="${BRANCH_NAME:-main}"

if [ ! -d "$DATA_REPO" ]; then
    echo "Error: data folder not found: $DATA_REPO" >&2
    echo "Clone study-tracker-data next to this folder, or set DATA_REPO." >&2
    exit 1
fi

appPid=""
syncedOnExit=0

pullData() {
    if [ ! -d "$DATA_REPO/.git" ]; then
        echo "Note: $DATA_REPO is not a git repository; skipping GitHub pull."
        return 0
    fi

    echo "Pulling latest data from GitHub ($REMOTE_NAME/$BRANCH_NAME)..."
    if ! git -C "$DATA_REPO" pull --rebase --autostash "$REMOTE_NAME" "$BRANCH_NAME"; then
        echo "Warning: git pull failed; continuing with local data." >&2
    fi
}

pushData() {
    if [ "$syncedOnExit" -eq 1 ]; then
        return 0
    fi
    syncedOnExit=1

    if [ ! -d "$DATA_REPO/.git" ]; then
        echo "Note: $DATA_REPO is not a git repository; skipping GitHub push."
        return 0
    fi

    echo "Syncing data to GitHub ($REMOTE_NAME/$BRANCH_NAME)..."
    git -C "$DATA_REPO" add -A -- data/data.json

    if git -C "$DATA_REPO" diff --cached --quiet; then
        echo "No changes to data/data.json to push."
        return 0
    fi

    git -C "$DATA_REPO" commit -m "Sync study data ($(date '+%Y-%m-%d %H:%M:%S'))"

    if ! git -C "$DATA_REPO" push "$REMOTE_NAME" "$BRANCH_NAME"; then
        echo "Push rejected or failed; rebasing onto $REMOTE_NAME/$BRANCH_NAME and retrying..."
        git -C "$DATA_REPO" pull --rebase --autostash "$REMOTE_NAME" "$BRANCH_NAME"
        git -C "$DATA_REPO" push "$REMOTE_NAME" "$BRANCH_NAME"
    fi

    echo "GitHub sync complete."
}

cleanupAndExit() {
    local exitCode="$1"

    trap - TERM INT HUP EXIT

    if [ -n "$appPid" ] && kill -0 "$appPid" 2>/dev/null; then
        kill -TERM "$appPid" 2>/dev/null || true
        wait "$appPid" 2>/dev/null || true
    fi
    appPid=""

    pushData
    exit "$exitCode"
}

trap 'pushData' EXIT
trap 'cleanupAndExit 143' TERM
trap 'cleanupAndExit 130' INT
trap 'cleanupAndExit 129' HUP

pullData

PYTHON_BIN="$(find_python3 || true)"
if [ -z "$PYTHON_BIN" ]; then
    echo "Error: python3 was not found on macOS." >&2
    exit 1
fi

"$PYTHON_BIN" "$SCRIPT_DIR/app.py" --data-dir "$DATA_REPO" &
appPid=$!

appStatus=0
wait "$appPid" || appStatus=$?
appPid=""

pushData
exit "$appStatus"