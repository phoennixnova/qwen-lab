<#
.SYNOPSIS  Run exactly one queued task end to end. Use this to validate the loop.
#>
[CmdletBinding()]
param([int]$IssueNumber = 0)

$ErrorActionPreference = "Stop"
Import-Module "$PSScriptRoot\QwenLab.psm1" -Force
$cfg = Get-QwenConfig

# Check the model BEFORE claiming anything. A claim, a worktree and a setup
# run are all expensive; discovering a dead server after them is not a
# diagnosis, it is wasted work and a mislabeled issue.
$model = Test-QwenModel
if (-not $model.Ok) {
    Write-Host "MODEL NOT READY - nothing claimed." -ForegroundColor Red
    Write-Host "  $($model.Reason)" -ForegroundColor Yellow
    exit 3
}
if ($model.OtherModels.Count -gt 0) {
    Write-Host "  warning: other models also loaded ($($model.OtherModels -join ', ')) - they are taking VRAM the coder model needs" -ForegroundColor Yellow
}
Write-Host "  model loaded, context $($model.LoadedContext) (via $($model.Api))" -ForegroundColor DarkGray

if ($IssueNumber -gt 0) {
    $json  = Invoke-Gh issue view $IssueNumber --json 'number,title,body'
    $issue = $json | ConvertFrom-Json
} else {
    $issue = Get-NextQueuedTask
}
if (-not $issue) { Write-Host "Queue empty."; return }

Write-Host "Task #$($issue.number): $($issue.title)" -ForegroundColor Cyan

$task = New-TaskWorktree -Issue $issue
Set-TaskState -Number $issue.number -To $cfg.Labels.Claimed `
    -Comment "Claimed by local Qwen worker. Worktree: ``$($task.Path)``"

$run = Invoke-QwenWorker -Task $task
if (-not $run.Ok) {
    Set-TaskState -Number $issue.number -To $cfg.Labels.Blocked `
        -Comment "Worker failed: $($run.Reason). Log: ``$($run.Log)``"
    Write-Host "BLOCKED: $($run.Reason)" -ForegroundColor Red
    return
}

$test = Test-TaskWorktree -Task $task
if (-not $test.Ok) {
    Set-TaskState -Number $issue.number -To $cfg.Labels.Blocked `
        -Comment "Worker committed $($run.Commits) change(s) but tests fail on ``$($task.Branch)``. Needs Claude."
    Write-Host "BLOCKED: tests red" -ForegroundColor Red
    Write-Host $test.Output
    return
}

Submit-TaskForReview -Task $task -TestOutput $test.Output.Trim()
Write-Host "READY FOR REVIEW: $($task.Branch)" -ForegroundColor Green

