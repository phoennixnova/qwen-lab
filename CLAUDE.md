# Agent roles in this repo

Two agents work here. They never share a working directory.

| Agent | Where it runs | Writes to |
|---|---|---|
| **Claude Code** (you) | the main checkout at `X:\dev\qwen-lab` | `main` and your own branches |
| **Qwen3-Coder-30B** via Aider | git worktrees under `X:\dev\qwen-lab.worktrees` | `qwen/task-<n>` branches only |

## Your job: merge gate

You are the only agent permitted to merge. The worker pushes a branch and
opens a PR; it never merges and never touches `main`.

When asked to review:
1. `gh pr list --label agent:review`
2. Read the diff. The worker is a 30B model - assume plausible-looking but
   subtly wrong code. Check edge cases and error paths specifically.
3. Rebase onto `main` before merging to keep conflicts small.
4. Merge, then `agent/Remove-TaskWorktree`-equivalent cleanup.

## Hard rules

- **Never check out or edit a `qwen/task-*` branch in the main checkout.**
  That is what the worktree isolation exists to prevent. If you need to see
  worker code, read it from its worktree path or from the PR diff.
- Never run `agent\Watch-Tasks.ps1` yourself; it is a long-lived local
  process the user starts.
- Tasks under `agent:blocked` failed worker-side. Those are yours to fix
  directly - work on the existing `qwen/task-<n>` branch **from its
  worktree**, not from the main checkout.

## Filing work for the worker

Good worker tasks are mechanical, single-concern, and testable: boilerplate,
test scaffolding, reformatting, mechanical refactors, docstrings. Include a
`Files:` line to scope the edit set - the worker's usable context is ~64k,
not the model's nominal 256k.

Bad worker tasks: anything cross-cutting, architectural, or requiring
judgment about tradeoffs. Do those yourself.

```powershell
.\agent\New-Task.ps1 -Title "..." -Body "..." -Files src/foo.py,tests/test_foo.py
```

## Reviewing a worker branch

Always diff with three dots:

    git diff main...origin/qwen/task-<n>

Two dots compares branch tips, which conflates the worker's changes with
whatever main gained while the worker ran. It fabricates phantom deletions
every time main moves mid-task.

Merge with `agent\Merge-Task.ps1 -IssueNumber <n>`. It rebases inside the
worktree, re-runs tests on the rebased result, pushes with --force-with-lease,
resolves the PR by head branch, merges, and cleans up. Never merge by hand:
issues and PRs share one number sequence, so the PR number is never the issue
number.

On a conflicted rebase the script exits 2 and leaves the worktree mid-rebase.
Resolve it in that worktree.

## Green tests do not mean the task was done

The gate only proves the suite passes. It cannot tell that a requested test was
never written, or that a test asserts nothing. Check:

- Is every file the task named actually in the diff?
- Does the new test fail if the change is reverted?
- If the task specified an error path, is that path asserted?
