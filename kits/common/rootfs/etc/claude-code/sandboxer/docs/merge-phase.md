# Merge phase

Do this phase only when the user asks for the merge. When the user asks only for the PR, select the path and do steps
1 and 2. Before each push, run the checks and remove unnecessary words in the lines that you changed. To stop is to
end the phase and do step 7.

Select the review path: run `git fetch origin`, then read
`git diff --numstat origin/<base>...HEAD`. A binary file (`-` in the line columns) makes the path Full.

| Path | Condition | Reviews of step 3 |
| --- | --- | --- |
| Light | The sum of added and deleted lines is less than 100. The lines of `.md` files do not count, except the agent instructions: `CLAUDE.md`, `SKILL.md`, the files in `.claude/` and the files of `kits/*/rootfs/etc/claude-code/` in `crionuke/sandboxer`. A renamed file counts when one of its two names counts. | `code-review medium <pr>`. |
| Full | All other diffs. | `code-review high <pr>` and `mattpocock-skills:code-review` with `origin/<base>` and the spec. |

1. Full path only: run the `simplify` skill against `origin/<base>`. Commit.
2. Push with `git push origin HEAD`.
   Open the PR, or use the existing PR. For a ticket, put `Closes #<n>` in the body and make sure that
   `closingIssuesReferences` shows the issue. For other tasks, put the task in the body as the spec. Show the PR link.
   `<pr>` is the number of the PR.
3. Run the reviews of the path. The spec of `mattpocock-skills:code-review` is the issue for a ticket and the PR body
   for other tasks. Fix each finding, or keep the code and give a reason. Push.
   In the chat reply, give each finding one time with `fixed` or `kept: <reason>`.
4. Read the state of the PR with `gh pr view <pr> --json headRefOid,mergeable,mergeStateStatus,statusCheckRollup`.
   To wait, run a loop of this command as a background Bash command, not a foreground `sleep`. The loop ends when
   the wait is complete or its time limit ends. Wait while `mergeable` is `UNKNOWN`. If it is `UNKNOWN` after
   1 minute, stop with the reason `timeout`. If the PR is behind
   `<base>` or has conflicts, run `git fetch origin` and merge `origin/<base>` into
   the branch. Do not rebase or force-push. Keep the behavior of the two sides. Push and do step 4 again. Stop when a
   third merge is necessary.
5. Wait for the status checks of the last pushed commit: `headRefOid` must be the hash of that commit, else the list
   can show the checks of the commit before. After 30 minutes, stop with the reason `timeout`. A PR that has no
   status checks 1 minute after the push is green. Do not use `gh pr checks`: it fails when the PR has no status
   checks. If a check fails, fix the cause, push and do step 4 again. Stop when the same check fails a third time,
   or when the check also fails on `<base>`.
6. Run `gh pr merge --squash`. If `gh` refuses, or the state is not `MERGED`, stop and give the reason. Then end the
   servers and delete the remote branch with `gh api -X DELETE repos/<owner>/<repo>/git/refs/heads/<branch>`. The
   squash commit is not on the branch, so in the clone run `git switch <base>`, `git pull origin --ff-only` and
   `git branch -D <branch>`. If a command fails, tell the user the reason: the result stays `merged`.
7. After the merge or a stop, send `/notify-admin` with the title, the PR URL, the issue URL for a ticket and the
   result: `merged` or `stopped at <step>: <reason>`. After the merge, attach the images that the section Images of
   `notify-admin` selects. A failed notification does not change the result.
