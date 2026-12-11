BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Set-LenovoVantageConfiguration' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $lenovoUpdateSchedulePath = Join-Path -Path $testRootPath -ChildPath 'UpdateSchedule.xml'
        $scheduleXml = @(
            '<?xml version="1.0" encoding="utf-16"?>'
            '<SetScheduleRequest>'
            '  <ScheduleList>'
            '    <Item name="Frequency" value="Weekly" />'
            '    <Item name="SchedulerAbility" value="ON" />'
            '    <Item name="BIOSAndFirmwareAutoUpdates" value="ON" />'
            '  </ScheduleList>'
            '</SetScheduleRequest>'
        ) -join "`r`n"
        $scheduleFile = (New-Item -ItemType 'File' -Path $lenovoUpdateSchedulePath).FullName
        # XmlDocument needs a real file system path, not a TestDrive: path.
        $lenovoUpdateSchedulePath = $scheduleFile
        [System.IO.File]::WriteAllText($scheduleFile, $scheduleXml, [System.Text.Encoding]::Unicode)
        $script:taskState = 'Ready'
        $script:taskExists = $true
        Mock -CommandName 'Get-ScheduledTask' -MockWith {
            if ($script:taskExists) {
                [PSCustomObject]@{ TaskName = $TaskName; State = $script:taskState }
            }
        }
        Mock -CommandName 'Disable-ScheduledTask' -MockWith { }
    }

    It 'disables the weekly, monthly and run-once Lenovo update tasks when they are enabled' {
        Set-LenovoVantageConfiguration
        Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 3 -Exactly -ParameterFilter {
            $TaskPath -eq '\Lenovo\Vantage\Schedule\'
        }
        # The loop variable must not be called $taskName: PowerShell names are case-insensitive, so the
        # filter's $TaskName parameter would hide it.
        foreach ($taskSuffix in 'WeeklyTask', 'TVSUUpdateTask', 'TVSUUpdateTask_Once') {
            Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 1 -Exactly -ParameterFilter {
                $TaskName -eq "LenovoSystemUpdateAddin_$taskSuffix"
            }
        }
    }

    It 'leaves already disabled tasks alone' {
        $script:taskState = 'Disabled'
        Set-LenovoVantageConfiguration
        Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 0 -Exactly
    }

    It 'does not fail when the Lenovo tasks do not exist' {
        $script:taskExists = $false
        { Set-LenovoVantageConfiguration } | Should -Not -Throw
        Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 0 -Exactly
    }

    It 'turns the schedule off in UpdateSchedule.xml and changes nothing else' {
        Set-LenovoVantageConfiguration
        $scheduleFile = (Get-Item -LiteralPath $lenovoUpdateSchedulePath).FullName
        $savedXml = [xml][System.IO.File]::ReadAllText($scheduleFile)
        $savedItems = @{}
        foreach ($item in $savedXml.SetScheduleRequest.ScheduleList.Item) {
            $savedItems[$item.name] = $item.value
        }
        $savedItems['SchedulerAbility'] | Should -Be 'OFF'
        $savedItems['Frequency'] | Should -Be 'Weekly'
        $savedItems['BIOSAndFirmwareAutoUpdates'] | Should -Be 'ON'
        $firstBytes = [System.IO.File]::ReadAllBytes($scheduleFile)[0..1]
        $firstBytes[0] | Should -Be 255
        $firstBytes[1] | Should -Be 254
    }

    It 'leaves a schedule that is already off alone' {
        $scheduleFile = (Get-Item -LiteralPath $lenovoUpdateSchedulePath).FullName
        $offXml = [System.IO.File]::ReadAllText($scheduleFile).Replace(
            'name="SchedulerAbility" value="ON"', 'name="SchedulerAbility" value="OFF"')
        [System.IO.File]::WriteAllText($scheduleFile, $offXml, [System.Text.Encoding]::Unicode)
        (Get-Item -LiteralPath $lenovoUpdateSchedulePath).LastWriteTimeUtc = [datetime]'2020-01-01'
        $before = (Get-Item -LiteralPath $lenovoUpdateSchedulePath).LastWriteTimeUtc
        $script:taskExists = $false
        Set-LenovoVantageConfiguration
        (Get-Item -LiteralPath $lenovoUpdateSchedulePath).LastWriteTimeUtc | Should -Be $before
        Test-Path -LiteralPath $logPath | Should -BeFalse
    }

    It 'logs nothing when the file and the tasks do not exist' {
        Remove-Item -LiteralPath $lenovoUpdateSchedulePath
        $script:taskExists = $false
        { Set-LenovoVantageConfiguration } | Should -Not -Throw
        Test-Path -LiteralPath $logPath | Should -BeFalse
    }

    It 'logs a WARNING and still disables the tasks when the file is damaged' {
        Set-Content -LiteralPath $lenovoUpdateSchedulePath -Value 'not xml'
        { Set-LenovoVantageConfiguration } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*UpdateSchedule'
        Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 3 -Exactly
    }

    It 'continues when one task cannot be disabled' {
        Mock -CommandName 'Disable-ScheduledTask' -MockWith { throw 'access denied' } -ParameterFilter {
            $TaskName -eq 'LenovoSystemUpdateAddin_WeeklyTask'
        }
        { Set-LenovoVantageConfiguration } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING'
        Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 2 -Exactly -ParameterFilter {
            $TaskName -ne 'LenovoSystemUpdateAddin_WeeklyTask'
        }
    }
}

