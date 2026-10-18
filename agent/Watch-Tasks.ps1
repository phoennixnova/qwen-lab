<#
.SYNOPSIS  Supervisor loop. Polls the queue and runs tasks one at a time.
.NOTES     One 4090 == one worker. Do not run two of these.
#>
[CmdletBinding()]
param([int]$MaxTasks = 0)

$ErrorActionPreference = "Continue"
Import-Module "$PSScriptRoot\QwenLab.psm1" -Force
$cfg = Get-QwenConfig
$done = 0
$modelWasDown = $false

Write-Host "Watching queue (label: $($cfg.Labels.Queued)). Ctrl+C to stop." -ForegroundColor Cyan

while ($true) {
    if ($MaxTasks -gt 0 -and $done -ge $MaxTasks) { break }

    # Wait for the model rather than draining the queue into agent:blocked.
    # Nothing is claimed while it is down, so a task sits queued and is picked
    # up intact once LM Studio is back.
    $model = Test-QwenModel
    if (-not $model.Ok) {
        if (-not $modelWasDown) {
            Write-Host "`n[$(Get-Date -f HH:mm:ss)] waiting on the model - nothing will be claimed" -ForegroundColor Yellow
            Write-Host "  $($model.Reason)" -ForegroundColor Yellow
            $modelWasDown = $true
        }
        Start-Sleep -Seconds $cfg.PollSeconds
        continue
    }
    if ($modelWasDown) {
        Write-Host "[$(Get-Date -f HH:mm:ss)] model loaded, context $($model.LoadedContext) - resuming" -ForegroundColor Green
        $modelWasDown = $false
    }
    try {
        $issue = Get-NextQueuedTask
    } catch {
        Write-Host "queue poll failed: $_" -ForegroundColor Yellow
        Start-Sleep -Seconds $cfg.PollSeconds; continue
    }
    if (-not $issue) { Start-Sleep -Seconds $cfg.PollSeconds; continue }

    Write-Host "`n[$(Get-Date -f HH:mm:ss)] #$($issue.number) $($issue.title)" -ForegroundColor Cyan
    & "$PSScriptRoot\Run-One.ps1" -IssueNumber $issue.number
    $done++
}
