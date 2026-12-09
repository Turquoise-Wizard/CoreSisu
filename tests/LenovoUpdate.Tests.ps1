BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)

    function New-FakeUpdateRow {
        param([string]$PackageID, [string]$Status, [string]$Title = "Package $PackageID")
        [PSCustomObject]@{
            PackageID = $PackageID
            Title     = $Title
            Version   = '1.0'
            Severity  = 'Recommended'
            Status    = $Status
        }
    }
}

Describe 'Invoke-LenovoUpdate' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $logFolderPath = $testRootPath
        $lenovoLogSourcePath = Join-Path -Path $testRootPath -ChildPath 'VantageLogs'
        $suHelperPath = 'C:\Fake\suhelper.exe'
        $script:retryNeeded = $false
        $script:vendorRestartRequired = $false
        $script:historyCalls = 0
        $script:historyBefore = @()
        $script:historyScan = $null
        $script:historyAfter = @()
        $script:scanExitCode = 0
        $script:updateExitCode = 0
        $script:protectionStatus = 'On'
        $script:cimClasses = @('Lenovo_Updates', 'LenovoUpdates')
        $script:instanceClassName = $null

        Mock -CommandName 'Get-CimClass' -MockWith {
            if ($ClassName -notin $script:cimClasses) {
                throw 'Invalid namespace or class'
            }
        }
        Mock -CommandName 'Get-CimInstance' -MockWith {
            $script:instanceClassName = $ClassName
            $script:historyCalls++
            # Calls: before, [after the scan when BitLocker handling is on], after the update.
            $afterCall = if ($lenovoSuspendBitLockerForBios) { 3 } else { 2 }
            if ($script:historyCalls -ge $afterCall) { return $script:historyAfter }
            if ($script:historyCalls -eq 2 -and $null -ne $script:historyScan) { return $script:historyScan }
            return $script:historyBefore
        }
        Mock -CommandName 'Invoke-NativeProcess' -MockWith {
            if ($ArgumentList -match 'scanonly') { return $script:scanExitCode }
            return $script:updateExitCode
        }
        Mock -CommandName 'Get-BitLockerVolume' -MockWith {
            [PSCustomObject]@{ ProtectionStatus = $script:protectionStatus }
        }
        Mock -CommandName 'Suspend-BitLocker' -MockWith { }
    }

    It 'calls SU Helper with -autoupdate -reboottype 0,3,5 -noreboot' {
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'C:\Fake\suhelper.exe' -and
            $ArgumentList -eq '-autoupdate -reboottype 0,3,5 -noreboot'
        }
    }

    It 'treats an unchanged history as up to date' {
        $script:historyBefore = @(New-FakeUpdateRow -PackageID 'a' -Status 'Installed')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status 'Installed')
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        $script:vendorRestartRequired | Should -BeFalse
    }

    It 'defers when SU Helper reports busy' {
        $lenovoSuspendBitLockerForBios = $false
        $script:updateExitCode = 2
        Invoke-LenovoUpdate
        $script:retryNeeded | Should -BeTrue
        $script:historyCalls | Should -Be 1
    }

    It 'defers without updating or suspending BitLocker when the scan reports busy' {
        $script:scanExitCode = 2
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        Invoke-LenovoUpdate
        $script:retryNeeded | Should -BeTrue
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly -ParameterFilter {
            $ArgumentList -notmatch 'scanonly'
        }
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'sets the restart flag for a package whose status needs a restart' {
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status 'Installed - Reboot required')
        Invoke-LenovoUpdate
        $script:vendorRestartRequired | Should -BeTrue
    }

    It 'throws listing the failed package and still sets the restart flag for the others' {
        $script:historyAfter = @(
            New-FakeUpdateRow -PackageID 'bad' -Status 'Failed'
            New-FakeUpdateRow -PackageID 'good' -Status 'Installed - Restart required'
        )
        { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*failed for: bad*'
        $script:vendorRestartRequired | Should -BeTrue
    }

    It 'suspends BitLocker once when a BIOS package is applicable' {
        $script:historyBefore = @()
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Installed - Reboot required')
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly -ParameterFilter {
            $RebootCount -eq 1
        }
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -eq '-autoupdate -scanonly'
        }
        $script:vendorRestartRequired | Should -BeTrue
    }

    It 'suspends nothing and runs no update with -WhatIf' {
        $script:historyBefore = @()
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Installed - Reboot required')
        Invoke-LenovoUpdate -WhatIf
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly -ParameterFilter {
            $ArgumentList -like '*-autoupdate -reboottype*'
        }
    }

    It 'does not suspend BitLocker when protection is not On' {
        $script:protectionStatus = 'Off'
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'does not suspend BitLocker when its status cannot be read' {
        Mock -CommandName 'Get-BitLockerVolume' -MockWith { throw 'no BitLocker' }
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        { Invoke-LenovoUpdate } | Should -Not -Throw
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'excludes BIOS packages and leaves BitLocker alone when the setting is off' {
        $lenovoSuspendBitLockerForBios = $false
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -eq '-autoupdate -reboottype 0,3,5 -noreboot -packagetype 0,1,2,4'
        }
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'uses LenovoUpdates when Lenovo_Updates does not exist' {
        $script:cimClasses = @('LenovoUpdates')
        Invoke-LenovoUpdate
        $script:instanceClassName | Should -Be 'LenovoUpdates'
    }

    It 'warns about packages left uninstalled without failing the run' {
        $script:historyBefore = @(New-FakeUpdateRow -PackageID 'skip' -Status 'Available')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'skip' -Status 'Available')
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        $script:vendorRestartRequired | Should -BeFalse
        Get-Content -LiteralPath $logPath -Raw | Should -Match "WARNING.*'Package skip' was not installed"
    }

    It 'copies Lenovo logs to the log folder with a computer name prefix' {
        New-Item -ItemType 'Directory' -Path (Join-Path -Path $lenovoLogSourcePath -ChildPath 'sub') -Force |
            Out-Null
        Set-Content -LiteralPath (Join-Path -Path $lenovoLogSourcePath -ChildPath 'sub\vantage.log') -Value 'x'
        Invoke-LenovoUpdate
        $copiedPath = Join-Path -Path $logFolderPath -ChildPath "$computerName-Lenovo-vantage.log"
        Test-Path -LiteralPath $copiedPath | Should -BeTrue
    }
}

Describe 'Get-LenovoUpdateHistory' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
    }

    It 'returns an empty array when no class exists' {
        Mock -CommandName 'Get-CimClass' -MockWith { throw 'Invalid namespace' }
        Mock -CommandName 'Get-CimInstance' -MockWith { }
        @(Get-LenovoUpdateHistory).Count | Should -Be 0
        Should -Invoke -CommandName 'Get-CimInstance' -Times 0 -Exactly
    }
}
