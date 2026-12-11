BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)

    function New-FakePendingUpdate {
        param([string]$PackageID, [string]$PackageType = 'Driver', [string]$RebootType = 'NoRebootRequired')
        [PSCustomObject]@{
            PackageID      = $PackageID
            PackageType    = $PackageType
            RebootType     = $RebootType
            Title          = "Package $PackageID"
            Version        = '1.0'
            ReadmeUrl      = ''
            DescriptorPath = ''
        }
    }

    function Write-TestTaskList {
        # Writes a UTF-16 UpdateTaskList.xml with the element names and their order of a real file.
        param(
            [string]$Path,
            [hashtable[]]$Package = @(),
            [string]$RootName = 'UpateTaskListInfo',
            [switch]$WithoutResult
        )
        $fieldName = 'PackageID', 'CoreqPackageID', 'PackageName', 'PackageDesc', 'PackageVersion',
        'CurrentInstalledVersion', 'PackageReleaseDate', 'PackageVendor', 'PackageType', 'PackageSeverity',
        'PackageRebootType', 'PackageSize', 'DiskSpaceRequired', 'PackageTips', 'ReadmeUrl', 'LicenseUrl',
        'Crc', 'PackageDescPath', 'category'
        $builder = [System.Text.StringBuilder]::new()
        [void]$builder.AppendLine('<?xml version="1.0" encoding="utf-16"?>')
        [void]$builder.AppendLine(
            "<$RootName xmlns:xsi=`"http://www.w3.org/2001/XMLSchema-instance`" Stage=`"idle`">"
        )
        if (-not $WithoutResult) {
            [void]$builder.AppendLine('  <CheckForUpdatesResult>')
            [void]$builder.AppendLine('    <Status>Success</Status>')
            [void]$builder.AppendLine('    <UpdateList>')
            foreach ($item in $Package) {
                [void]$builder.AppendLine('      <UpdateInformation>')
                foreach ($name in $fieldName) {
                    $value = ''
                    if ($item.ContainsKey($name)) { $value = [string]$item[$name] }
                    [void]$builder.AppendLine("        <$name>$value</$name>")
                }
                [void]$builder.AppendLine('      </UpdateInformation>')
            }
            [void]$builder.AppendLine('    </UpdateList>')
            [void]$builder.AppendLine('  </CheckForUpdatesResult>')
        }
        [void]$builder.AppendLine('  <CachedInstallPercent>0</CachedInstallPercent>')
        [void]$builder.AppendLine("</$RootName>")
        [System.IO.File]::WriteAllText($Path, $builder.ToString(), [System.Text.Encoding]::Unicode)
    }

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

