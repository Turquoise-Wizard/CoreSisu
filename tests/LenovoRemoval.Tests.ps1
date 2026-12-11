BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Remove-LenovoVantageApp' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $permanentFolderPath = Join-Path -Path $testRootPath -ChildPath 'permanent'
        $sourceFolderPath = Join-Path -Path $testRootPath -ChildPath 'source'
        $suHelperPath = Join-Path -Path $testRootPath -ChildPath 'suhelper.exe'
        $script:fakeAppx = @()
        $script:fakeProvisioned = @()
        $script:fakeUninstall = @()
        $script:fakeService = $null
        Mock -CommandName 'Get-AppxPackage' -MockWith { $script:fakeAppx | Where-Object { $_.Name -eq $Name } }
        Mock -CommandName 'Remove-AppxPackage' -MockWith { }
        Mock -CommandName 'Get-AppxProvisionedPackage' -MockWith { $script:fakeProvisioned }
        Mock -CommandName 'Remove-AppxProvisionedPackage' -MockWith { }
        Mock -CommandName 'Get-ItemProperty' -MockWith { $script:fakeUninstall }
        $script:serviceGoneAfterSleeps = 2
        $script:sleepCount = 0
        Mock -CommandName 'Get-Service' -MockWith { $script:fakeService }
        Mock -CommandName 'Invoke-NativeProcess' -MockWith { 0 }
        Mock -CommandName 'Test-InstallerSignature' -MockWith { }
        Mock -CommandName 'Get-Process' -MockWith { }
        Mock -CommandName 'Wait-Process' -MockWith { }
        # As on a real ThinkPad: the service disappears some time after the uninstaller has returned.
        Mock -CommandName 'Start-Sleep' -MockWith {
            $script:sleepCount++
            if ($script:sleepCount -ge $script:serviceGoneAfterSleeps) { $script:fakeService = $null }
        }
    }

    It 'returns $false and logs nothing when nothing Lenovo is installed' {
        Remove-LenovoVantageApp | Should -BeFalse
        Test-Path -LiteralPath $logPath | Should -BeFalse
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }

    It 'removes Lenovo Vantage for all users and its provisioned package' {
        $script:fakeAppx = @([PSCustomObject]@{
                Name            = 'E046963F.LenovoCompanion'
                PackageFullName = 'E046963F.LenovoCompanion_1.0_x64__abc'
            })
        $script:fakeProvisioned = @(
            [PSCustomObject]@{ DisplayName = 'E046963F.LenovoCompanion'; PackageName = 'prov_1' }
            [PSCustomObject]@{ DisplayName = 'Microsoft.Other'; PackageName = 'prov_2' }
        )
        Remove-LenovoVantageApp | Should -BeTrue
        Should -Invoke -CommandName 'Remove-AppxPackage' -Times 1 -Exactly
        Should -Invoke -CommandName 'Remove-AppxProvisionedPackage' -Times 1 -Exactly
        Get-Content -LiteralPath $logPath | Should -Not -BeNullOrEmpty
    }

    It 'uninstalls Lenovo System Update silently' {
        $script:fakeUninstall = @(
            [PSCustomObject]@{
                DisplayName     = 'Lenovo System Update'
                UninstallString = '"C:\Program Files (x86)\Lenovo\System Update\unins000.exe" /SILENT'
            }
            [PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            }
        )
        Remove-LenovoVantageApp | Should -BeTrue
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*unins000.exe' -and
            $ArgumentList -eq '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
        }
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'msiexec.exe' -and
            $ArgumentList -eq '/x {11111111-2222-3333-4444-555555555555} /qn /norestart'
        }
    }

    Context 'when the Vantage service is installed' {
        BeforeEach {
            $packagePath = Join-Path -Path $sourceFolderPath -ChildPath $lenovoPackageFolderName
            New-Item -ItemType 'Directory' -Path $packagePath -Force | Out-Null
            Set-Content -LiteralPath (Join-Path -Path $packagePath -ChildPath $lenovoInstallerName) -Value 'x'
            New-Item -ItemType 'Directory' -Path $permanentFolderPath | Out-Null
            $script:fakeService = [PSCustomObject]@{ Name = 'LenovoVantageService' }
        }

        It 'runs Uninstall -Vantage from the source folder on a deployment run' {
            Remove-LenovoVantageApp | Should -BeTrue
            Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
                $ArgumentList -eq 'Uninstall -Vantage' -and $FilePath -like "$sourceFolderPath*"
            }
        }

        It 'runs Uninstall -Vantage when it removed a Vantage app, even if SU Helper is there' {
            Set-Content -LiteralPath $suHelperPath -Value 'x'
            $script:fakeAppx = @([PSCustomObject]@{
                    Name            = 'E046963F.LenovoSettingsforEnterprise'
                    PackageFullName = 'E046963F.LenovoSettingsforEnterprise_20.2608.19.0_x64__k1h2ywk1493x8'
                })
            Remove-LenovoVantageApp | Should -BeTrue
            Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
                $ArgumentList -eq 'Uninstall -Vantage'
            }
            $script:fakeService | Should -BeNullOrEmpty -Because 'the script waits until the service is gone'
        }

        It 'waits until the Vantage service is gone' {
            $script:serviceGoneAfterSleeps = 3
            Remove-LenovoVantageApp | Should -BeTrue
            Should -Invoke -CommandName 'Start-Sleep' -Times 3 -Exactly
            Get-Content -LiteralPath $logPath -Raw | Should -Not -Match 'WARNING'
        }

        It 'waits for the helper process of Lenovo' {
            $script:helperCalls = 0
            Mock -CommandName 'Get-Process' -MockWith {
                $script:helperCalls++
                # This process stands in for the helper, which is gone after the wait.
                if ($script:helperCalls -eq 1) { [System.Diagnostics.Process]::GetCurrentProcess() }
            } -ParameterFilter { $Name -eq 'Lenovo.Vantage.InstallerHelper' }
            Remove-LenovoVantageApp | Should -BeTrue
            Should -Invoke -CommandName 'Wait-Process' -Times 1 -Exactly
        }

        It 'logs a WARNING and goes on when the service is still there after 10 minutes' {
            $script:serviceGoneAfterSleeps = 1000
            Remove-LenovoVantageApp | Should -BeTrue
            Should -Invoke -CommandName 'Start-Sleep' -Times 60 -Exactly
            Get-Content -LiteralPath $logPath -Raw |
                Should -Match 'WARNING.*LenovoVantageService.*still there.*10 minutes'
        }
    }

    It 'does not run Uninstall -Vantage when only the ThinInstaller install is present' {
        Set-Content -LiteralPath $suHelperPath -Value 'x'
        $script:fakeService = [PSCustomObject]@{ Name = 'LenovoVantageService' }
        Remove-LenovoVantageApp | Should -BeFalse
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }

    It 'does not touch other Lenovo software' {
        $script:fakeUninstall = @([PSCustomObject]@{
                DisplayName     = 'Lenovo Hotkeys'
                UninstallString = '"C:\Program Files\Lenovo\Hotkeys\unins000.exe"'
            })
        Remove-LenovoVantageApp | Should -BeFalse
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
    }

    It 'treats MSI exit 3010 as success and records the pending restart' {
        $script:vendorRestartRequired = $false
        $script:fakeUninstall = @([PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            })
        Mock -CommandName 'Invoke-NativeProcess' -MockWith { 3010 }
        { Remove-LenovoVantageApp } | Should -Not -Throw
        Remove-LenovoVantageApp | Should -BeTrue
        $script:vendorRestartRequired | Should -BeTrue
        Should -Invoke -CommandName 'Invoke-NativeProcess' -ParameterFilter {
            $AllowedExitCodes -contains 3010 -and $AllowedExitCodes -contains 1641 -and
            $AllowedExitCodes -contains 1605
        }
    }

    It 'treats MSI exit 1605 as already removed' {
        $script:fakeUninstall = @([PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            })
        Mock -CommandName 'Invoke-NativeProcess' -MockWith { 1605 }
        { Remove-LenovoVantageApp } | Should -Not -Throw
    }

    It 'logs a WARNING and continues when an Appx removal throws' {
        $script:fakeAppx = @([PSCustomObject]@{
                Name            = 'E046963F.LenovoCompanion'
                PackageFullName = 'E046963F.LenovoCompanion_1.0_x64__abc'
            })
        $script:fakeProvisioned = @([PSCustomObject]@{
                DisplayName = 'E046963F.LenovoCompanion'
                PackageName = 'prov_1'
            })
        Mock -CommandName 'Remove-AppxPackage' -MockWith { throw 'staged for another user' }
        Remove-LenovoVantageApp | Should -BeTrue
        Should -Invoke -CommandName 'Remove-AppxProvisionedPackage' -Times 1 -Exactly
        (Get-Content -LiteralPath $logPath -Raw) | Should -Match '\[WARNING\] Could not remove'
    }

    It 'uninstalls a product listed in both registry views only once' {
        $script:fakeUninstall = @(
            [PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            }
            [PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            }
        )
        Remove-LenovoVantageApp | Should -BeTrue
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly
    }

    It 'skips Uninstall -Vantage with a WARNING when the signature check fails' {
        $packagePath = Join-Path -Path $sourceFolderPath -ChildPath $lenovoPackageFolderName
        New-Item -ItemType 'Directory' -Path $packagePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path -Path $packagePath -ChildPath $lenovoInstallerName) -Value 'x'
        New-Item -ItemType 'Directory' -Path $permanentFolderPath | Out-Null
        $script:fakeService = [PSCustomObject]@{ Name = 'LenovoVantageService' }
        Mock -CommandName 'Test-InstallerSignature' -MockWith { throw 'bad signature' }
        { Remove-LenovoVantageApp } | Should -Not -Throw
        Should -Invoke -CommandName 'Test-InstallerSignature' -Times 1 -Exactly -ParameterFilter {
            $SignerPattern -eq 'Lenovo'
        }
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 0 -Exactly
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*Uninstall -Vantage failed.*bad signature'
    }

    It 'logs a WARNING and continues when listing Appx packages throws' {
        Mock -CommandName 'Get-AppxPackage' -MockWith { throw 'appx service down' }
        $script:fakeProvisioned = @([PSCustomObject]@{
                DisplayName = 'E046963F.LenovoCompanion'
                PackageName = 'prov_1'
            })
        $script:fakeUninstall = @([PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            })
        { Remove-LenovoVantageApp } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw |
            Should -Match 'WARNING.*Could not list Appx package.*appx service down'
        Should -Invoke -CommandName 'Remove-AppxProvisionedPackage' -Times 1 -Exactly
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly
    }

    It 'logs a WARNING and continues when listing provisioned packages throws' {
        Mock -CommandName 'Get-AppxProvisionedPackage' -MockWith { throw 'dism failed' }
        $script:fakeUninstall = @([PSCustomObject]@{
                DisplayName     = 'Lenovo Now'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
            })
        { Remove-LenovoVantageApp } | Should -Not -Throw
        Get-Content -LiteralPath $logPath -Raw | Should -Match 'WARNING.*provisioned Appx packages.*dism failed'
        Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly
    }

    It 'returns a single boolean when it removes a provisioned package' {
        $script:fakeProvisioned = @([PSCustomObject]@{
                DisplayName = 'E046963F.LenovoCompanion'
                PackageName = 'prov_1'
            })
        Mock -CommandName 'Remove-AppxProvisionedPackage' -MockWith { [PSCustomObject]@{ RestartNeeded = $false } }
        $result = @(Remove-LenovoVantageApp)
        $result.Count | Should -Be 1
        $result[0] | Should -BeTrue
    }
}
