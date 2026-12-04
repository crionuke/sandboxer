#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: WORKSPACE_DIR=<project folder> $(basename "$0") <template> <~/.claude.json>" >&2
    exit 2
fi

jq --arg ws "${WORKSPACE_DIR:-/}" '.projects[$ws].hasTrustDialogAccepted = true' "$1" >"$2.tmp"
mv "$2.tmp" "$2"
