BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Get-LenovoBiosPackage' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $testRootPath = (Resolve-Path -LiteralPath $testRootPath).ProviderPath
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $lenovoSessionPath = Join-Path -Path $testRootPath -ChildPath 'session'
        $biosFilesPath = Join-Path -Path $lenovoSessionPath -ChildPath 'Repository\r0zuj32w'
        New-Item -ItemType 'Directory' -Path $biosFilesPath -Force | Out-Null
        $descriptorPath = Join-Path -Path $biosFilesPath -ChildPath 'r0zuj32w_2_.xml'
        Write-TestBiosDescriptor -Path $descriptorPath
        $pendingUpdate = [PSCustomObject]@{
            PackageID      = 'r0zuj32w'
            PackageType    = 'Bios'
            RebootType     = 'RebootForced'
            Title          = 'BIOS Update Utility - 10/11'
            Version        = '1.38'
            ReadmeUrl      = 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.html'
            DescriptorPath = $descriptorPath
        }
    }

    It 'returns what is needed to download and check the installer' {
        $result = Get-LenovoBiosPackage -Package $pendingUpdate
        $result.PackageID | Should -Be 'r0zuj32w'
        $result.InstallerName | Should -Be 'r0zuj32w.exe'
        $result.DownloadUri | Should -Be 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.exe'
        $result.Sha256 | Should -Be '6E2441D83AD341123021D5DE97229586375E4FA668197AB56ECB14BE2FC77680'
    }

    It 'returns nothing for a BIOS that does not use winuptp' {
        Write-TestBiosDescriptor -Path $descriptorPath -Cmdline 'Flash.cmd /quiet'
        Get-LenovoBiosPackage -Package $pendingUpdate | Should -BeNullOrEmpty
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*does not use winuptp'
    }

    It 'throws when the descriptor has been deleted' {
        Remove-Item -LiteralPath $descriptorPath
        { Get-LenovoBiosPackage -Package $pendingUpdate } | Should -Throw -ExpectedMessage '*r0zuj32w_2_.xml*'
    }

    It 'refuses a descriptor outside the session folder: <Name>' -ForEach @(
        @{ Name = 'another folder'; Path = 'C:\Windows\Temp\evil.xml' }
        @{ Name = 'a path with ..'; Path = '<session>\..\evil.xml' }
        @{ Name = 'a UNC path'; Path = '\\fileserver\share\evil.xml' }
    ) {
        $pendingUpdate.DescriptorPath = $Path.Replace('<session>', $lenovoSessionPath)
        { Get-LenovoBiosPackage -Package $pendingUpdate } |
            Should -Throw -ExpectedMessage '*not in the session*'
    }

    It 'refuses a descriptor for another package' {
        Write-TestBiosDescriptor -Path $descriptorPath -PackageId 'other'
        { Get-LenovoBiosPackage -Package $pendingUpdate } |
            Should -Throw -ExpectedMessage '*does not describe that package*'
    }

    It 'refuses an installer name with a path in it' {
        Write-TestBiosDescriptor -Path $descriptorPath -InstallerName '..\evil.exe'
        { Get-LenovoBiosPackage -Package $pendingUpdate } |
            Should -Throw -ExpectedMessage '*not a plain .exe file name*'
    }

    It 'refuses a download outside download.lenovo.com' {
        $pendingUpdate.ReadmeUrl = 'https://example.com/r0zuj32w.html'
        { Get-LenovoBiosPackage -Package $pendingUpdate } | Should -Throw -ExpectedMessage '*points outside*'
    }
}

