BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Copy-UpdateLog' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        $computerName = 'TESTPC'
        $logFolderPath = Join-Path -Path $testRootPath -ChildPath 'Temp'
        $networkLogFolderPath = Join-Path -Path $testRootPath -ChildPath 'Share'
        $hpWorkFolderPath = Join-Path -Path $testRootPath -ChildPath 'HPIA-Work'
        $logPath = Join-Path -Path $logFolderPath -ChildPath 'TESTPC-UpdateFirmware.log'
        $hpReportFolderPath = Join-Path -Path $hpWorkFolderPath -ChildPath 'Report'
        foreach ($folderPath in $logFolderPath, $networkLogFolderPath, $hpReportFolderPath) {
            New-Item -ItemType 'Directory' -Path $folderPath -Force | Out-Null
        }
        Set-Content -LiteralPath $logPath -Value 'first line'
        $script:skipLogCopy = $false
    }

    It 'copies only the log of this script' {
        foreach ($name in 'TESTPC-Lenovo-a.log', 'TESTPC-WINUPTP.log', 'TESTPC-UpdateFirmware.log.old') {
            Set-Content -LiteralPath (Join-Path -Path $logFolderPath -ChildPath $name) -Value 'x'
        }
        Set-Content -LiteralPath (Join-Path -Path $hpReportFolderPath -ChildPath 'report.html') -Value 'x'
        Copy-UpdateLog
        @(Get-ChildItem -LiteralPath $networkLogFolderPath -Recurse).Name |
            Should -Be 'TESTPC-UpdateFirmware.log'
        $copiedLogPath = Join-Path -Path $networkLogFolderPath -ChildPath 'TESTPC-UpdateFirmware.log'
        Get-Content -LiteralPath $copiedLogPath | Select-Object -First 1 | Should -Be 'first line'
    }

    It 'copies nothing when the run was not due' {
        $script:skipLogCopy = $true
        Copy-UpdateLog
        @(Get-ChildItem -LiteralPath $networkLogFolderPath).Count | Should -Be 0
        Get-Content -LiteralPath $logPath | Should -Be 'first line'
    }

    It 'logs a warning when the share is missing' {
        $networkLogFolderPath = Join-Path -Path $testRootPath -ChildPath 'Missing'
        { Copy-UpdateLog } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*Network log folder is unavailable'
    }

    It 'logs a warning when the log cannot be copied' {
        Mock -CommandName 'Copy-Item' -MockWith { throw 'access denied' }
        { Copy-UpdateLog } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*Log copy failed: access denied'
    }
}

Describe 'Limit-UpdateLog' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'TESTPC-UpdateFirmware.log'
        $logMaximumBytes = 1000
        $logKeptLineCount = 5
    }

    It 'keeps only the newest lines of a large log, in the same file' {
        # A letter outside ASCII, as in the Finnish error texts of Windows.
        $letter = [char]0x00F6
        $line = 1..200 | ForEach-Object { "line $_ l${letter}ytynyt" }
        Set-Content -LiteralPath $logPath -Value $line -Encoding 'UTF8'
        Limit-UpdateLog
        Get-Content -LiteralPath $logPath -Encoding 'UTF8' | Should -Be $line[195..199]
        @(Get-ChildItem -LiteralPath $testRootPath).Name | Should -Be 'TESTPC-UpdateFirmware.log'
    }

    It 'leaves a small log alone' {
        $line = 1..20 | ForEach-Object { "line $_" }
        Set-Content -LiteralPath $logPath -Value $line -Encoding 'UTF8'
        Limit-UpdateLog
        Get-Content -LiteralPath $logPath | Should -Be $line
    }

    It 'does nothing when there is no log yet' {
        { Limit-UpdateLog } | Should -Not -Throw
        Test-Path -LiteralPath $logPath | Should -BeFalse
    }
}
