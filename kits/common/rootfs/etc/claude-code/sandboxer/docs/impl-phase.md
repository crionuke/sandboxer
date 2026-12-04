# Implement phase

1. The ticket is the issue that the user names (`#<n>`), or "the next ticket": the oldest open issue with no assignee
   and the label of the `ready-for-agent` role. If there is no such issue, or the named issue has a different
   assignee, tell the user and stop. Read the ticket with `gh issue view <n> --comments` and assign it to yourself.
2. Name a new branch `<n>-<short-slug>` for a ticket and `<short-slug>` for other tasks, in lowercase words with
   hyphens. If the clone is already on the branch of the task, use it. Else, if `git status --porcelain` shows
   changes in the clone, tell the user and stop. If not, run `git fetch origin` and
   `git switch --no-track -c <branch> origin/<base>`.
3. A server gets its port as `/etc/claude-code/sandboxer/docs/sandbox-limits.md` tells (Servers in the sandbox).
4. Do the full task: code, tests and docs. Make sure that the checks pass. Do not fix a check that also fails on
   `origin/<base>`. In the reply, name each check that did not pass and the cause: the repo has no checks, the check
   cannot run in the sandbox, or the check also fails on `origin/<base>`.
5. Commit. Do not push. In the reply, give the commit hash, the branch and how to test. The user tests the result
   and asks for changes. Make a new commit for each change.