Describe 'Get-LenovoProxyUri' {
    BeforeEach {
        $lenovoLogSourcePath = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString())
        $addinFolderPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
        New-Item -ItemType 'Directory' -Path $addinFolderPath -Force | Out-Null
        $olderLogPath = Join-Path -Path $addinFolderPath -ChildPath (
            'LenovoSystemUpdateAddin_20261210-090000-001.log'
        )
        $newerLogPath = Join-Path -Path $addinFolderPath -ChildPath (
            'LenovoSystemUpdateAddin_20261211-152612-001.log'
        )
        $linePrefix = '2026-12-11 15.26.24.556:[tid:9] Info [ConnectionSettings.GetConnectionForURL]: '
    }

    It 'returns the proxy that the add-in used last' {
        Set-Content -LiteralPath $newerLogPath -Value @(
            "${linePrefix}Proxy connection found:http://first.example.com:8080/"
            "${linePrefix}Proxy connection found:http://last.example.com:8080/"
            "${linePrefix}Creating a new Connection Settings Bean instance to Host: download.lenovo.com"
        )
        Set-Content -LiteralPath $olderLogPath -Value (
            "${linePrefix}Proxy connection found:http://old.example.com:3128/"
        )
        Get-LenovoProxyUri | Should -Be 'http://last.example.com:8080/'
    }

    It 'reads a log that the add-in still has open' {
        $stream = [System.IO.FileStream]::new(
            $newerLogPath,
            [System.IO.FileMode]::Create,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            $lineBytes = [System.Text.Encoding]::UTF8.GetBytes(
                "${linePrefix}Proxy connection found:http://open.example.com:8080/`r`n"
            )
            $stream.Write($lineBytes, 0, $lineBytes.Length)
            $stream.Flush()
            Get-LenovoProxyUri | Should -Be 'http://open.example.com:8080/'
        }
        finally {
            $stream.Dispose()
        }
    }

    It 'returns nothing when the add-in used no proxy' {
        Set-Content -LiteralPath $newerLogPath -Value "${linePrefix}Direct connection found"
        Get-LenovoProxyUri | Should -BeNullOrEmpty
    }

    It 'returns nothing when there is no add-in log' {
        Remove-Item -LiteralPath $addinFolderPath -Recurse
        Get-LenovoProxyUri | Should -BeNullOrEmpty
    }
}

Describe 'Suspend-SystemDriveBitLocker' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $script:protectionStatus = 'On'
        Mock -CommandName 'Get-BitLockerVolume' -MockWith {
            [PSCustomObject]@{ ProtectionStatus = $script:protectionStatus }
        }
        Mock -CommandName 'Suspend-BitLocker' -MockWith { }
    }

    It 'returns true after it suspends BitLocker for one restart' {
        Suspend-SystemDriveBitLocker | Should -BeTrue
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly -ParameterFilter {
            $RebootCount -eq 1
        }
    }

    It 'returns false when BitLocker is not on' {
        $script:protectionStatus = 'Off'
        Suspend-SystemDriveBitLocker | Should -BeFalse
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    It 'returns false when the status cannot be read' {
        Mock -CommandName 'Get-BitLockerVolume' -MockWith { throw 'no BitLocker' }
        Suspend-SystemDriveBitLocker | Should -BeFalse
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }
}

