BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)

    $script:installerText = 'fake installer content'
    $installerBytes = [System.Text.Encoding]::ASCII.GetBytes($script:installerText)
    $hashAlgorithm = [System.Security.Cryptography.SHA256]::Create()
    $hashBytes = $hashAlgorithm.ComputeHash($installerBytes)
    $script:installerHash = [System.BitConverter]::ToString($hashBytes) -replace '-', ''
    $hashAlgorithm.Dispose()

    function New-TestBiosPackage {
        param(
            [string]$FolderPath,
            [string]$FileName = 'r0zuj32w.exe',
            [string]$Hash = $script:installerHash,
            [string]$Cmdline = '%PACKAGEPATH%\winuptp.exe -r',
            [string]$ReadmeUrl = 'https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.html',
            [string]$DescriptorId = 'r0zuj32w'
        )
        $descriptorPath = Join-Path -Path $FolderPath -ChildPath 'descriptor.xml'
        $descriptorText = @"
<?xml version="1.0" encoding="utf-8"?>
<Package name="TEST" id="$DescriptorId" version="1.0">
  <Install rc="0,1" type="cmd"><Cmdline id="EN">$Cmdline</Cmdline></Install>
  <Files><Installer><File><Name>$FileName</Name><CRC>$Hash</CRC><Size>22</Size></File></Installer></Files>
</Package>
"@
        [System.IO.File]::WriteAllText($descriptorPath, $descriptorText)
        [PSCustomObject]@{
            PackageID      = 'r0zuj32w'
            PackageType    = 'Bios'
            RebootType     = 'RebootForced'
            Title          = 'BIOS Update'
            Version        = '1.0'
            ReadmeUrl      = $ReadmeUrl
            DescriptorPath = $descriptorPath
        }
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
        $lenovoSessionPath = $testRootPath
        $lenovoBiosFolderPath = Join-Path -Path $testRootPath -ChildPath 'LenovoBios'
        $lenovoBiosMarkerPath = Join-Path -Path $testRootPath -ChildPath 'LenovoBiosStaged.json'
        $script:retryNeeded = $false
        $script:vendorRestartRequired = $false
        $script:winuptpExitCode = 0
        $script:winuptpThrows = $false
        $script:lastBoot = [datetime]::Now.AddDays(-1)
        $script:powerReady = $true
        $script:downloadFails = $false
        $script:callOrder = [System.Collections.Generic.List[string]]::new()

        Mock -CommandName 'Invoke-WebRequest' -MockWith {
            if ($script:downloadFails) { throw 'download failed' }
            [System.IO.File]::WriteAllText($OutFile, $script:installerText)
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
            [System.IO.File]::WriteAllText((Join-Path -Path $Matches[1] -ChildPath 'WINUPTP.log'), 'log')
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
        $package = New-TestBiosPackage -FolderPath $testRootPath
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
        Test-Path -LiteralPath (Join-Path -Path $logFolderPath -ChildPath 'TESTPC-WINUPTP.log') |
            Should -BeTrue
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

    It 'refuses a descriptor outside the session folder: <Name>' -ForEach @(
        @{ Name = 'another folder'; Path = 'C:\Windows\Temp\evil.xml' }
        @{ Name = 'a path with ..'; Path = '<session>\..\evil.xml' }
        @{ Name = 'a UNC path'; Path = '\\fileserver\share\evil.xml' }
    ) {
        $package.DescriptorPath = $Path.Replace('<session>', $lenovoSessionPath)
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw -ExpectedMessage '*not in the session*'
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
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

    It 'accepts a SHA-256 in lower case' {
        $package = New-TestBiosPackage -FolderPath $testRootPath -Hash $script:installerHash.ToLowerInvariant()
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*winuptp.exe'
        }
    }

    It 'refuses a download with the wrong hash' {
        $package = New-TestBiosPackage -FolderPath $testRootPath -Hash ('0' * 64)
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw -ExpectedMessage '*SHA-256*'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }

    It 'refuses a descriptor for another package' {
        $package = New-TestBiosPackage -FolderPath $testRootPath -DescriptorId 'other'
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
    }

    It 'refuses a package name with a path in it' {
        $package = New-TestBiosPackage -FolderPath $testRootPath -FileName '..\evil.exe'
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
    }

    It 'refuses a download outside download.lenovo.com' {
        $package = New-TestBiosPackage -FolderPath $testRootPath -ReadmeUrl 'https://example.com/r0zuj32w.html'
        { Install-LenovoBiosUpdate -Package $package } | Should -Throw
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
    }

    It 'skips a BIOS that does not use winuptp' {
        $package = New-TestBiosPackage -FolderPath $testRootPath -Cmdline 'Flash.cmd /quiet'
        { Install-LenovoBiosUpdate -Package $package } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*does not use winuptp'
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
    }

    It 'changes nothing with -WhatIf' {
        Install-LenovoBiosUpdate -Package $package -WhatIf
        Should -Invoke -CommandName 'Invoke-WebRequest' -Times 0 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        Should -Invoke -CommandName 'Suspend-BitLocker' -Times 0 -Exactly
    }
}
