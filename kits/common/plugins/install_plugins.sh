#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $(basename "$0") <file with one '<marketplace repo> <plugin>@<marketplace>' line for each plugin> <scope>" >&2
    exit 2
fi

PLUGINS_FILE="$1"
SCOPE="$2"

while read -r REPO PLUGIN; do
    claude plugin marketplace add "${REPO}" </dev/null
    claude plugin install "${PLUGIN}" --scope "${SCOPE}" -y </dev/null
done <"${PLUGINS_FILE}"