Describe 'Install-LenovoBiosUpdate' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $testRootPath = (Resolve-Path -LiteralPath $testRootPath).ProviderPath
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $logFolderPath = $testRootPath
        $computerName = 'TESTPC'
        $permanentFolderPath = $testRootPath
        $lenovoBiosFolderPath = Join-Path -Path $testRootPath -ChildPath 'LenovoBios'
        $lenovoBiosMarkerPath = Join-Path -Path $testRootPath -ChildPath 'LenovoBiosStaged.json'
        $lenovoLogSourcePath = Join-Path -Path $testRootPath -ChildPath 'VantageLogs'
        $script:retryNeeded = $false
        $script:vendorRestartRequired = $false
        $script:winuptpExitCode = 0
        $script:winuptpThrows = $false
        $script:lastBoot = [datetime]::Now.AddDays(-1)
        $script:powerReady = $true
        $script:downloadFails = $false
        $script:directDownloadFails = $false
        $script:winuptpLogLines = @('Flash update finished.')
        $script:lockWinuptpLog = $false
        $script:callOrder = [System.Collections.Generic.List[string]]::new()

        Mock -CommandName 'Invoke-WebRequest' -MockWith {
            if ($script:downloadFails) { throw 'download failed' }
            if ($script:directDownloadFails -and -not $Proxy) { throw 'no route to the server' }
            [System.IO.File]::WriteAllText($OutFile, $testInstallerText)
        }
        Mock -CommandName 'Invoke-NativeProcess' -MockWith {
            if ($FilePath -like '*winuptp.exe') {
                $script:callOrder.Add('winuptp')
                $script:markerExistedAtFlash = Test-Path -LiteralPath $lenovoBiosMarkerPath
                if ($script:winuptpThrows) { throw 'winuptp timed out' }
                return $script:winuptpExitCode
            }
            $script:callOrder.Add('extract')
            $null = $ArgumentList -match '/DIR="([^"]+)"'
            New-Item -ItemType 'Directory' -Path $Matches[1] -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path -Path $Matches[1] -ChildPath 'winuptp.exe'), 'x')
            $winuptpLogPath = Join-Path -Path $Matches[1] -ChildPath 'WINUPTP.log'
            [System.IO.File]::WriteAllLines($winuptpLogPath, [string[]]$script:winuptpLogLines)
            if ($script:lockWinuptpLog) {
                $script:winuptpLogLock = [System.IO.File]::Open($winuptpLogPath, 'Open', 'Read', 'None')
            }
            return 0
        }
        Mock -CommandName 'Test-InstallerSignature' -MockWith { }
        Mock -CommandName 'Test-BiosUpdatePower' -MockWith { $script:powerReady }
        Mock -CommandName 'Get-CimInstance' -MockWith {
            [PSCustomObject]@{ LastBootUpTime = $script:lastBoot }
        }
        Mock -CommandName 'Get-BitLockerVolume' -MockWith { [PSCustomObject]@{ ProtectionStatus = 'On' } }
        Mock -CommandName 'Suspend-BitLocker' -MockWith { $script:callOrder.Add('suspend') }
        Mock -CommandName 'Resume-BitLocker' -MockWith { }
        $package = [PSCustomObject]@{
            PackageID     = 'r0zuj32w'
            InstallerName = 'r0zuj32w.exe'
            DownloadUri   = 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.exe'
            Sha256        = $testInstallerHash
        }
    }

    It 'downloads from Lenovo, checks and stages the BIOS' {
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.exe' -and $UseBasicParsing
        }
        Should -Invoke -CommandName 'Test-InstallerSignature' -Times 2 -Exactly -ParameterFilter {
            $SignerPattern -eq 'Lenovo'
        }
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe' -and $ArgumentList -ceq '-s' -and $TimeoutMinutes -eq 60 -and
            $WorkingDirectory -eq (Join-Path -Path $lenovoBiosFolderPath -ChildPath 'Extracted')
        }
        (Get-Content -LiteralPath $lenovoBiosMarkerPath -Raw | ConvertFrom-Json).PackageID |
            Should -Be 'r0zuj32w'
    }

    It 'writes the end of WINUPTP.log to the log and makes no copy of the file' {
        $lenovoBiosLogLineCount = 3
        $script:winuptpLogLines = 'step 1', 'step 2', '', 'step 3', ' ', 'step 4', ''
        Install-LenovoBiosUpdate -Package $package
        $winuptpLines = @(Get-Content -LiteralPath $logPath | Where-Object { $_ -match 'WINUPTP\.log: ' })
        $winuptpLines.Count | Should -Be 3
        $winuptpLines[0] | Should -Match '\[INFO\] WINUPTP\.log: step 2$'
        $winuptpLines[2] | Should -Match '\[INFO\] WINUPTP\.log: step 4$'
        @(Get-ChildItem -LiteralPath $logFolderPath -Filter '*.log' -File).Name | Should -Be 'test.log'
    }

    It 'stages the BIOS and warns when WINUPTP.log cannot be read' {
        $script:lockWinuptpLog = $true
        try {
            { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        }
        finally {
            $script:winuptpLogLock.Dispose()
        }
        $script:vendorRestartRequired | Should -BeTrue
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*WINUPTP\.log could not be read'
    }

    It 'gives every download attempt a time limit' {
        # Without one, Windows PowerShell 5.1 waits forever for a server that accepts but never answers.
        $script:directDownloadFails = $true
        Mock -CommandName 'Get-LenovoProxyUri' -MockWith { 'http://proxy.example:8080/' }
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 2 -Exactly
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 2 -Exactly -ParameterFilter {
            $TimeoutSec -eq 120
        }
    }

    It 'never passes -r to winuptp' {
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe' -and $ArgumentList -match '-r'
        }
    }

    It 'allows every exit code that winuptp documents' {
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe' -and
            (Compare-Object -ReferenceObject $AllowedExitCodes -DifferenceObject @(
                0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 3010)) -eq $null
        }
    }

    It 'suspends BitLocker for one restart before it stages the BIOS' {
        Install-LenovoBiosUpdate -Package $package
        $script:callOrder -join ',' | Should -Be 'extract,suspend,winuptp'
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly -ParameterFilter {
            $RebootCount -eq 1
        }
    }

    It 'treats exit code <_> as staged' -ForEach @(0, 14, 3010) {
        $script:winuptpExitCode = $_
        Install-LenovoBiosUpdate -Package $package
        $script:vendorRestartRequired | Should -BeTrue
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeTrue
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'Restart, not Shut down'
    }

    It 'treats exit code <_> as unconfirmed' -ForEach @(1, 2) {
        $script:winuptpExitCode = $_
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*unconfirmed.*WINUPTP.log'
        $script:vendorRestartRequired | Should -BeTrue
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeTrue
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
    }

    It 'defers on exit code 13' {
        $script:winuptpExitCode = 13
        Install-LenovoBiosUpdate -Package $package
        $script:vendorRestartRequired | Should -BeTrue
        $script:retryNeeded | Should -BeTrue
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 1 -Exactly
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeFalse
    }

    It 'fails and resumes BitLocker on exit code 8' {
        $script:winuptpExitCode = 8
        { Install-LenovoBiosUpdate -Package $package } |
            Should -Throw -ExpectedMessage '*r0zuj32w failed with exit code 8*'
        $script:vendorRestartRequired | Should -BeFalse
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 1 -Exactly
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeFalse
    }

    It 'keeps the original error when Resume-BitLocker fails' {
        $script:winuptpExitCode = 8
        Mock -CommandName 'Resume-BitLocker' -MockWith { throw 'resume failed' }
        { Install-LenovoBiosUpdate -Package $package } |
            Should -Throw -ExpectedMessage '*failed with exit code 8*'
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*resume failed'
    }

    It 'keeps BitLocker suspended when the outcome is unknown' {
        $script:winuptpThrows = $true
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw -ExpectedMessage '*winuptp timed out*'
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*BitLocker stays suspended'
    }

    It 'writes the marker before winuptp is started' {
        Install-LenovoBiosUpdate -Package $package
        $script:markerExistedAtFlash | Should -BeTrue
    }

    It 'keeps the marker, asks for a restart and does not flash twice after a timeout' {
        $script:winuptpThrows = $true
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw -ExpectedMessage '*winuptp timed out*'
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeTrue
        $script:vendorRestartRequired | Should -BeTrue
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
    }

    It 'keeps the marker, asks for a restart and does not flash twice after an unknown exit code' {
        $script:winuptpExitCode = 99
        { Install-LenovoBiosUpdate -Package $package } |
            Should -Throw -ExpectedMessage '*unexpected exit code 99*'
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeTrue
        $script:vendorRestartRequired | Should -BeTrue
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
    }

    It 'does not start winuptp when the marker cannot be written, and resumes BitLocker' {
        Mock -CommandName 'Set-Content' -MockWith { throw 'disk full' } -ParameterFilter {
            $LiteralPath -eq $lenovoBiosMarkerPath
        }
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw -ExpectedMessage '*disk full*'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 1 -Exactly
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeFalse
    }

    It 'does not flash another BIOS before the computer has restarted, and says which one waits' {
        [PSCustomObject]@{ PackageID = 'other1'; StagedAt = [datetime]::UtcNow.ToString('o') } |
            ConvertTo-Json | Set-Content -LiteralPath $lenovoBiosMarkerPath
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        $script:vendorRestartRequired | Should -BeTrue
        $script:retryNeeded | Should -BeFalse
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*other1.*already staged'
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeTrue
    }

    It 'suspends BitLocker again when a BIOS is already staged' {
        [PSCustomObject]@{ PackageID = 'r0zuj32w'; StagedAt = [datetime]::UtcNow.ToString('o') } |
            ConvertTo-Json | Set-Content -LiteralPath $lenovoBiosMarkerPath
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly -ParameterFilter {
            $RebootCount -eq 1
        }
        Should -Invoke -CommandName 'Resume-BitLocker' -Times 0 -Exactly
    }

    It 'treats a marker that cannot be parsed as a staged BIOS when it is newer than the last boot' {
        Set-Content -LiteralPath $lenovoBiosMarkerPath -Value 'not json {'
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*marker could not be read'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 1 -Exactly
        $script:vendorRestartRequired | Should -BeTrue
        Test-Path -LiteralPath $lenovoBiosMarkerPath | Should -BeTrue
    }

    It 'does not flash again before the computer has restarted' {
        $stagedAt = [datetime]::UtcNow.ToString('o')
        [PSCustomObject]@{ PackageID = 'r0zuj32w'; StagedAt = $stagedAt } |
            ConvertTo-Json | Set-Content -LiteralPath $lenovoBiosMarkerPath
        Install-LenovoBiosUpdate -Package $package
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        $script:vendorRestartRequired | Should -BeTrue
        $script:retryNeeded | Should -BeFalse
    }

    It 'tries again when a staged BIOS did not take effect' {
        $stagedAt = [datetime]::UtcNow.AddDays(-2).ToString('o')
        [PSCustomObject]@{ PackageID = 'r0zuj32w'; StagedAt = $stagedAt } |
            ConvertTo-Json | Set-Content -LiteralPath $lenovoBiosMarkerPath
        Install-LenovoBiosUpdate -Package $package
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*did not take effect'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
    }

    It 'deletes a marker that cannot be parsed and is older than the last boot, and goes on' {
        Set-Content -LiteralPath $lenovoBiosMarkerPath -Value 'not json {'
        (Get-Item -LiteralPath $lenovoBiosMarkerPath).LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-2)
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*marker could not be read'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
    }

    It 'deletes the marker of another BIOS that is older than the last boot and stages this one' {
        [PSCustomObject]@{ PackageID = 'other1'; StagedAt = [datetime]::UtcNow.AddDays(-2).ToString('o') } |
            ConvertTo-Json | Set-Content -LiteralPath $lenovoBiosMarkerPath
        Install-LenovoBiosUpdate -Package $package
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'INFO.*other1.*deleted'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
        (Get-Content -LiteralPath $lenovoBiosMarkerPath -Raw | ConvertFrom-Json).PackageID |
            Should -Be 'r0zuj32w'
    }

    It 'defers when the power is not connected any more' {
        $script:powerReady = $false
        Install-LenovoBiosUpdate -Package $package
        $script:retryNeeded | Should -BeTrue
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
    }

    It 'defers when the download fails' {
        $script:downloadFails = $true
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*could not be downloaded'
        $script:retryNeeded | Should -BeTrue
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }

    Context 'when Lenovo used a proxy for the scan' {
        BeforeEach {
            $addinFolderPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
            New-Item -ItemType 'Directory' -Path $addinFolderPath -Force | Out-Null
            $addinLogPath = Join-Path -Path $addinFolderPath -ChildPath 'LenovoSystemUpdateAddin_a.log'
            Set-Content -LiteralPath $addinLogPath -Value (
                '2026-12-11 15.26.24.556:[tid:9] Info [ConnectionSettings.GetConnectionForURL]: ' +
                'Proxy connection found:http://proxy.example.com:8080/'
            )
        }

        It 'stages the BIOS through that proxy when the first download fails' {
            $script:directDownloadFails = $true
            Install-LenovoBiosUpdate -Package $package
            Should -Invoke -CommandName 'Invoke-WebRequest' -Times 1 -Exactly -ParameterFilter {
                $Proxy -eq 'http://proxy.example.com:8080/' -and
                $Uri -eq 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.exe'
            }
            Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
                $FilePath -like '*winuptp.exe'
            }
            $script:retryNeeded | Should -BeFalse
            Get-Content -LiteralPath $logPath -Raw |
                Should -Match 'no route to the server.*http://proxy\.example\.com:8080/'
        }

        It 'does not use that proxy when the first download works' {
            Install-LenovoBiosUpdate -Package $package
            Should -Invoke -CommandName 'Invoke-WebRequest' -Times 1 -Exactly
            Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly -ParameterFilter { $Proxy }
        }

        It 'defers when the download fails through that proxy too' {
            $script:downloadFails = $true
            { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
            Should -Invoke -CommandName 'Invoke-WebRequest' -Times 2 -Exactly
            $script:retryNeeded | Should -BeTrue
            Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*could not be downloaded'
        }
    }

    It 'accepts a SHA-256 in lower case' {
        $package.Sha256 = $testInstallerHash.ToLowerInvariant()
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
    }

    It 'refuses a download with the wrong hash' {
        $package.Sha256 = '0' * 64
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw -ExpectedMessage '*SHA-256*'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }

    It 'refuses an installer without a valid Lenovo signature' {
        Mock -CommandName 'Test-InstallerSignature' -MockWith { throw 'signature check failed' }
        { Install-LenovoBiosUpdate -Package $package } |
            Should -Throw -ExpectedMessage '*signature check failed*'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }

    It 'stages the BIOS and warns when only winuptp.exe has no signature of its own' {
        Mock -CommandName 'Test-InstallerSignature' -MockWith {
            if ($Path -like '*winuptp.exe') { throw "status 'NotSigned'" }
        }
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe' -and $ArgumentList -ceq '-s'
        }
        Get-Content -LiteralPath $logPath -Raw | Should -Match "WARNING.*winuptp\.exe.*status 'NotSigned'"
    }

    It 'changes nothing with -WhatIf' {
        Install-LenovoBiosUpdate -Package $package -WhatIf
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }
}
