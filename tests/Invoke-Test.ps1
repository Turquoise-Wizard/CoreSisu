<#
.SYNOPSIS
Runs the Pester suite in this folder and fails the run on any failure or empty run.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module 'Pester' -MinimumVersion '5.0'

$pesterConfiguration = New-PesterConfiguration
$pesterConfiguration.Run.Path = $PSScriptRoot
$pesterConfiguration.Run.PassThru = $true

$testResult = Invoke-Pester -Configuration $pesterConfiguration
if ($testResult.FailedCount -gt 0) {
    throw "$($testResult.FailedCount) test(s) failed"
}

if ($testResult.FailedBlocksCount -gt 0) {
    throw "$($testResult.FailedBlocksCount) block(s) failed in setup or teardown"
}

if ($testResult.FailedContainersCount -gt 0) {
    throw "$($testResult.FailedContainersCount) container(s) failed during discovery"
}

if (($testResult.PassedCount + $testResult.FailedCount) -eq 0) {
    throw 'No tests executed'
}
