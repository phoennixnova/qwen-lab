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
