BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Install-LenovoThinInstaller' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $suHelperPath = Join-Path -Path $testRootPath -ChildPath 'suhelper.exe'
        $script:fakeService = $null
        Mock -CommandName 'Resolve-LenovoPackagePath' -MockWith { 'C:\Package' }
        Mock -CommandName 'Test-InstallerSignature' -MockWith { }
        Mock -CommandName 'Get-Service' -MockWith { $script:fakeService }
        Mock -CommandName 'Get-Process' -MockWith { }
        Mock -CommandName 'Wait-Process' -MockWith { }
        Mock -CommandName 'Start-Service' -MockWith { }
        Mock -CommandName 'Invoke-NativeProcess' -MockWith { 0 }
    }

    It 'skips the install when SU Helper and the service are present' {
        Set-Content -LiteralPath $suHelperPath -Value 'x'
        $script:fakeService = [PSCustomObject]@{ Name = 'LenovoVantageService' }
        Install-LenovoThinInstaller
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        Should -Invoke -CommandName 'Test-InstallerSignature' -Times 0 -Exactly
        Test-Path -LiteralPath $logPath | Should -BeFalse
    }

    It 'installs when the Vantage service is gone, even if SU Helper is still there' {
        Set-Content -LiteralPath $suHelperPath -Value 'x'
        Install-LenovoThinInstaller
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -ceq 'Install -ThinInstaller'
        }
    }

    It 'installs with Install -ThinInstaller after checking both signatures' {
        Mock -CommandName 'Invoke-NativeProcess' -MockWith {
            Set-Content -LiteralPath $suHelperPath -Value 'x'
            0
        }
        $running = New-Object -TypeName 'PSObject'
        $running | Add-Member -MemberType 'NoteProperty' -Name 'Status' -Value 'Running'
        Mock -CommandName 'Get-Service' -MockWith { $running }
        Install-LenovoThinInstaller
        Should -Invoke -CommandName 'Test-InstallerSignature' -Times 2 -Exactly -ParameterFilter {
            $SignerPattern -eq 'Lenovo'
        }
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -ceq 'Install -ThinInstaller' -and $FilePath -like "*$lenovoInstallerName"
        }
        Should -Invoke -CommandName 'Start-Service' -Times 0 -Exactly
    }

    It 'logs a WARNING when the Vantage service is still missing after the install' {
        Mock -CommandName 'Invoke-NativeProcess' -MockWith {
            Set-Content -LiteralPath $suHelperPath -Value 'x'
            0
        }
        { Install-LenovoThinInstaller } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*LenovoVantageService.*not found'
    }

    It 'throws when the installer is still working in the background after 30 minutes' {
        Set-Content -LiteralPath $suHelperPath -Value 'x'
        Mock -CommandName 'Get-Process' -MockWith { [System.Diagnostics.Process]::GetCurrentProcess() }
        { Install-LenovoThinInstaller } |
            Should -Throw -ExpectedMessage 'Lenovo.Vantage.InstallerHelper is still running after 30 minutes*'
        Should -Invoke -CommandName 'Wait-Process' -Times 1 -Exactly -ParameterFilter { $Timeout -eq 1800 }
    }

    It 'throws when SU Helper is still missing after the install' {
        { Install-LenovoThinInstaller } | Should -Throw -ExpectedMessage 'SU Helper was not found*'
    }

    It 'throws when a signature check fails and does not run the installer' {
        Mock -CommandName 'Test-InstallerSignature' -MockWith { throw 'bad signature' }
        { Install-LenovoThinInstaller } | Should -Throw -ExpectedMessage 'bad signature'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }
}
