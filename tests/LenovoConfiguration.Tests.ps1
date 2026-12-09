BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Set-LenovoVantageConfiguration' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $lenovoFileLoggerPath = 'TestRegistry:\Lenovo\' + [guid]::NewGuid().ToString()
        $script:taskState = 'Ready'
        $script:taskExists = $true
        Mock -CommandName 'Get-ScheduledTask' -MockWith {
            if ($script:taskExists) {
                [PSCustomObject]@{ TaskName = $TaskName; State = $script:taskState }
            }
        }
        Mock -CommandName 'Disable-ScheduledTask' -MockWith { }
    }

    It 'disables both Lenovo update tasks when they are enabled' {
        Set-LenovoVantageConfiguration
        Should -Invoke -CommandName 'Disable-ScheduledTask' -Times 2 -Exactly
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

    It 'turns on Vantage file logging' {
        Set-LenovoVantageConfiguration
        $loggerValues = Get-ItemProperty -LiteralPath $lenovoFileLoggerPath
        $loggerValues.LenovoVantageShell | Should -Be 'Trace'
        $loggerValues.AllLogs | Should -Be 'Trace'
    }

    It 'is idempotent' {
        Set-LenovoVantageConfiguration
        { Set-LenovoVantageConfiguration } | Should -Not -Throw
        $loggerValues = Get-ItemProperty -LiteralPath $lenovoFileLoggerPath
        $loggerValues.LenovoVantageShell | Should -Be 'Trace'
        $loggerValues.AllLogs | Should -Be 'Trace'
    }
}
