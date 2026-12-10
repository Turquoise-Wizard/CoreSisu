BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
}

Describe 'Invoke-NativeProcess' {
    BeforeEach {
        $testRootPath = Join-Path -Path 'TestDrive:' -ChildPath ([guid]::NewGuid().ToString())
        New-Item -ItemType 'Directory' -Path $testRootPath | Out-Null
        $testRootPath = (Resolve-Path -LiteralPath $testRootPath).ProviderPath
        $logPath = Join-Path -Path $testRootPath -ChildPath 'test.log'
    }

    It 'starts the program in the working directory when one is given' {
        $outputPath = Join-Path -Path $testRootPath -ChildPath 'cd.txt'
        $workingPath = New-Item -ItemType 'Directory' -Path (Join-Path $testRootPath 'work')
        $nativeParameters = @{
            FilePath         = Join-Path -Path $env:SystemRoot -ChildPath 'System32\cmd.exe'
            ArgumentList     = '/c cd > "{0}"' -f $outputPath
            Description      = 'Test working directory'
            WorkingDirectory = $workingPath.FullName
        }
        Invoke-NativeProcess @nativeParameters | Should -Be 0
        (Get-Content -LiteralPath $outputPath -Raw).Trim() | Should -Be $workingPath.FullName
    }

    It 'does not set a working directory when none is given' {
        $outputPath = Join-Path -Path $testRootPath -ChildPath 'cd.txt'
        $nativeParameters = @{
            FilePath     = Join-Path -Path $env:SystemRoot -ChildPath 'System32\cmd.exe'
            ArgumentList = '/c cd > "{0}"' -f $outputPath
            Description  = 'Test default working directory'
        }
        Invoke-NativeProcess @nativeParameters | Should -Be 0
        (Get-Content -LiteralPath $outputPath -Raw).Trim() | Should -Be (Get-Location).ProviderPath
    }
}
