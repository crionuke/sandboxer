# AGENT

These instructions apply to each repo in the Docker Sandbox (sbx) of the session. A repo `CLAUDE.md` has priority
over this file. A rule in `.claude/rules/` of a repo has priority over this file and over a skill. A rule in
`/etc/claude-code/.claude/rules/` has the priority of this file.

## Language

- Write to the user in the language of the user. Keep the replies short.
- Write docs, agent instructions, code, commits, issues and PRs in English.
- Write English text in ASD-STE100 Simplified Technical English.

## Repos

- The session starts in the folder of a project. Clone another repo with
  `git clone https://github.com/<owner>/<repo>.git ~/Workspace/<owner>/<repo>`. The host does not see this clone.
- Before you run `git` or `gh`, `cd` into the clone. `git fetch`, `pull` and `push` work with no credential helper.
- The issues, PRDs and PRs are on GitHub. The commands are in `/etc/claude-code/sandboxer/docs/issue-tracker.md`.
  The labels are in `/etc/claude-code/sandboxer/docs/triage-labels.md`.

## Limits

The limits of the session are in `/etc/claude-code/sandboxer/docs/sandbox-limits.md`. Read it before the first Bash
command. If a command fails on a limit, tell the user. Do not find a way around it.

## Rules

Claude Code loads the rules of `/etc/claude-code/.claude/rules/` when you work on a file that matches their `paths`.
Before you make a new file, read the rule whose `paths` match it if the rule is not in the context yet.

## Development flow

For a ticket or a code task, do the implement phase (`/etc/claude-code/sandboxer/docs/impl-phase.md`). Do the
merge phase (`/etc/claude-code/sandboxer/docs/merge-phase.md`) only when the user asks for the PR or the merge.

A step is complete only when the output of `git` or `gh` shows it. The checks are the test, lint and build commands
of the repo: in the repo `CLAUDE.md`, or else in `.github/workflows`. `<base>` is the default branch.

## Agent config

The config in `/etc/claude-code` (`CLAUDE.md`, managed settings, skills, rules, docs) and the MCP servers come from
`crionuke/sandboxer` through a kit of `kits/` and `run.sh`. Do not edit them: make a PR to sandboxer. After the merge,
the sandbox gets the change only when the user makes it again: tell the user to push the clones that are only in the
VM, end the sessions, remove the sandbox with `sbx rm --force <name>` and run `run.sh claude` of the install clone
again in the project folder. Only the user runs `run.sh`. The memory files are not config: they are in
`~/.claude/projects/`, a mount of a folder of the host, and they stay when the user removes the sandbox.
The `.claude` folder of a project is part of the repo: `run.sh` does not change it.

## MCP servers

- The `mcp-gateway` MCP of sbx serves the remote MCP servers. `mcp-find` finds a server in its catalog.
- Before you use a tool of a server, call `mcp-add` with the server name. Do this one time in each session. The tools
  then have the name `mcp__mcp-gateway__<tool>`, with no server name. A skill or doc that names a tool with no prefix
  means this gateway tool.
- If `mcp-add` fails because a secret is missing, give the user the `sbx secret set mcp:<server>:<key>` command from
  the error. The user runs it in a terminal of the host and then restarts the sandbox: a running gateway does not read
  a new secret. Do not call `mcp-add` again in this session.

## Code

- Put information in names, assertion messages or the commit message, not in comments, except the doc comments that
  a language rule requires.
- Write short commit messages.

## Docs

| Doc | Purpose |
| --- | --- |
| `/etc/claude-code/sandboxer/docs/sandbox-limits.md` | What the sandbox cannot do and what to do instead. |
| `/etc/claude-code/sandboxer/docs/impl-phase.md` | Implement phase: ticket, branch, code, checks, commit. |
| `/etc/claude-code/sandboxer/docs/merge-phase.md` | Merge phase: review path, simplify (full path), PR, review, merge, notify. |
| `/etc/claude-code/sandboxer/docs/issue-tracker.md` | `gh` commands for issues, PRDs and PRs. |
| `/etc/claude-code/sandboxer/docs/triage-labels.md` | Triage roles and their labels. |
