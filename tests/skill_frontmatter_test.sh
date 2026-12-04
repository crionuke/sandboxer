#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

for SKILL in "${SKILLS_SOURCE_DIR}"/*/SKILL.md; do
  DIR="$(basename "$(dirname "${SKILL}")")"
  expect_equals "---" "$(head -1 "${SKILL}")" "${DIR}: the first line"
  FRONTMATTER="$(awk 'NR == 1 { next } /^---/ { exit } { print }' "${SKILL}")"
  expect_equals "name: ${DIR}" "$(grep '^name:' <<<"${FRONTMATTER}")" "${DIR}: the name"
  grep -q '^description: "' <<<"${FRONTMATTER}" || fail "${DIR}: the description is not a quoted string"
  if grep -vE '^(name|description|disable-model-invocation):' <<<"${FRONTMATTER}" | grep -qvE '^  [^ ]'; then
    fail "${DIR}: a continuation line of the frontmatter is not indented by two spaces"
  fi
done

report
