#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

expect_contains "$(cat "${MANAGED_SOURCE_DIR}/CLAUDE.md")" \
  "Claude Code loads the rules of \`/etc/claude-code/.claude/rules/\`" \
  "the managed CLAUDE.md tells that Claude Code loads the managed rules"
for RULE in "${RULES_SOURCE_DIR}"/*.md; do
  [[ "$(head -2 "${RULE}")" == $'---\npaths:' ]] || fail "rules/${RULE##*/} has no paths, so Claude Code loads it for no file"
done

report
