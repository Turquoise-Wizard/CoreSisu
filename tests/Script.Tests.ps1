BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
}

Describe 'UpdateFirmware-Claude.ps1 script-wide checks' {
    BeforeAll {
        $scriptBytes = [System.IO.File]::ReadAllBytes($scriptUnderTestPath)
        $scriptLines = [System.IO.File]::ReadAllLines($scriptUnderTestPath)
    }

    It 'is pure ASCII' {
        $nonAsciiCount = @($scriptBytes | Where-Object { $_ -gt 0x7F }).Count
        $nonAsciiCount | Should -Be 0
    }

    It 'uses CRLF line endings only' {
        $bareLineFeedCount = 0
        for ($i = 0; $i -lt $scriptBytes.Length; $i++) {
            if ($scriptBytes[$i] -eq 0x0A -and ($i -eq 0 -or $scriptBytes[$i - 1] -ne 0x0D)) {
                $bareLineFeedCount++
            }
        }
        $bareLineFeedCount | Should -Be 0
    }

    It 'has no line longer than 115 characters' {
        $longLines = @($scriptLines | Where-Object { $_.Length -gt 115 })
        $longLines.Count | Should -Be 0
    }

    It 'has exactly one biosPassword assignment line' {
        $assignmentLines = @($scriptLines | Where-Object { $_ -match '^\s*\$biosPassword\s*=' })
        $assignmentLines.Count | Should -Be 1
    }

    It 'never writes group policies' {
        $scriptText = [System.IO.File]::ReadAllText($scriptUnderTestPath)
        $scriptText | Should -Not -Match '(?i)\\Policies\\'
        $scriptText | Should -Not -Match '(?i)\.adm[xl]\b'
    }

    It 'parses without errors' {
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile(
            $scriptUnderTestPath, [ref]$null, [ref]$parseErrors)
        @($parseErrors).Count | Should -Be 0
    }

    It 'has no PSScriptAnalyzer findings' -Skip:(-not (Get-Module -ListAvailable 'PSScriptAnalyzer')) {
        $findings = @(Invoke-ScriptAnalyzer -Path $scriptUnderTestPath -Severity 'Warning', 'Error', 'Information')
        $findings.Count | Should -Be 0
    }

    It 'loads definitions without running the main block' {
        $logPath = Join-Path -Path 'C:\Temp' -ChildPath "$($env:COMPUTERNAME)-UpdateFirmware.log"
        $lengthBefore = if (Test-Path -LiteralPath $logPath) { (Get-Item -LiteralPath $logPath).Length } else { 0 }
        . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
        $lengthAfter = if (Test-Path -LiteralPath $logPath) { (Get-Item -LiteralPath $logPath).Length } else { 0 }
        Get-Command -Name 'Write-UpdateLog' -CommandType 'Function' | Should -Not -BeNullOrEmpty
        $lengthAfter | Should -Be $lengthBefore
    }
}
