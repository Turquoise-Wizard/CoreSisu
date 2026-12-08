$scriptUnderTestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\UpdateFirmware-Claude.ps1'
$scriptUnderTestPath = [System.IO.Path]::GetFullPath($scriptUnderTestPath)


function Get-UpdateFirmwareDefinition {
    <#
    .SYNOPSIS
    Builds a scriptblock holding only the top-level definitions of the script under test.

    .DESCRIPTION
    Parses the script with the PowerShell AST and keeps every top-level function definition and
    top-level assignment statement in source order. The main block (try/catch/finally) is left
    out, so dot-sourcing the result never exits, needs admin rights or changes the machine.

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
    [scriptblock]::Create($definitionText -join [Environment]::NewLine)
}
