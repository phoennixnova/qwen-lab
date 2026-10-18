<#
.SYNOPSIS
  Claude's merge-gate step: rebase a worker branch onto main, re-verify tests
  on the rebased result, merge, and clean up the worktree.

.DESCRIPTION
  The rebase happens INSIDE the task worktree, never in the main checkout.
  That is the whole point of the isolation: a conflicted rebase leaves the
  worktree sitting mid-rebase for you to resolve, while main stays clean.

  Tests are re-run AFTER the rebase, not before. The worker's green run proved
  the change worked against the base it started from; main may have moved since.

.EXAMPLE
  .\agent\Merge-Task.ps1 -IssueNumber 7
  .\agent\Merge-Task.ps1 -IssueNumber 7 -WhatIfOnly   # rebase + test, no merge
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$IssueNumber,
    [switch]$WhatIfOnly,
    [switch]$SkipTests,
    [switch]$KeepWorktree
)

$ErrorActionPreference = "Stop"
Import-Module "$PSScriptRoot\QwenLab.psm1" -Force
$cfg = Get-QwenConfig

$branch   = "$($cfg.BranchPrefix)$IssueNumber"
$worktree = Join-Path $cfg.WorktreeRoot "task-$IssueNumber"

function Fail($m) { Write-Host "`n  FAILED: $m" -ForegroundColor Red; exit 1 }
function Note($m) { Write-Host "  $m" -ForegroundColor DarkGray }

Write-Host "Merge gate: $branch" -ForegroundColor Cyan

if (-not (Test-Path $worktree)) {
    Fail "No worktree at $worktree. If it was already removed, merge the PR directly with gh."
}

# ---------------------------------------------------------------- 1. rebase
Note "fetching origin"
& git -C $worktree fetch origin 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Fail "fetch failed" }

# Bail out early if the worktree has uncommitted work - rebasing would eat it.
$dirty = & git -C $worktree status --porcelain
if ([bool]$dirty) {
    Write-Host $dirty
    Fail "Worktree has uncommitted changes. Commit or discard them first."
}

Note "rebasing onto origin/$($cfg.BaseBranch)"
& git -C $worktree rebase "origin/$($cfg.BaseBranch)" 2>&1 | Write-Host
if ($LASTEXITCODE -ne 0) {
    Write-Host @"

  Rebase conflicted. The worktree is mid-rebase and main is untouched.

  Resolve it IN THE WORKTREE, not the main checkout:
      cd $worktree
      git status
      # fix conflicts, then:
      git add -A; git rebase --continue
      # or abandon:
      git rebase --abort

  Then re-run: .\agent\Merge-Task.ps1 -IssueNumber $IssueNumber
"@ -ForegroundColor Yellow
    exit 2
}

# ---------------------------------------------------------------- 2. retest
if (-not $SkipTests) {
    Note "running tests on the rebased result"
    Push-Location $worktree
    try {
        $out = Invoke-Expression $cfg.TestCommand 2>&1 | Out-String
        $ok  = ($LASTEXITCODE -eq 0)
    } finally { Pop-Location }

    Write-Host $out
    if (-not $ok) {
        Set-TaskState -Number $IssueNumber -To $cfg.Labels.Blocked `
            -Comment "Tests fail after rebase onto ``$($cfg.BaseBranch)``. The change worked against its original base; main has moved. Needs manual fixing in the worktree."
        Fail "Tests red after rebase. Issue moved to $($cfg.Labels.Blocked)."
    }
    Note "tests green"
}

# ---------------------------------------------------------------- 3. push
Note "pushing rebased branch"
& git -C $worktree push --force-with-lease origin $branch 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Fail "push rejected. Someone else moved $branch - inspect before forcing."
}

if ($WhatIfOnly) {
    Write-Host "`n  Rebase clean, tests green, branch pushed. Stopping before merge (-WhatIfOnly)." -ForegroundColor Green
    exit 0
}

# ---------------------------------------------------------------- 4. merge
$prNum = (Invoke-Gh pr list --head $branch --state open --json 'number' --jq '.[0].number') | Select-Object -First 1
if (-not [bool]$prNum) { Fail "No open PR found for $branch." }

Note "merging PR #$prNum (squash)"
Invoke-Gh pr merge $prNum --squash --delete-branch | Out-Null

# ---------------------------------------------------------------- 5. cleanup
if (-not $KeepWorktree) {
    Note "removing worktree"
    & git -C $cfg.RepoRoot worktree remove $worktree --force 2>&1 | Out-Null
    & git -C $cfg.RepoRoot worktree prune
    & git -C $cfg.RepoRoot branch -D $branch 2>&1 | Out-Null
}

& git -C $cfg.RepoRoot fetch origin 2>&1 | Out-Null
& git -C $cfg.RepoRoot merge --ff-only "origin/$($cfg.BaseBranch)" 2>&1 | Out-Null

Write-Host "`n  MERGED: #$IssueNumber via PR #$prNum" -ForegroundColor Green
