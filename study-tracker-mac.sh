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

# Auto-update: set to true (or export AUTO_UPDATE=true) to pull the latest code at startup.
# Order: environment variable, then <data folder>/auto-update.txt (contains true or false), then false.
AUTO_UPDATE="${AUTO_UPDATE:-}"
if [ -z "$AUTO_UPDATE" ] && [ -f "$DATA_REPO/auto-update.txt" ]; then
    AUTO_UPDATE="$(tr -d '[:space:]' < "$DATA_REPO/auto-update.txt" | tr '[:upper:]' '[:lower:]')"
fi
AUTO_UPDATE="${AUTO_UPDATE:-false}"
CODE_REPO_URL="${CODE_REPO_URL:-https://github.com/Stedel1-dev/study-tracker-code}"
CODE_BRANCH="${CODE_BRANCH:-main}"

if [ "$AUTO_UPDATE" = "true" ]; then
    if ! command -v git >/dev/null 2>&1; then
        echo "Auto-update: git is not installed; skipping update." >&2
    elif [ ! -d "$SCRIPT_DIR/.git" ]; then
        echo "Auto-update: $SCRIPT_DIR is not a git clone; skipping update." >&2
    else
        echo "Checking for updates ($CODE_BRANCH)..."
        oldHead="$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || true)"
        if git -C "$SCRIPT_DIR" pull --ff-only "$CODE_REPO_URL" "$CODE_BRANCH"; then
            newHead="$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || true)"
            if [ -n "$oldHead" ] && [ "$oldHead" != "$newHead" ]; then
                # This launcher may itself have just changed, so start the new copy.
                echo "Updated; restarting launcher..."
                AUTO_UPDATE=false exec bash "$0" "$@"
            fi
        else
            echo "Warning: update failed; continuing with the current version." >&2
        fi
    fi
fi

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