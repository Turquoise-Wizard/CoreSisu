BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Lenovo package deployment' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
        $permanentFolderPath = Join-Path -Path $testRootPath -ChildPath 'permanent'
        $sourceFolderPath = Join-Path -Path $testRootPath -ChildPath 'source'
        New-Item -ItemType 'Directory' -Path $sourceFolderPath | Out-Null
        $sourceScriptPath = Join-Path -Path $sourceFolderPath -ChildPath 'UpdateFirmware-Claude.ps1'
        Set-Content -LiteralPath $sourceScriptPath -Value @(
            '$biosPassword = ''secret'''
            'Write-Output ''x'''
        )
        $permanentScriptPath = Join-Path -Path $permanentFolderPath -ChildPath 'UpdateFirmware.ps1'
        $script:isDeploymentRun = $true
        Mock -CommandName 'Set-LockedFolderAcl' -MockWith { }
    }

    Context 'Install-PermanentFile' {
        It 'copies the whole Lenovo package folder recursively' {
            $packagePath = Join-Path -Path $sourceFolderPath -ChildPath $lenovoPackageFolderName
            $addinPath = Join-Path -Path $packagePath -ChildPath 'LVSAddins\Addins\LenovoSystemUpdateAddin'
            New-Item -ItemType 'Directory' -Path $addinPath -Force | Out-Null
            $suPath = Join-Path -Path $packagePath -ChildPath 'SystemUpdate'
            New-Item -ItemType 'Directory' -Path $suPath | Out-Null
            Set-Content -LiteralPath (Join-Path -Path $packagePath -ChildPath $lenovoInstallerName) -Value 'a'
            $suHelperPath = Join-Path -Path $packagePath -ChildPath $lenovoSuHelperSetupRelativePath
            Set-Content -LiteralPath $suHelperPath -Value 'b'
            Set-Content -LiteralPath (Join-Path -Path $addinPath -ChildPath 'x.txt') -Value 'c'

            Install-PermanentFile -Vendor 'Lenovo'

            $copiedPath = Join-Path -Path $permanentFolderPath -ChildPath $lenovoPackageFolderName
            Test-Path -LiteralPath (Join-Path -Path $copiedPath -ChildPath $lenovoInstallerName) | Should -BeTrue
            Test-Path -LiteralPath (Join-Path -Path $copiedPath -ChildPath $lenovoSuHelperSetupRelativePath) |
                Should -BeTrue
            Test-Path -LiteralPath (
                Join-Path -Path $copiedPath -ChildPath 'LVSAddins\Addins\LenovoSystemUpdateAddin\x.txt'
            ) | Should -BeTrue
        }

        It 'warns and continues when the Lenovo package folder is missing' {
            { Install-PermanentFile -Vendor 'Lenovo' } | Should -Not -Throw
            $logText = Get-Content -LiteralPath $logPath -Raw
            $logText | Should -Match 'WARNING'
            $logText | Should -Match 'LenovoCommercialVantage'
        }

        It 'still copies only the vendor installer for Dell' {
            Set-Content -LiteralPath (Join-Path -Path $sourceFolderPath -ChildPath $dellInstallerName) -Value 'd'
            $packagePath = Join-Path -Path $sourceFolderPath -ChildPath $lenovoPackageFolderName
            New-Item -ItemType 'Directory' -Path $packagePath | Out-Null
            Set-Content -LiteralPath (Join-Path -Path $packagePath -ChildPath $lenovoInstallerName) -Value 'a'

            Install-PermanentFile -Vendor 'Dell'

            Test-Path -LiteralPath (Join-Path -Path $permanentFolderPath -ChildPath $dellInstallerName) |
                Should -BeTrue
            Test-Path -LiteralPath (Join-Path -Path $permanentFolderPath -ChildPath $lenovoPackageFolderName) |
                Should -BeFalse
        }
    }

    Context 'Resolve-LenovoPackagePath' {
        It 'prefers the permanent folder' {
            foreach ($root in $permanentFolderPath, $sourceFolderPath) {
                $folder = Join-Path -Path $root -ChildPath $lenovoPackageFolderName
                New-Item -ItemType 'Directory' -Path $folder -Force | Out-Null
                Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath $lenovoInstallerName) -Value 'a'
            }
            Resolve-LenovoPackagePath |
                Should -Be (Join-Path -Path $permanentFolderPath -ChildPath $lenovoPackageFolderName)
        }

        It 'falls back to the source folder' {
            $folder = Join-Path -Path $sourceFolderPath -ChildPath $lenovoPackageFolderName
            New-Item -ItemType 'Directory' -Path $folder -Force | Out-Null
            Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath $lenovoInstallerName) -Value 'a'
            Resolve-LenovoPackagePath | Should -Be $folder
        }

        It 'throws when neither folder has the installer' {
            $expected = '*Lenovo package folder (LenovoCommercialVantage) not found*'
            { Resolve-LenovoPackagePath } | Should -Throw $expected
        }
    }
}