Describe 'Write-LenovoVantageStatus' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $lenovoUpdateSchedulePath = Join-Path -Path $testRootPath -ChildPath 'UpdateSchedule.xml'
        $scheduleXml = @(
            '<?xml version="1.0" encoding="utf-16"?>'
            '<SetScheduleRequest>'
            '  <ScheduleList>'
            '    <Item name="Frequency" value="Weekly" />'
            '    <Item name="SchedulerAbility" value="OFF" />'
            '  </ScheduleList>'
            '</SetScheduleRequest>'
        )
        Set-Content -LiteralPath $lenovoUpdateSchedulePath -Value $scheduleXml -Encoding 'Unicode'
        $script:scheduledTasks = @(
            [PSCustomObject]@{ TaskName = 'LenovoSystemUpdateAddin_WeeklyTask'; State = 'Disabled' }
            [PSCustomObject]@{ TaskName = 'LenovoOtherAddin_DailyTask'; State = 'Ready' }
        )
        $script:installedAppNames = @()
        Mock -CommandName 'Get-ScheduledTask' -MockWith { $script:scheduledTasks }
        Mock -CommandName 'Get-AppxPackage' -MockWith {
            if ($Name -in $script:installedAppNames) {
                [PSCustomObject]@{ Name = $Name }
            }
        }
    }

    It 'logs one INFO line when the schedule is off and no app is installed' {
        Write-LenovoVantageStatus
        $line = @(Get-Content -LiteralPath $logPath)
        $line.Count | Should -Be 1
        $line[0] | Should -Match '\[INFO\].*schedule OFF, enabled tasks: none, Vantage app: none$'
    }

    It 'warns when the schedule is on' {
        $onXml = (Get-Content -LiteralPath $lenovoUpdateSchedulePath -Raw).Replace('value="OFF"', 'value="ON"')
        Set-Content -LiteralPath $lenovoUpdateSchedulePath -Value $onXml -Encoding 'Unicode'
        Write-LenovoVantageStatus
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*schedule ON'
    }

    It 'warns about an enabled System Update task, also one with a new name' {
        $script:scheduledTasks = @(
            [PSCustomObject]@{ TaskName = 'LenovoSystemUpdateAddin_NewTask'; State = 'Ready' }
        )
        Write-LenovoVantageStatus
        Get-Content -LiteralPath $logPath -Raw |
            Should -Match 'WARNING.*enabled tasks: LenovoSystemUpdateAddin_NewTask,'
    }

    It 'warns when a Vantage app is installed' {
        $script:installedAppNames = @('E046963F.LenovoSettingsforEnterprise')
        Write-LenovoVantageStatus
        Get-Content -LiteralPath $logPath -Raw |
            Should -Match 'WARNING.*Vantage app: E046963F\.LenovoSettingsforEnterprise'
    }

    It 'accepts a computer without the schedule file and without Lenovo tasks' {
        Remove-Item -LiteralPath $lenovoUpdateSchedulePath
        $script:scheduledTasks = @()
        Write-LenovoVantageStatus
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*schedule not created yet'
    }

    It 'logs a WARNING and does not throw when the state cannot be read' {
        Mock -CommandName 'Get-AppxPackage' -MockWith { throw 'access denied' }
        { Write-LenovoVantageStatus } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*could not be checked: access denied'
    }
}

Describe 'Enable-LenovoVantageLogging' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $lenovoFileLoggerPath = 'TestRegistry:\Lenovo\' + [guid]::NewGuid().ToString()
    }

    It 'turns on Vantage file logging' {
        Enable-LenovoVantageLogging
        $loggerValues = Get-ItemProperty -LiteralPath $lenovoFileLoggerPath
        $loggerValues.LenovoVantageShell | Should -Be 'Trace'
        $loggerValues.AllLogs | Should -Be 'Trace'
    }

    It 'is idempotent' {
        Enable-LenovoVantageLogging
        { Enable-LenovoVantageLogging } | Should -Not -Throw
        $loggerValues = Get-ItemProperty -LiteralPath $lenovoFileLoggerPath
        $loggerValues.LenovoVantageShell | Should -Be 'Trace'
        $loggerValues.AllLogs | Should -Be 'Trace'
    }
}
