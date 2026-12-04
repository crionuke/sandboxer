#!/usr/bin/env bash

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_DIR}"

FAILED_STEPS=()

run_step() {
    local NAME="$1"
    shift
    echo "== ${NAME}"
    if ! "$@"; then
        FAILED_STEPS+=("${NAME}")
    fi
}

python_tests() {
    local OUTPUT STATUS=0
    OUTPUT="$(PYTHONWARNINGS=error::ResourceWarning python3 -m unittest discover -s tests -p '*_test.py' 2>&1)" ||
        STATUS=$?
    echo "${OUTPUT}"
    if grep -q ResourceWarning <<<"${OUTPUT}"; then
        echo "The output of the Python tests contains a ResourceWarning." >&2
        STATUS=1
    fi
    return "${STATUS}"
}

for TEST in tests/*_test.sh; do
    run_step "${TEST}" bash "${TEST}"
done
run_step "python unittest" python_tests
if command -v shellcheck >/dev/null 2>&1; then
    SHELL_FILES=()
    while IFS= read -r FILE; do
        SHELL_FILES+=("${FILE}")
    done < <(git ls-files -z -- ':!*.md' | xargs -0 grep -lE '^(#!.*\b(ba)?sh\b|# shellcheck shell=)')
    run_step "shellcheck" shellcheck -x "${SHELL_FILES[@]}"
else
    echo "== shellcheck: SKIPPED, shellcheck is not installed"
fi

if [[ "${#FAILED_STEPS[@]}" -gt 0 ]]; then
    echo "Failed steps:" >&2
    printf '  %s\n' "${FAILED_STEPS[@]}" >&2
    exit 1
fi
echo "All checks passed."