Describe 'Get-LenovoPendingUpdate' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $lenovoSessionPath = (Resolve-Path -LiteralPath $testRootPath).ProviderPath
        $listPath = Join-Path -Path $lenovoSessionPath -ChildPath 'UpdateTaskList.xml'
    }

    It 'returns the applicable packages from UpdateTaskList.xml' {
        $packageList = @(
            @{
                PackageID = 'drv1'; PackageType = 'Driver'; PackageRebootType = 'NoRebootRequired'
                PackageDesc = 'Test driver'; PackageVersion = '2.0'
                ReadmeUrl = 'https://example.invalid/drv1.txt'; PackageDescPath = 'C:\Fake\drv1.xml'
            }
            @{
                PackageID = 'r0zuj32w'; PackageType = 'Bios'; PackageRebootType = 'RebootForced'
                PackageDesc = 'BIOS Update'; PackageVersion = '1.38'
                ReadmeUrl = 'https://example.invalid/bios.txt'; PackageDescPath = 'C:\Fake\bios.xml'
            }
        )
        Write-TestTaskList -Path $listPath -Package $packageList
        $result = @(Get-LenovoPendingUpdate)
        $result.Count | Should -Be 2
        $result[0].PackageID | Should -Be 'drv1'
        $result[0].PackageType | Should -Be 'Driver'
        $result[0].RebootType | Should -Be 'NoRebootRequired'
        $result[0].Title | Should -Be 'Test driver'
        $result[0].Version | Should -Be '2.0'
        $result[0].ReadmeUrl | Should -Be 'https://example.invalid/drv1.txt'
        $result[0].DescriptorPath | Should -Be 'C:\Fake\drv1.xml'
        $result[1].PackageID | Should -Be 'r0zuj32w'
        $result[1].PackageType | Should -Be 'Bios'
        $result[1].RebootType | Should -Be 'RebootForced'
        $result[1].Version | Should -Be '1.38'
    }

    It 'logs how many packages it read' {
        Write-TestTaskList -Path $listPath -Package @(@{ PackageID = 'a' }, @{ PackageID = 'b' })
        @(Get-LenovoPendingUpdate).Count | Should -Be 2
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*read 2 pending Lenovo package'
    }

    It 'returns nothing when the file does not exist' {
        $result = @(Get-LenovoPendingUpdate)
        $result.Count | Should -Be 0
    }

    It 'throws when the file is damaged' {
        $damagedText = '<UpateTaskListInfo><CheckForUpdatesResult>'
        [System.IO.File]::WriteAllText($listPath, $damagedText, [System.Text.Encoding]::Unicode)
        { Get-LenovoPendingUpdate } | Should -Throw
    }

    It 'throws when the root element has another name, so a changed format is not "nothing pending"' {
        Write-TestTaskList -Path $listPath -Package @(@{ PackageID = 'a' }) -RootName 'CheckForUpdatesResult'
        { Get-LenovoPendingUpdate } | Should -Throw -ExpectedMessage '*UpateTaskListInfo*'
    }

    It 'warns and returns nothing when the list has no CheckForUpdatesResult' {
        Write-TestTaskList -Path $listPath -WithoutResult
        @(Get-LenovoPendingUpdate).Count | Should -Be 0
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*no CheckForUpdatesResult'
    }

    It 'returns nothing without a warning when the list holds no package' {
        Write-TestTaskList -Path $listPath -Package @()
        @(Get-LenovoPendingUpdate).Count | Should -Be 0
        Get-Content -LiteralPath $logPath -Raw | Should -Not -Match 'WARNING'
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*read 0 pending Lenovo package'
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
        $script:pendingUpdates = @()

        Mock -CommandName 'Get-CimClass' -MockWith {
            if ($ClassName -notin $script:cimClasses) {
                throw 'Invalid namespace or class'
            }
        }
        Mock -CommandName 'Get-CimInstance' -MockWith {
            $script:instanceClassName = $ClassName
            $script:historyCalls++
            # Calls: after the scan, after the update.
            $afterCall = 2
            if ($script:historyCalls -ge $afterCall) { return $script:historyAfter }
            if ($null -ne $script:historyScan) { return $script:historyScan }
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
        Mock -CommandName 'Resume-BitLocker' -MockWith { }
        Mock -CommandName 'Get-LenovoSessionLogOffset' -MockWith { @{} }
        Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith { $true }
        Mock -CommandName 'Set-LenovoVantageConfiguration' -MockWith { }
        Mock -CommandName 'Write-LenovoVantageStatus' -MockWith { }
        Mock -CommandName 'Get-LenovoPendingUpdate' -MockWith { $script:pendingUpdates }
        Mock -CommandName 'Get-LenovoBiosPackage' -MockWith {
            [PSCustomObject]@{
                PackageID     = $Package.PackageID
                InstallerName = "$($Package.PackageID).exe"
                DownloadUri   = "https://download.lenovo.com/pccbbs/mobiles/$($Package.PackageID).exe"
                Sha256        = '0' * 64
            }
        }
        Mock -CommandName 'Install-LenovoBiosUpdate' -MockWith { }
    }

    It 'lets a throw from Get-LenovoPendingUpdate through before BitLocker or the update is touched' {
        Mock -CommandName 'Get-LenovoPendingUpdate' -MockWith { throw 'format changed' }
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*format changed*'
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly -ParameterFilter {
            $ArgumentList -notmatch 'scanonly'
        }
        Should -Invoke -CommandName 'Set-LenovoVantageConfiguration' -Times 1 -Exactly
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

    It 'scans even when BIOS updates are switched off' {
        $lenovoSuspendBitLockerForBios = $false
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -eq '-autoupdate -scanonly'
        }
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -like '*-packagetype 0,1,2,4'
        }
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'waits for the scan and switches the schedule off before and after the update' {
        $script:callOrder = [System.Collections.Generic.List[string]]::new()
        Mock -CommandName 'Invoke-NativeProcess' -MockWith {
            if ($ArgumentList -match 'scanonly') {
                $script:callOrder.Add('scan')
                return 0
            }
            $script:callOrder.Add('update')
            return 0
        }
        Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith {
            $script:callOrder.Add('wait')
            $true
        }
        Mock -CommandName 'Set-LenovoVantageConfiguration' -MockWith { $script:callOrder.Add('off') }
        Mock -CommandName 'Write-LenovoVantageStatus' -MockWith { $script:callOrder.Add('status') }
        Invoke-LenovoUpdate
        $script:callOrder -join ',' | Should -Be 'scan,wait,off,update,wait,off,status'
    }

    It 'defers without updating when the scan does not finish' {
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith { $false }
        Invoke-LenovoUpdate
        $script:retryNeeded | Should -BeTrue
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly -ParameterFilter {
            $ArgumentList -notmatch 'scanonly'
        }
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING'
    }

    It 'defers without reading results when the update does not finish' {
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        $script:waitCalls = 0
        Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith {
            $script:waitCalls++
            $script:waitCalls -eq 1
        }
        Invoke-LenovoUpdate
        $script:retryNeeded | Should -BeTrue
        $script:historyCalls | Should -Be 1
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
    }

    It 'switches the schedule off again after the session, also when the update fails: <Name>' -ForEach @(
        @{ Name = 'success'; Status = 'Installed'; Fails = $false }
        @{ Name = 'failure'; Status = 'Failed'; Fails = $true }
    ) {
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status $Status)
        if ($Fails) {
            { Invoke-LenovoUpdate } | Should -Throw
        }
        else {
            { Invoke-LenovoUpdate } | Should -Not -Throw
        }
        # Once before the update session and once after it.
        Should -Invoke -CommandName 'Set-LenovoVantageConfiguration' -Times 2 -Exactly
        Should -Invoke -CommandName 'Write-LenovoVantageStatus' -Times 1 -Exactly
    }

    It 'uses LenovoUpdates when Lenovo_Updates does not exist' {
        $script:cimClasses = @('LenovoUpdates')
        Invoke-LenovoUpdate
        $script:instanceClassName | Should -Be 'LenovoUpdates'
    }

    It 'logs old history rows of packages that the scan no longer offers as one INFO line' {
        # The rows and the list of the ThinkPad test. Lenovo had installed all three packages, but it did
        # not update their history rows.
        $script:pendingUpdates = @(
            New-FakePendingUpdate -PackageID 'r0zmu08w' -PackageType 'FirmWare' -RebootType 'RebootForced'
        )
        $script:historyScan = @(
            New-FakeUpdateRow -PackageID 'fwnva70' -Status 'NotInstalled'
            New-FakeUpdateRow -PackageID 'n1fupa7w_w10w11' -Status 'InstallFailed'
            New-FakeUpdateRow -PackageID 'nz4wi04w' -Status 'NotInstalled'
            New-FakeUpdateRow -PackageID 'r0zmu08w' -Status 'Applicable'
        )
        $script:historyAfter = $script:historyScan
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        $warningLines = @(Get-Content -LiteralPath $logPath | Where-Object { $_ -match '\[WARNING\]' })
        $warningLines.Count | Should -Be 1
        $warningLines[0] | Should -Match 'r0zmu08w.*forces a restart'
        Get-Content -LiteralPath $logPath -Raw | Should -Match (
            'INFO.*no longer offers.*fwnva70 \(NotInstalled\), n1fupa7w_w10w11 \(InstallFailed\), ' +
            'nz4wi04w \(NotInstalled\)'
        )
    }

    It 'warns about packages left uninstalled without failing the run' {
        $script:pendingUpdates = @(New-FakePendingUpdate -PackageID 'skip' -RebootType '')
        $script:historyBefore = @(New-FakeUpdateRow -PackageID 'skip' -Status 'Available')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'skip' -Status 'Available')
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        $script:vendorRestartRequired | Should -BeFalse
        Get-Content -LiteralPath $logPath -Raw |
            Should -Match "WARNING.*'Package skip' was not installed \(reason unknown\)"
    }

    It 'warns and retries when an installable package of type <_> is still Applicable' -ForEach @(
        'NoRebootRequired', 'RebootRequested', 'RebootDelayed'
    ) {
        $script:pendingUpdates = @(New-FakePendingUpdate -PackageID 'a' -RebootType $_)
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = $script:historyScan
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeTrue
        $expectedText = "WARNING.*Lenovo package a 'Package a' was not installed: it is still Applicable " +
            'after the update session; it is retried later'
        Get-Content -LiteralPath $logPath -Raw | Should -Match $expectedText
    }

    It 'does not retry a package whose reboot type SU Helper is not told to install' {
        $script:pendingUpdates = @(New-FakePendingUpdate -PackageID 'a' -RebootType 'RebootPowerOff')
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = $script:historyScan
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*was not installed.*skipped by design'
    }

    It 'does not retry a forced-restart package' {
        $script:pendingUpdates = @(
            New-FakePendingUpdate -PackageID 'a' -PackageType 'FirmWare' -RebootType 'RebootForced'
        )
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = $script:historyScan
        Invoke-LenovoUpdate
        $script:retryNeeded | Should -BeFalse
    }

    It 'does not retry a BIOS that is left out on purpose because BIOS updates are switched off' {
        $lenovoSuspendBitLockerForBios = $false
        $script:pendingUpdates = @(
            New-FakePendingUpdate -PackageID 'bios' -PackageType 'Bios' -RebootType 'RebootRequested'
        )
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Applicable' -Title 'BIOS 1.2')
        $script:historyAfter = $script:historyScan
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        Get-Content -LiteralPath $logPath -Raw |
            Should -Match 'WARNING.*was not installed.*BIOS updates are switched off'
    }

    It 'warns and retries when the history has no rows after the update' {
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = @()
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeTrue
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*no rows.*update session'
    }

    It 'does not warn about <_>' -ForEach @('AlreadyInstalled', 'NotApplicable') {
        $script:historyBefore = @(New-FakeUpdateRow -PackageID 'a' -Status $_)
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status $_)
        { Invoke-LenovoUpdate } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Not -Match 'was not installed'
    }

    It 'reports a restart when an installed package needs one' {
        $script:pendingUpdates = @(New-FakePendingUpdate -PackageID 'a' -RebootType 'RebootRequested')
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status 'InstallSuccess')
        Invoke-LenovoUpdate
        $script:vendorRestartRequired | Should -BeTrue
    }

    It 'reports no restart when an installed package needs none' {
        $script:pendingUpdates = @(New-FakePendingUpdate -PackageID 'a' -RebootType 'NoRebootRequired')
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status 'InstallSuccess')
        Invoke-LenovoUpdate
        $script:vendorRestartRequired | Should -BeFalse
    }

    It 'treats <_> as failed' -ForEach @(
        'InstallFailed', 'DownloadFailed', 'InstallTimeout', 'InstallerFileNotExist'
    ) {
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status $_)
        { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*failed for: a*'
    }

    It 'says why a forced-restart package was skipped' {
        $script:pendingUpdates = @(
            New-FakePendingUpdate -PackageID 'a' -PackageType 'FirmWare' -RebootType 'RebootForced'
        )
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'a' -Status 'Applicable')
        { Invoke-LenovoUpdate } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*was not installed.*forces a restart'
    }

    It 'does not suspend BitLocker for SU Helper when the pending BIOS forces a restart' {
        $script:pendingUpdates = @(
            New-FakePendingUpdate -PackageID 'bios' -PackageType 'Bios' -RebootType 'RebootForced'
        )
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Applicable' -Title 'BIOS 1.2')
        $script:historyAfter = $script:historyScan
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'does not suspend BitLocker for a BIOS that is <_>' -ForEach @('AlreadyInstalled', 'NotApplicable') {
        $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status $_ -Title 'BIOS 1.2')
        $script:historyAfter = $script:historyScan
        Invoke-LenovoUpdate
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'leaves the log files of Lenovo in their own folder' {
        $componentPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoVantageService'
        New-Item -ItemType 'Directory' -Path $componentPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path -Path $componentPath -ChildPath 'vantage.log') -Value 'x'
        Invoke-LenovoUpdate
        @(Get-ChildItem -LiteralPath $logFolderPath -File).Name | Should -Be 'test.log'
    }

    Context 'forced-restart BIOS' {
        BeforeEach {
            $script:pendingUpdates = @(
                New-FakePendingUpdate -PackageID 'r0zuj32w' -PackageType 'Bios' -RebootType 'RebootForced'
            )
            $script:historyScan = @(
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            $script:historyAfter = $script:historyScan
        }

        It 'stages a forced-restart BIOS after the other updates' {
            $script:callOrder = [System.Collections.Generic.List[string]]::new()
            Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith {
                $script:callOrder.Add('wait')
                $true
            }
            Mock -CommandName 'Install-LenovoBiosUpdate' -MockWith { $script:callOrder.Add('stage') }
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 1 -Exactly -ParameterFilter {
                $Package.PackageID -eq 'r0zuj32w'
            }
            $script:callOrder -join ',' | Should -Be 'wait,wait,stage'
        }

        It 'installs the other updates and reports the error when the BIOS descriptor cannot be read' {
            Mock -CommandName 'Get-LenovoBiosPackage' -MockWith { throw 'descriptor is broken' }
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*descriptor is broken*'
            Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
                $ArgumentList -eq '-autoupdate -reboottype 0,3,5 -noreboot'
            }
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 0 -Exactly
            $log = Get-Content -LiteralPath $logPath -Raw
            $log | Should -Match 'WARNING.*r0zuj32w.*descriptor is broken'
            $log | Should -Not -Match 'was not installed'
        }

        It 'stages nothing when the BIOS does not use winuptp' {
            Mock -CommandName 'Get-LenovoBiosPackage' -MockWith { }
            { Invoke-LenovoUpdate } | Should -Not -Throw
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 0 -Exactly
        }

        It 'stages the BIOS even when a driver failed' {
            $script:historyScan = @(
                New-FakeUpdateRow -PackageID 'bad' -Status 'Available'
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            $script:historyAfter = @(
                New-FakeUpdateRow -PackageID 'bad' -Status 'Failed'
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*failed for: bad*'
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 1 -Exactly
        }

        It 'does not stage a BIOS when <Name>' -ForEach @(
            @{ Name = 'SU Helper is busy'; Busy = $true }
            @{ Name = 'the update does not finish'; Busy = $false }
        ) {
            if ($Busy) {
                $script:updateExitCode = 2
            }
            else {
                $script:waitCalls = 0
                Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith {
                    $script:waitCalls++
                    $script:waitCalls -lt 2
                }
            }
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 0 -Exactly
        }

        It 'does not stage a BIOS when BIOS updates are switched off' {
            $lenovoSuspendBitLockerForBios = $false
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 0 -Exactly
        }

        It 'leaves other forced-restart firmware alone' {
            $script:pendingUpdates = @(
                New-FakePendingUpdate -PackageID 'r0zuj32w' -PackageType 'FirmWare' -RebootType 'RebootForced'
            )
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 0 -Exactly
        }

        It 'does not say a staged BIOS was not installed' {
            Invoke-LenovoUpdate
            Get-Content -LiteralPath $logPath -Raw | Should -Not -Match 'was not installed'
        }

        It 'does not stage a BIOS that is <_>' -ForEach @('AlreadyInstalled', 'InstallSuccess', 'NotApplicable') {
            $script:historyScan = @(
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status $_ -Title 'BIOS 1.3'
            )
            $script:historyAfter = $script:historyScan
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 0 -Exactly
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*r0zuj32w.*not staged'
        }

        It 'stages a BIOS that has no history row' {
            $script:historyScan = @()
            $script:historyAfter = @()
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 1 -Exactly
        }

        It 'reports a staging error together with the failed packages' {
            $script:historyScan = @(
                New-FakeUpdateRow -PackageID 'bad' -Status 'Available'
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            $script:historyAfter = @(
                New-FakeUpdateRow -PackageID 'bad' -Status 'Failed'
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            Mock -CommandName 'Install-LenovoBiosUpdate' -MockWith { throw 'staging broke' }
            $thrown = $null
            try { Invoke-LenovoUpdate } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Match 'staging broke'
            $thrown | Should -Match 'Lenovo update failed for: bad'
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*staging broke'
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'throws the staging error alone when no driver failed' {
            Mock -CommandName 'Install-LenovoBiosUpdate' -MockWith { throw 'staging broke' }
            $thrown = $null
            try { Invoke-LenovoUpdate } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Match 'staging broke'
            $thrown | Should -Not -Match 'failed for'
        }

        It 'keeps BitLocker suspended when a BIOS is staged after another BIOS row failed' {
            $script:historyScan = @(
                New-FakeUpdateRow -PackageID 'other' -Status 'Available' -Title 'BIOS 1.2'
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            $script:historyAfter = @(
                New-FakeUpdateRow -PackageID 'other' -Status 'Failed' -Title 'BIOS 1.2'
                New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS 1.3'
            )
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*failed for: other*'
            Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
            Should -Invoke -CommandName 'Install-LenovoBiosUpdate' -Times 1 -Exactly
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }
    }

    Context 'BitLocker resume when no BIOS update is staged' {
        BeforeEach {
            $script:historyBefore = @()
            $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
        }

        It 'resumes BitLocker once when SU Helper is busy after the suspend' {
            $script:updateExitCode = 2
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 1 -Exactly
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*BitLocker.*resumed.*no BIOS update'
        }

        It 'stays suspended when the BIOS row is unchanged, because the session may still be running' {
            $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Available' -Title 'BIOS 1.2')
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*BitLocker stays suspended'
        }

        It 'stays suspended when an unchanged failed BIOS row was already failing before this run' {
            $script:historyScan = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Failed' -Title 'BIOS 1.2')
            $script:historyAfter = $script:historyScan
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'resumes BitLocker when the BIOS row changes to a failed status' {
            $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Failed' -Title 'BIOS 1.2')
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*failed for: bios*'
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 1 -Exactly
        }

        It 'stays suspended when the BIOS row changes to installed' {
            $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Installed' -Title 'BIOS 1.2')
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'stays suspended when the BIOS row changes to a restart status' {
            $script:historyAfter = @(
                New-FakeUpdateRow -PackageID 'bios' -Status 'Installed - Reboot required' -Title 'BIOS 1.2'
            )
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'resumes BitLocker and still throws when SU Helper rejects its parameters' {
            $script:updateExitCode = 1
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*parameter error*'
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 1 -Exactly
        }

        It 'logs a warning and keeps the original error when Resume-BitLocker fails' {
            $script:updateExitCode = 1
            Mock -CommandName 'Resume-BitLocker' -MockWith { throw 'resume failed' }
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*parameter error*'
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*resume failed'
        }

        It 'stays suspended and still throws when the update outcome is unknown' {
            Mock -CommandName 'Invoke-NativeProcess' -MockWith {
                if ($ArgumentList -match 'scanonly') { return 0 }
                throw 'SU Helper exited with code 3'
            }
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*SU Helper exited with code 3*'
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*BitLocker stays suspended'
        }

        It 'stays suspended when the history cannot be read after the update' {
            Mock -CommandName 'Get-CimInstance' -MockWith {
                $script:historyCalls++
                if ($script:historyCalls -ge 2) { throw 'WMI read failed' }
                return $script:historyScan
            }
            { Invoke-LenovoUpdate } | Should -Throw -ExpectedMessage '*WMI read failed*'
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'stays suspended when the BIOS row is missing after the update' {
            $script:historyAfter = @()
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'stays suspended when the BIOS row changes to an unrecognized status' {
            $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bios' -Status 'Downloading' -Title 'BIOS 1.2')
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'never resumes BitLocker when it was not suspended' {
            $script:protectionStatus = 'Off'
            $script:updateExitCode = 2
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        }

        It 'treats a Not Installed BIOS row as pending' {
            $script:historyScan = @(
                New-FakeUpdateRow -PackageID 'bios' -Status 'Not Installed' -Title 'BIOS 1.2'
            )
            $script:historyAfter = $script:historyScan
            Invoke-LenovoUpdate
            Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
        }
    }

    It 'warns that a repeated failure is still failing without throwing' {
        $script:pendingUpdates = @(New-FakePendingUpdate -PackageID 'bad')
        $script:historyBefore = @(New-FakeUpdateRow -PackageID 'bad' -Status 'Failed')
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bad' -Status 'Failed')
        { Invoke-LenovoUpdate } | Should -Not -Throw
        $script:retryNeeded | Should -BeFalse
        $log = Get-Content -LiteralPath $logPath -Raw
        $log | Should -Match "WARNING.*'Package bad' is still failing since an earlier run \(Status: Failed\)"
        $log | Should -Not -Match 'was not installed'
    }

    It 'logs a changed failed row as a WARNING' {
        $script:historyAfter = @(New-FakeUpdateRow -PackageID 'bad' -Status 'Failed')
        { Invoke-LenovoUpdate } | Should -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match "WARNING.*Lenovo package bad 'Package bad'.*Failed"
    }

}

Describe 'Invoke-LenovoUpdate with the real list and descriptor files' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $testRootPath = (Resolve-Path -LiteralPath $testRootPath).ProviderPath
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $logFolderPath = $testRootPath
        $lenovoLogSourcePath = Join-Path -Path $testRootPath -ChildPath 'VantageLogs'
        $lenovoSessionPath = Join-Path -Path $testRootPath -ChildPath 'session'
        $lenovoBiosFolderPath = Join-Path -Path $testRootPath -ChildPath 'LenovoBios'
        $lenovoBiosMarkerPath = Join-Path -Path $testRootPath -ChildPath 'LenovoBiosStaged.json'
        $suHelperPath = 'C:\Fake\suhelper.exe'
        $script:retryNeeded = $false
        $script:vendorRestartRequired = $false
        $script:historyCalls = 0
        $script:waitCalls = 0

        $script:biosFilesPath = Join-Path -Path $lenovoSessionPath -ChildPath 'Repository\r0zuj32w'
        New-Item -ItemType 'Directory' -Path $script:biosFilesPath -Force | Out-Null
        $descriptorPath = Join-Path -Path $script:biosFilesPath -ChildPath 'r0zuj32w_2_.xml'
        Write-TestBiosDescriptor -Path $descriptorPath
        $listPath = Join-Path -Path $lenovoSessionPath -ChildPath 'UpdateTaskList.xml'
        $packageList = @(
            @{ PackageID = 'drv1'; PackageType = 'Driver'; PackageRebootType = 'RebootRequested' }
            @{
                PackageID = 'r0zuj32w'; PackageType = 'Bios'; PackageRebootType = 'RebootForced'
                PackageDesc = 'BIOS Update Utility - 10/11'; PackageVersion = '1.38'
                ReadmeUrl = 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.html'
                PackageDescPath = $descriptorPath
            }
        )
        Write-TestTaskList -Path $listPath -Package $packageList

        Mock -CommandName 'Get-CimClass' -MockWith { }
        Mock -CommandName 'Get-CimInstance' -MockWith {
            $script:historyCalls++
            $driverStatus = if ($script:historyCalls -eq 1) { 'Applicable' } else { 'InstallSuccess' }
            New-FakeUpdateRow -PackageID 'drv1' -Status $driverStatus
            New-FakeUpdateRow -PackageID 'r0zuj32w' -Status 'Applicable' -Title 'BIOS Update Utility - 10/11'
        }
        Mock -CommandName 'Get-LenovoSessionLogOffset' -MockWith { @{} }
        # As on a real ThinkPad: the update session deletes the files of each package that it does not install.
        Mock -CommandName 'Wait-LenovoUpdateSession' -MockWith {
            $script:waitCalls++
            if ($script:waitCalls -eq 2) {
                Remove-Item -LiteralPath $script:biosFilesPath -Recurse -Force
            }
            $true
        }
        Mock -CommandName 'Set-LenovoVantageConfiguration' -MockWith { }
        Mock -CommandName 'Write-LenovoVantageStatus' -MockWith { }
        Mock -CommandName 'Invoke-WebRequest' -MockWith {
            [System.IO.File]::WriteAllText($OutFile, $testInstallerText)
        }
        Mock -CommandName 'Invoke-NativeProcess' -MockWith {
            if ($ArgumentList -match '/DIR="([^"]+)"') {
                New-Item -ItemType 'Directory' -Path $Matches[1] -Force | Out-Null
                [System.IO.File]::WriteAllText((Join-Path -Path $Matches[1] -ChildPath 'winuptp.exe'), 'x')
            }
            return 0
        }
        Mock -CommandName 'Test-InstallerSignature' -MockWith { }
        Mock -CommandName 'Test-BiosUpdatePower' -MockWith { $true }
        Mock -CommandName 'Get-BitLockerVolume' -MockWith { [PSCustomObject]@{ ProtectionStatus = 'On' } }
        Mock -CommandName 'Suspend-BitLocker' -MockWith { }
        Mock -CommandName 'Resume-BitLocker' -MockWith { }
    }

    It 'stages the BIOS although the update session has deleted its descriptor' {
        { Invoke-LenovoUpdate } | Should -Not -Throw
        Test-Path -LiteralPath $script:biosFilesPath | Should -BeFalse
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe' -and $ArgumentList -ceq '-s'
        }
        (Get-Content -LiteralPath $lenovoBiosMarkerPath -Raw | ConvertFrom-Json).PackageID |
            Should -Be 'r0zuj32w'
        $script:vendorRestartRequired | Should -BeTrue
        $script:retryNeeded | Should -BeFalse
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
