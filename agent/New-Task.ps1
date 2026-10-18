<#
.SYNOPSIS  File a task onto the queue.
.EXAMPLE
  .\New-Task.ps1 -Title "Add subtract()" -Body "Add subtract(a,b) to calc.py with a test." -Files src/calc.py,tests/test_calc.py
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Title,
    [Parameter(Mandatory)][string]$Body,
    [string[]]$Files
)
Import-Module "$PSScriptRoot\QwenLab.psm1" -Force
$cfg = Get-QwenConfig

$full = $Body
if ($Files) { $full += "`n`nFiles: " + ($Files -join ", ") }

Invoke-Gh issue create --title $Title --body $full --label $cfg.Labels.Queued
