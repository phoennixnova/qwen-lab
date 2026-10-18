# QwenLab.psm1 - worker loop primitives.
# Git is the state machine: a task is claimed when its branch exists,
# done when that branch has commits AND tests pass.

. "$PSScriptRoot\config.ps1"

function Get-QwenConfig { $script:Cfg }

# Deliberately NOT an advanced function: a bare $args collects dash-prefixed
# tokens like --label verbatim. A param() block would try to bind them.
function Invoke-Gh {
    $cfg = Get-QwenConfig
    $full = @($args)
    if ($cfg.GitHubRepo) { $full += @("--repo", $cfg.GitHubRepo) }
    $out = & gh @full 2>&1
    if ($LASTEXITCODE -ne 0) { throw "gh failed: $out" }
    return $out
}

function Initialize-QwenLabels {
    $cfg = Get-QwenConfig
    $colors = @{ Queued='0e8a16'; Claimed='fbca04'; Review='1d76db'; Blocked='b60205' }
    foreach ($k in $cfg.Labels.Keys) {
        try { Invoke-Gh label create $cfg.Labels[$k] --color $colors[$k] --force | Out-Null }
        catch { Write-Host "  label $($cfg.Labels[$k]): $_" }
    }
}

function Get-NextQueuedTask {
    $cfg = Get-QwenConfig
    $json = Invoke-Gh issue list `
        --label $cfg.Labels.Queued `
        --state open --limit 1 `
        --json 'number,title,body'
    $items = $json | ConvertFrom-Json
    if (-not $items -or $items.Count -eq 0) { return $null }
    return $items[0]
}

function New-TaskWorktree {
    param([Parameter(Mandatory)]$Issue)
    $cfg    = Get-QwenConfig
    $branch = "$($cfg.BranchPrefix)$($Issue.number)"
    $path   = Join-Path $cfg.WorktreeRoot "task-$($Issue.number)"

    # Branch existing == already claimed. Idempotent re-entry.
    $exists = [bool](& git -C $cfg.RepoRoot branch --list $branch)
    if (-not (Test-Path $path)) {
        & git -C $cfg.RepoRoot fetch origin 2>&1 | Out-Null
        if ($exists) {
            & git -C $cfg.RepoRoot worktree add $path $branch
        } else {
            & git -C $cfg.RepoRoot worktree add $path -b $branch $cfg.BaseBranch
        }
        if ($LASTEXITCODE -ne 0) { throw "worktree add failed for $branch" }
    }
    [pscustomobject]@{ Branch = $branch; Path = $path; Issue = $Issue }
}

function Set-TaskState {
    param([Parameter(Mandatory)][int]$Number,
          [Parameter(Mandatory)][string]$To,
          [string]$Comment)
    $cfg = Get-QwenConfig
    $all = $cfg.Labels.Values
    foreach ($l in $all) {
        if ($l -ne $To) { try { Invoke-Gh issue edit $Number --remove-label $l | Out-Null } catch {} }
    }
    Invoke-Gh issue edit $Number --add-label $To | Out-Null
    if ($Comment) { Invoke-Gh issue comment $Number --body $Comment | Out-Null }
}

function Build-WorkerPrompt {
    param([Parameter(Mandatory)]$Issue, [Parameter(Mandatory)][string]$PromptPath)
    $body = @"
Task #$($Issue.number): $($Issue.title)

$($Issue.body)

Rules:
- Make the smallest change that satisfies the task.
- Do not modify files under agent/ or any .aider* config.
- Do not touch git history beyond your own commits.
- If the task is ambiguous, implement the most conservative reading and
  note the assumption in a code comment.
"@
    Set-Content -Path $PromptPath -Value $body -Encoding utf8
}

function Invoke-QwenWorker {
    param([Parameter(Mandatory)]$Task)
    $cfg = Get-QwenConfig

    $logDir = Join-Path $cfg.RepoRoot "agent\logs"
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $prompt = Join-Path $logDir "task-$($Task.Issue.number).prompt.md"
    $log    = Join-Path $logDir "task-$($Task.Issue.number).log"

    Build-WorkerPrompt -Issue $Task.Issue -PromptPath $prompt

    $env:OPENAI_API_BASE = $cfg.LmStudioBase
    $env:OPENAI_API_KEY  = "lm-studio"

    # Optional "Files:" line in the issue body scopes the edit set.
    $fileArgs = @()
    if ($Task.Issue.body -match '(?m)^\s*Files:\s*(.+)$') {
        foreach ($f in ($Matches[1] -split '[,\s]+' | Where-Object { $_ })) {
            $fileArgs += @("--file", $f)
        }
    }

    $argList = @(
        "--model", "openai/$($cfg.ModelId)",
        "--message-file", $prompt,
        "--yes-always",
        "--no-check-update",
        "--no-show-model-warnings"
    ) + $fileArgs

    Write-Host "  running aider in $($Task.Path)" -ForegroundColor DarkGray
    $p = Start-Process -FilePath "aider" -ArgumentList $argList `
            -WorkingDirectory $Task.Path -PassThru -NoNewWindow `
            -RedirectStandardOutput $log -RedirectStandardError "$log.err"

    if (-not $p.WaitForExit($cfg.WorkerTimeout * 1000)) {
        Write-Host "  worker exceeded $($cfg.WorkerTimeout)s - killing" -ForegroundColor Red
        try { $p.Kill() } catch {}
        return [pscustomobject]@{ Ok = $false; Reason = "timeout"; Log = $log }
    }

    # Aider exits 0 even on a no-op, so judge by git, not exit code.
    $commits = & git -C $Task.Path rev-list --count "$($cfg.BaseBranch)..HEAD"
    if ([int]$commits -eq 0) {
        return [pscustomobject]@{ Ok = $false; Reason = "no commits produced"; Log = $log }
    }
    [pscustomobject]@{ Ok = $true; Commits = [int]$commits; Log = $log }
}

function Test-TaskWorktree {
    param([Parameter(Mandatory)]$Task)
    $cfg = Get-QwenConfig
    Push-Location $Task.Path
    try {
        $out = Invoke-Expression $cfg.TestCommand 2>&1 | Out-String
        $ok  = $LASTEXITCODE -eq 0
    } finally { Pop-Location }
    [pscustomobject]@{ Ok = $ok; Output = $out }
}

function Submit-TaskForReview {
    param([Parameter(Mandatory)]$Task, [string]$TestOutput)
    $cfg = Get-QwenConfig
    & git -C $Task.Path push -u origin $Task.Branch 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "push failed for $($Task.Branch)" }

    $body = @"
Automated by the local Qwen worker. **Claude is the merge gate - do not auto-merge.**

Closes #$($Task.Issue.number)

Tests: passing
``````
$TestOutput
``````
"@
    try {
        Invoke-Gh pr create --base $cfg.BaseBranch --head $Task.Branch `
            --title "qwen: $($Task.Issue.title)" --body $body | Out-Null
    } catch {
        Write-Host "  PR may already exist: $_" -ForegroundColor DarkGray
    }
    Set-TaskState -Number $Task.Issue.number -To $cfg.Labels.Review `
        -Comment "Worker finished. Branch ``$($Task.Branch)`` pushed, tests green, awaiting Claude review."
}

function Remove-TaskWorktree {
    param([Parameter(Mandatory)][int]$Number, [switch]$DeleteBranch)
    $cfg  = Get-QwenConfig
    $path = Join-Path $cfg.WorktreeRoot "task-$Number"
    if (Test-Path $path) { & git -C $cfg.RepoRoot worktree remove $path --force }
    & git -C $cfg.RepoRoot worktree prune
    if ($DeleteBranch) {
        & git -C $cfg.RepoRoot branch -D "$($cfg.BranchPrefix)$Number" 2>&1 | Out-Null
    }
}

Export-ModuleMember -Function *

