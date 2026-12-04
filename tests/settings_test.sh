#!/usr/bin/env bash
# shellcheck disable=SC2016

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

cd "${REPO_DIR}"
SETTINGS="${SETTINGS_SOURCE}"
RUN_SH="run.sh"
README="README.md"
DENY_RULES=("Read(**/.env)" "Read(**/.env.*)" "Edit(**/.claude/settings*.json)" "Edit(**/.git/hooks/**)"
    "Edit(**/.git/config)" "Bash(git push -f*)" "Bash(git push * -f)" "Bash(git push * -f *)"
    "Bash(git push *--force*)" "Bash(git push *--delete*)" "Bash(git push * -d *)" "Bash(git push *--mirror*)"
    "Bash(git push * +*)" "Bash(git push * :**)" "Bash(gh repo delete *)")

expect_equals "$(printf '%s\n' "${DENY_RULES[@]}")" "$(jq -r '.permissions.deny[]' "${SETTINGS}")" \
    "${SETTINGS}: permissions.deny must be exactly the guard list"
expect_equals "false" "$(jq '.permissions | has("ask")' "${SETTINGS}")" \
    "${SETTINGS}: sbx runs Claude with no permission prompts, so the settings have no ask rules"

README_KEYS="$(sed -n '/^## Keys$/,/^## /p' "${README}")"
[[ -n "${README_KEYS}" ]] || fail "${README}: no Keys section"
ADMIN_KEYS="$(sed -n 's/^ADMIN_KEYS=(\(.*\))$/\1/p' "${RUN_SH}" | tr ' ' '\n')"
[[ -n "${ADMIN_KEYS}" ]] || fail "settings_test.sh cannot read ADMIN_KEYS of ${RUN_SH}"
while read -r NAME; do
    expect_contains "${README_KEYS}" "\`${NAME}\`" "${README}: the Keys section names ${NAME}"
done < <(grep -oE '\$\{[A-Za-z0-9_]+' "${CLAUDE_JSON_SOURCE}" | tr -d '${' | sort -u; echo "${ADMIN_KEYS}")


report
