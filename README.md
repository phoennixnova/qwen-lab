# qwen-lab

Scratch repo validating Tier 2 orchestration: Claude Code as merge gate,
Qwen3-Coder-30B (LM Studio + Aider) as an isolated worker.

## Loop

1. `agent\New-Task.ps1` files a GitHub Issue labelled `agent:queued`
2. `agent\Watch-Tasks.ps1` polls, claims one, creates `qwen/task-<n>` in a
   worktree under `X:\dev\qwen-lab.worktrees`
3. Aider drives Qwen inside that worktree; auto-commits
4. Tests run in the worktree. Green -> push + PR + `agent:review`.
   Red or no commits -> `agent:blocked`
5. Claude reviews the PR, rebases, merges

State lives in git and issue labels. There is no database.

## Run

```powershell
# one-shot validation
.\agent\Run-One.ps1

# continuous
.\agent\Watch-Tasks.ps1
```
