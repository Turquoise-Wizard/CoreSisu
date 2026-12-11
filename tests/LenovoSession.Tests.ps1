BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)

    $script:startLine = '2026-12-10 16.34.01.101:[tid:9] Info [Add.Start]: ' +
        'SystemUpdate_DoAutoUpdate auto update start!'
    $script:endLine = '2026-12-10 16.39.16.503:[tid:9] Info [Add.End]: ' +
        'SystemUpdate_DoAutoUpdate auto update end!'

    function Add-SessionLogText {
        param([string]$Path, [string[]]$Line)
        $text = ($Line -join "`r`n") + "`r`n"
        [System.IO.File]::AppendAllText($Path, $text, [System.Text.UTF8Encoding]::new($false))
    }
}

Describe 'Wait-LenovoUpdateSession' {
    BeforeEach {
        $lenovoLogSourcePath = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString())
        $addinFolderPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
        New-Item -ItemType 'Directory' -Path $addinFolderPath -Force | Out-Null
        $script:addinFolderPath = $addinFolderPath
        $logPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'test.log'
        $script:sleepCount = 0
        $script:onSleep = $null
        Mock -CommandName 'Start-Sleep' -MockWith {
            $script:sleepCount++
            if ($null -ne $script:onSleep) { & $script:onSleep $script:sleepCount }
        }
    }

    It 'returns true when start and end appear in a new log file' {
        $offset = Get-LenovoSessionLogOffset
        $newLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_new.log'
        Add-SessionLogText -Path $newLogPath -Line $script:startLine, $script:endLine
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 10 | Should -BeTrue
    }

    It 'ignores an earlier session in the same file' {
        $addinLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_old.log'
        Add-SessionLogText -Path $addinLogPath -Line $script:startLine, $script:endLine
        $offset = Get-LenovoSessionLogOffset
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 10 | Should -BeFalse
    }

    It 'waits until the end line appears' {
        $addinLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        $offset = Get-LenovoSessionLogOffset
        Add-SessionLogText -Path $addinLogPath -Line $script:startLine
        $script:growingLogPath = $addinLogPath
        $script:onSleep = {
            param($count)
            if ($count -eq 3) { Add-SessionLogText -Path $script:growingLogPath -Line $script:endLine }
        }
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 10 | Should -BeTrue
        Should -Invoke -CommandName 'Start-Sleep' -Times 3 -Exactly
    }

    It 'gives up after 5 minutes when no session starts' {
        $offset = Get-LenovoSessionLogOffset
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 120 | Should -BeFalse
        Should -Invoke -CommandName 'Start-Sleep' -Times 30 -Exactly
        Test-Path -LiteralPath $logPath | Should -BeFalse
    }

    It 'logs every 5 minutes that the session is still running' {
        $offset = Get-LenovoSessionLogOffset
        $script:growingLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        Add-SessionLogText -Path $script:growingLogPath -Line $script:startLine
        $script:onSleep = {
            param($count)
            if ($count -eq 65) { Add-SessionLogText -Path $script:growingLogPath -Line $script:endLine }
        }
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 120 | Should -BeTrue
        $line = @(Get-Content -LiteralPath $logPath)
        $line.Count | Should -Be 2
        $line[0] | Should -Match '\[INFO\].*still working after 5 minutes.*Do not restart'
        $line[1] | Should -Match '\[INFO\].*still working after 10 minutes.*Do not restart'
    }

    It 'gives up at the timeout when the session never ends' {
        $addinLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        $offset = Get-LenovoSessionLogOffset
        Add-SessionLogText -Path $addinLogPath -Line $script:startLine
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 10 | Should -BeFalse
        Should -Invoke -CommandName 'Start-Sleep' -Times 60 -Exactly
    }

    It 'reads a log that another process has open for writing' {
        $addinLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        $offset = Get-LenovoSessionLogOffset
        $stream = [System.IO.FileStream]::new(
            $addinLogPath,
            [System.IO.FileMode]::Create,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes(
                ($script:startLine, $script:endLine -join "`r`n") + "`r`n"
            )
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush()
            Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 10 | Should -BeTrue
        }
        finally {
            $stream.Dispose()
        }
    }

    It 'reads a file again from the start when it is shorter than its offset' {
        $addinLogPath = Join-Path -Path $script:addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        Add-SessionLogText -Path $addinLogPath -Line $script:startLine, $script:endLine
        $offset = @{ $addinLogPath = 1000000 }
        Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes 10 | Should -BeTrue
    }
}

Describe 'Get-LenovoSessionLogOffset' {
    BeforeEach {
        $logPath = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).log"
    }

    It 'returns an empty offset table when the log folder does not exist' {
        $lenovoLogSourcePath = Join-Path -Path $TestDrive -ChildPath 'missing'
        $offset = $null
        { $offset = Get-LenovoSessionLogOffset } | Should -Not -Throw
        $offset.Count | Should -Be 0
    }

    It 'returns the length in bytes of each add-in log' {
        $lenovoLogSourcePath = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString())
        $addinFolderPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
        New-Item -ItemType 'Directory' -Path $addinFolderPath -Force | Out-Null
        $addinLogPath = Join-Path -Path $addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        [System.IO.File]::WriteAllBytes($addinLogPath, [byte[]](1..7))
        $offset = Get-LenovoSessionLogOffset
        $offset.Count | Should -Be 1
        $offset[$addinLogPath] | Should -Be 7
    }
}

Describe 'Get-LenovoSessionLogOffset with open files' {
    BeforeEach {
        $lenovoLogSourcePath = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString())
        $script:openFolderPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
        $logPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'test.log'
        New-Item -ItemType 'Directory' -Path $script:openFolderPath -Force | Out-Null
    }

    It 'returns the real length while another handle has just appended and flushed data' {
        $addinLogPath = Join-Path -Path $script:openFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
        $stream = [System.IO.FileStream]::new(
            $addinLogPath,
            [System.IO.FileMode]::Create,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            $bytes = [byte[]](1..200)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush()
            $offset = Get-LenovoSessionLogOffset
            $offset[$addinLogPath] | Should -Be 200
        }
        finally {
            $stream.Dispose()
        }
    }

    It 'does not throw for a file that cannot be opened and still returns the other files' {
        $lockedPath = Join-Path -Path $script:openFolderPath -ChildPath 'LenovoSystemUpdateAddin_locked.log'
        $otherPath = Join-Path -Path $script:openFolderPath -ChildPath 'LenovoSystemUpdateAddin_other.log'
        [System.IO.File]::WriteAllBytes($otherPath, [byte[]](1..5))
        $stream = [System.IO.FileStream]::new(
            $lockedPath,
            [System.IO.FileMode]::Create,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )
        try {
            { Get-LenovoSessionLogOffset } | Should -Not -Throw
            $offset = Get-LenovoSessionLogOffset
            $offset[$otherPath] | Should -Be 5
            $offset.ContainsKey($lockedPath) | Should -BeTrue
        }
        finally {
            $stream.Dispose()
        }
    }
}
