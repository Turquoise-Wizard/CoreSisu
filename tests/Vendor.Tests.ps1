BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)
    $logPath = Join-Path -Path 'TestDrive:' -ChildPath 'vendor-test.log'
}

Describe 'Get-UpdateVendor' {
    BeforeEach {
        $script:fakeManufacturer = 'Dell Inc.'
        $script:fakeVersion = ''
        $systemFilter = { $ClassName -eq 'Win32_ComputerSystem' }
        $productFilter = { $ClassName -eq 'Win32_ComputerSystemProduct' }
        Mock -CommandName 'Get-CimInstance' -ParameterFilter $systemFilter -MockWith {
            [PSCustomObject]@{ Manufacturer = $script:fakeManufacturer }
        }
        Mock -CommandName 'Get-CimInstance' -ParameterFilter $productFilter -MockWith {
            [PSCustomObject]@{ Version = $script:fakeVersion }
        }
    }

    It 'returns Dell for <Manufacturer>' -ForEach @(
        @{ Manufacturer = 'Dell Inc.' }
    ) {
        $script:fakeManufacturer = $Manufacturer
        Get-UpdateVendor | Should -Be 'Dell'
    }

    It 'returns HP for <Manufacturer>' -ForEach @(
        @{ Manufacturer = 'HP' }
        @{ Manufacturer = 'Hewlett-Packard' }
    ) {
        $script:fakeManufacturer = $Manufacturer
        Get-UpdateVendor | Should -Be 'HP'
    }

    It 'returns Lenovo for business model <Model>' -ForEach @(
        @{ Model = 'ThinkPad T14 Gen 3' }
        @{ Model = 'ThinkCentre M70q' }
        @{ Model = 'ThinkStation P360' }
    ) {
        $script:fakeManufacturer = 'LENOVO'
        $script:fakeVersion = $Model
        Get-UpdateVendor | Should -Be 'Lenovo'
    }

    It 'throws for Lenovo consumer or unknown model <Model>' -ForEach @(
        @{ Model = 'IdeaPad 5 14ALC05' }
        @{ Model = 'Legion 5' }
        @{ Model = '' }
        @{ Model = '20XW' }
        @{ Model = 'ThinkPadX 1' }
    ) {
        $script:fakeManufacturer = 'LENOVO'
        $script:fakeVersion = $Model
        { Get-UpdateVendor } | Should -Throw '*Unsupported Lenovo model*'
    }

    It 'throws for an unsupported manufacturer' {
        $script:fakeManufacturer = 'Acer'
        { Get-UpdateVendor } | Should -Throw '*Unsupported manufacturer*'
    }

    It 'throws when the manufacturer is blank' {
        $script:fakeManufacturer = '  '
        { Get-UpdateVendor } | Should -Throw '*Unable to determine the computer manufacturer*'
    }

    It 'writes nothing to the log file' {
        foreach ($manufacturer in 'Dell Inc.', 'HP', 'LENOVO') {
            $script:fakeManufacturer = $manufacturer
            $script:fakeVersion = 'ThinkPad X1'
            Get-UpdateVendor | Out-Null
        }
        Test-Path -LiteralPath $logPath | Should -BeFalse
    }
}
