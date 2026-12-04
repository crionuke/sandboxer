---
paths:
  - "**/*.md"
  - "**/*.txt"
---

# Docs

Rules for prose documents.

## Formatting

- Hard-wrap prose at 120 characters. Don't reflow code, URLs, tables, or fenced blocks.

## State-describing docs

These directives govern state-describing docs — `GLOSSARY.md`, ADRs, `README`, guides, design docs, docs next to code.
They do not govern inherently historical documents: changelogs, reports, session handoffs.

- **State the target.** Describe what holds, in the present tense. Negatives are fine as direct properties — an
  invariant, a prohibition, a boundary.
- **No history.** No prior versions, past decisions, evolution, or rejected alternatives. Each revised fragment reads
  as written from scratch.
