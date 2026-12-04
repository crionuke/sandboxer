#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

SCRIPTS="$(git -C "${REPO_DIR}" ls-files --cached --others --exclude-standard '*.sh' '*.bash')"
[[ -n "${SCRIPTS}" ]] || fail "git ls-files finds no Bash scripts"
expect_equals "" "$(grep -E -- '-[^/]*$' <<<"${SCRIPTS}" || true)" "the names of the Bash scripts use _, not -"

report
