#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

CONFIG_DIR=/etc/claude-code/sandboxer
DOCS_SOURCE_DIR="${MANAGED_SOURCE_DIR}/sandboxer/docs"
SOURCES=("${MANAGED_SOURCE_DIR}/CLAUDE.md" "${DOCS_SOURCE_DIR}" "${RULES_SOURCE_DIR}"
  "${SKILLS_SOURCE_DIR}")
LINKS="$(grep -rhoE "${CONFIG_DIR}/docs/[A-Za-z0-9._-]+\.md" "${SOURCES[@]}" | sort -u)"
[[ -n "${LINKS}" ]] || fail "no links to ${CONFIG_DIR}/docs"

while read -r LINK; do
  [[ -f "${DOCS_SOURCE_DIR}/${LINK##*/}" ]] || fail "${LINK}: the repo has no docs/${LINK##*/}"
done <<<"${LINKS}"

PLUGIN_SKILLS=" domain-modeling grill-with-docs wayfinder "
# shellcheck disable=SC2016
SKILLS="$(grep -rhoE '`/[a-z0-9-]+`' "${SOURCES[@]}" | tr -d '`/' | sort -u)"
while read -r SKILL; do
  [[ -z "${SKILL}" || "${PLUGIN_SKILLS}" == *" ${SKILL} "* || -f "${SKILLS_SOURCE_DIR}/${SKILL}/SKILL.md" ]] ||
    fail "/${SKILL}: the repo has no skill ${SKILL} and PLUGIN_SKILLS does not name it"
done <<<"${SKILLS}"

for DOC in "${DOCS_SOURCE_DIR}"/*.md; do
  grep -qF "| \`${CONFIG_DIR}/docs/${DOC##*/}\` |" "${MANAGED_SOURCE_DIR}/CLAUDE.md" ||
    fail "docs/${DOC##*/}: no row in the Docs table of the managed CLAUDE.md"
done

report
