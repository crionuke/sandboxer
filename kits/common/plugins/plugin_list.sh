#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $(basename "$0") <managed settings file>" >&2
    exit 2
fi

jq -r '.extraKnownMarketplaces as $markets | .enabledPlugins | to_entries[]
    | select(.value == true) | .key | select(endswith("@builtin") | not)
    | "\($markets[split("@")[1]].source.repo) \(.)"' "$1"
