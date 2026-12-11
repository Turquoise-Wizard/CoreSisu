$scriptUnderTestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\UpdateFirmware.ps1'
$scriptUnderTestPath = [System.IO.Path]::GetFullPath($scriptUnderTestPath)


function Get-UpdateFirmwareDefinition {
    <#
    .SYNOPSIS
    Builds a scriptblock holding only the top-level definitions of the script under test.

    .DESCRIPTION
    Parses the script with the PowerShell AST and keeps every top-level function definition and
    top-level assignment statement in source order. The main block (try/catch/finally) is left
    out, so dot-sourcing the result never exits, needs admin rights or changes the machine.
    $logPath points to the Pester test drive, so that a test that sets no log of its own cannot
    write to the real log in C:\Temp.

    .PARAMETER ScriptPath
    Path of the script to parse. The script itself is never run.

    .EXAMPLE
    . (Get-UpdateFirmwareDefinition -ScriptPath $scriptUnderTestPath)

    .OUTPUTS
    System.Management.Automation.ScriptBlock
    #>
    [CmdletBinding()]
    [OutputType([scriptblock])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ScriptPath
    )

    $parseErrors = $null
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseFile(
        $ScriptPath, [ref]$null, [ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) {
        throw "Parse errors in ${ScriptPath}: $($parseErrors[0].Message)"
    }

    $definitionText = foreach ($statement in $scriptAst.EndBlock.Statements) {
        if ($statement -is [System.Management.Automation.Language.FunctionDefinitionAst] -or
            $statement -is [System.Management.Automation.Language.AssignmentStatementAst]) {
            $statement.Extent.Text
        }
    }
    $definitionText = @($definitionText) + '$logPath = ''TestDrive:\default-test.log'''
    [scriptblock]::Create($definitionText -join [Environment]::NewLine)
}


# The content of a fake BIOS installer and its SHA-256.
$testInstallerText = 'fake installer content'
$testInstallerHash = '6E2441D83AD341123021D5DE97229586375E4FA668197AB56ECB14BE2FC77680'


function Write-TestBiosDescriptor {
    <#
    .SYNOPSIS
    Writes a BIOS package descriptor with the elements and the element order of a real Lenovo file.

    .PARAMETER Path
    The file to write. The folder must exist.

    .PARAMETER PackageId
    The package id in the root element.

    .PARAMETER InstallerName
    The file name of the installer.

    .PARAMETER Hash
    The SHA-256 of the installer. Lenovo calls it CRC.

    .PARAMETER Cmdline
    The install command in the descriptor.

    .EXAMPLE
    Write-TestBiosDescriptor -Path $descriptorPath
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $PackageId = 'r0zuj32w',

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $InstallerName = 'r0zuj32w.exe',

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Hash = $testInstallerHash,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Cmdline = '%PACKAGEPATH%\winuptp.exe -r'
    )

    $descriptorText = @"
<?xml version="1.0" encoding="utf-8"?>
<Package name="BIOS_R0ZUJ" id="$PackageId" version="1.38" hide="False" pcdDescriptor="0230">
  <Title default="EN">
    <Desc id="EN">BIOS Update Utility - 10/11</Desc>
  </Title>
  <Summary default="EN" />
  <Severity type="2" />
  <Vendor>Lenovo</Vendor>
  <ExtractCommand>r0zuj32w.exe /VERYSILENT /DIR=%PACKAGEPATH% /EXTRACT="YES"</ExtractCommand>
  <ReleaseDate>2026-01-12</ReleaseDate>
  <DiskSpaceNeeded>104911372</DiskSpaceNeeded>
  <Reboot type="1" />
  <PackageType type="3" />
  <Install rc="0,1" rccancel="-1,-10" type="cmd" default="EN">
    <Cmdline id="EN">$Cmdline</Cmdline>
  </Install>
  <Uninstall />
  <Files>
    <Installer>
      <File>
        <Name>$InstallerName</Name>
        <CRC>$Hash</CRC>
        <Size>18518264</Size>
      </File>
    </Installer>
    <Readme default="EN">
      <File id="EN">
        <Name>r0zuj32w.html</Name>
        <CRC>19D6D96755D79D58F02CC495C57EE65BEC10A3291BA4857128ABE083DBDAE61F</CRC>
        <Size>105326</Size>
      </File>
    </Readme>
  </Files>
</Package>
"@
    [System.IO.File]::WriteAllText($Path, $descriptorText)
}
