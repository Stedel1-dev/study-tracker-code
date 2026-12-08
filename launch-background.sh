#!/usr/bin/env bash

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

cd "$SCRIPT_DIR"

nohup "$SCRIPT_DIR/study-tracker.sh" \
    >> "$HOME/.study-tracker.log" 2>&1 < /dev/null &
