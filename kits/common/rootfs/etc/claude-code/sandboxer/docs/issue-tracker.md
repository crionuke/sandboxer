# Issue tracker: GitHub

Issues and PRDs live as GitHub issues in whichever repo you are working in. Use the `gh` CLI for all operations.

`gh` infers the repo from the current working tree's `git remote -v`; from outside a clone, pass `--repo owner/name`.

## Conventions

- **Create an issue**: `gh issue create --title "..." --body "..."`. Use a heredoc for multi-line bodies.
- **Read an issue**: `gh issue view <number> --comments`, filtering comments by `jq` and also fetching labels.
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` with appropriate `--label` and `--state` filters.
- **Comment on an issue**: `gh issue comment <number> --body "..."`
- **Apply / remove labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Assign / unassign yourself**: `gh issue edit <number> --add-assignee @me` / `--remove-assignee @me`
- **Close**: `gh issue close <number> --comment "..."`

## Pull requests as a request surface

**Workspace default: no.** External pull requests are not part of the triage queue. Override per repo by placing an
`issue-tracker.md` under that repo's `docs/agents/`; the per-repo file wins.

Where a repo does flip this on, PRs run through the same triage roles as issues — a PR is an issue with attached
code — using the `gh pr` equivalents:

- **Read a PR**: `gh pr view <number> --comments`, and `gh pr diff <number>` for the diff.
- **List external PRs for triage**: `gh pr list --state open --json number,title,body,labels,author,authorAssociation,comments`,
  then keep only `authorAssociation` of `CONTRIBUTOR`, `FIRST_TIME_CONTRIBUTOR` or `NONE` (drop `OWNER`, `MEMBER`,
  `COLLABORATOR`).
- **Comment / label / close**: `gh pr comment`, `gh pr edit --add-label` / `--remove-label`, `gh pr close`.

GitHub shares one number space across issues and PRs, so a bare `#42` may be either. Resolve with `gh pr view 42`
and fall back to `gh issue view 42`.

## When a skill says "publish to the issue tracker"

Create a GitHub issue in the active repo.

## When a skill says "fetch the relevant ticket"

Run `gh issue view <number> --comments` from inside the relevant clone (or with `--repo owner/name`).

## Wayfinding operations

Used by `/wayfinder`. The **map** is a single issue whose **child** issues are its tickets.

- **Map**: an issue labelled `wayfinder:map` holding the Notes / Decisions-so-far / Fog body.
  `gh issue create --label wayfinder:map`.
- **Child ticket**: an issue linked to the map as a GitHub sub-issue, via `gh api` on the sub-issues endpoint,
  labelled `wayfinder:<type>` (`research`, `prototype`, `grilling`, `task`). Where sub-issues aren't enabled, add the
  child to a task list in the map body and put `Part of #<map>` at the top of the child body.
- **Blocking**: GitHub's native issue dependencies, the canonical and UI-visible representation. Add an edge with
  `gh api --method POST repos/<owner>/<repo>/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`,
  where `<blocker-db-id>` is the blocker's numeric **database id** from
  `gh api repos/<owner>/<repo>/issues/<n> --jq .id` — not its `#number`, not its `node_id`. Open blockers then show
  up in `issue_dependencies_summary.blocked_by`. Where dependencies aren't available, fall back to a
  `Blocked by: #<n>, #<n>` line at the top of the child body. A ticket is unblocked once every blocker is closed.
- **Frontier query**: list the map's open children, drop any carrying an assignee or an open blocker
  (`issue_dependencies_summary.blocked_by > 0`, or an open issue in the `Blocked by` line); first in map order wins.
- **Claim**: `gh issue edit <n> --add-assignee @me`, the session's first write.
- **Resolve**: `gh issue comment <n> --body "<answer>"`, then `gh issue close <n>`, then append a context pointer to
  the map's Decisions-so-far.
