# CLAUDE.md

This file guides Claude Code (claude.ai/code) when it works in this repository.

## What this is

A single PowerShell script, `UpdateFirmware.ps1`. It installs the vendor update tool on Dell, HP or Lenovo machines and silently applies BIOS, firmware and driver updates **without ever restarting the computer**. It is meant to be deployed through SCCM, a share or USB. After that it maintains itself through a daily scheduled task that runs as SYSTEM.

Other files in the repo:
- `Dell_Command_Update_5.7.2.EXE`: the Dell Command | Update installer (about 100 MB). The script refers to it by name in `$dellInstallerName`.
- `HP_Image-Assistant_5.3.4.exe`: the HP Image Assistant installer (`$hpInstallerName`).
- `BPW.bin`: no code refers to it. It is probably an HP BIOS password file left from an older approach. Treat it as sensitive and do not print its contents.
- `LenovoCommercialVantage\`: the Lenovo Commercial Vantage Enterprise package. The script refers to the folder by name in `$lenovoPackageFolderName`. It contains:
  - `VantageInstaller.exe` (`$lenovoInstallerName`)
  - `SystemUpdate\SuHelperSetup.exe`
  - `config.json`
  - `AppPackage\`: the msixbundle. `Install -Lite` extracts the Vantage service setup from it, so it must stay.
  - `LVSAddins\`: the add-ins. The owner removed the ones that aren't needed; `LenovoSystemUpdateAddin` and `VantageCoreAddin` are required.
  - `VantageDisableAutomaticSystemUpdates.reg`: a group-policy file. It is **not** used, because this project never writes group policies.
  - The msixbundle is about 525 MB, which is over GitHub's 100 MB file limit without Git LFS.
- `tests\`: Pester tests. They load the script through its AST and never run the main block. Run them with `tests\Invoke-Test.ps1`.
- `README.md`: a one-line description.

Older script variants (an older `UpdateFirmware.ps1`, `UpdateFirmware – Oma.ps1`, `ManufacturerUpdates - Alkuperäinen.ps1`) are in git history but deleted from the working tree. "Oma" is Finnish for "own" and "Alkuperäinen" means "original". The current script was called `UpdateFirmware-Claude.ps1` until commit `a286f93` renamed it to `UpdateFirmware.ps1`.

There is no build and no linter. The Pester suite in `tests\` covers the helpers and the main-flow wiring. Run it with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1` from the repo root. To check a change without running it (running it needs admin rights and changes the machine), parse the script:

```powershell
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile("$PWD\UpdateFirmware.ps1", [ref]$null, [ref]$errors) | Out-Null
$errors
```

`Invoke-ScriptAnalyzer` is also useful if PSScriptAnalyzer is installed.

## Hard constraints

- **Target Windows PowerShell 5.1.** The scheduled task launches `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe`. Do not use PowerShell 7-only syntax such as `? :`, `??`, `&&`/`||` or `-Parallel`.
- **Keep the file pure ASCII with CRLF line endings.** PowerShell 5.1 reads UTF-8 files without a BOM as ANSI, so non-ASCII characters (for example en dashes or `ä`) would be corrupted.
- **The `$biosPassword = '<BIOS_PASSWORD>'` line must stay exactly one line** and match `^\s*\$biosPassword\s*=`. `Install-PermanentFile` rewrites that line to the placeholder when it saves the password-free copy, and it throws if it does not find exactly one match. No other line may match that regex. `$biosPasswordPlaceholder` does not, because the next character is `P` and not `=`. Never commit a real password. The placeholder text is defined once, in `$biosPasswordPlaceholder`. The value is single-quoted, so a `'` inside the password must be written as `''`.
- **Never add an automatic restart.** Pending restarts are only logged and tracked in a marker file.
- Pass the plaintext BIOS password to a command line only once: when the Dell encrypted-password file is generated. HP receives it through a process-scoped environment variable (`/BIOSPwdEnv`), which is restored in a `finally` block.

## How the script runs

There are two run modes. `$script:isDeploymentRun` is true unless `$PSCommandPath` equals `$permanentScriptPath`.

1. **Deployment run** (started from anywhere else). This run requires the real password in `$biosPassword`. It then:
   - creates `C:\ProgramData\Manufacturer-Updates` and limits it to SYSTEM and Administrators. `icacls` uses SIDs so this works on localized Windows.
   - writes a copy of the script without the password to `UpdateFirmware.ps1` in that folder, and copies only this machine's vendor installer there (for Lenovo it copies the `LenovoCommercialVantage\` folder).
   - stores the BIOS password in `bios.dat`, encrypted with DPAPI LocalMachine scope.
   - registers the task `ManufacturerFirmwareUpdates` (daily at 12:00 with up to 2 h random delay, SYSTEM, 4 h limit). It removes the older `-Weekly` task if present.
   - applies updates right away.
2. **Scheduled run** (the saved copy). `Test-UpdateDue` returns early, without copying logs, unless `LastSuccess.txt` is at least 14 days old (`$updateIntervalDays`) or `-Force` is passed. A deferred run does not write `LastSuccess.txt`, so the next daily trigger tries again.

The main flow at the bottom of the script:

- on a deployment run without a real password, throw before anything else happens (a deployment run is always due, so this check comes first for every vendor).
- detect the manufacturer (`Get-UpdateVendor`): `*Dell*` means Dell; `HP*` or `*Hewlett*` means HP; `*Lenovo*` means Lenovo, but only when the model is a ThinkPad, ThinkCentre or ThinkStation (any other Lenovo is rejected as unsupported); anything else throws.
- on Lenovo, run `Remove-LenovoVantageApp` every day, before the due check (see the Lenovo branch). If it removed anything, the logs are still copied to the share.
- run `Install-PermanentFile`, then `Initialize-BiosPassword`, then `Register-RecurringTask`.
- run the power gate `Test-BiosUpdatePower`: AC power plus at least 50% battery. A desktop without a battery passes. A portable chassis whose battery cannot be read is deferred.
- apply the vendor updates (the three branches are described below).
- run `Test-PendingRestart`. It writes or validates `FirmwareRestartPending.json` against the last boot time and checks the Windows reboot-pending registry keys.
- write `LastSuccess.txt` if nothing was deferred.
- in `finally`, copy the logs to the network share and run `exit $script:exitCode` (0 on success, 1 on error).

**Dell branch:**
- installs or upgrades Dell Command | Update to at least 5.7.2, which is needed for encrypted-password-file support, then starts `DellClientManagementService`.
- runs `dcu-cli /scan`, then `/applyUpdates -reboot=disable`.
- the encrypted password file and key are created once under `DellPwd\`. The key is stored DPAPI-protected and reused on later runs.
- exit codes handled:
  - `1`: restart needed.
  - `5`: a restart is already pending; retry later.
  - `500`: no updates.
  - `6/3003/3004/3005`: DCU is busy, so the run is deferred (`$dellTransientCodes`).
  - `2500-2502`: the password was rejected; the cache is cleared and the script throws.

**HP branch:**
- extracts HPIA into `HPIA\` under the locked folder, not `C:\SWSetup`.
- runs `/Operation:Analyze /Action:Install /Silent`, with reports and SoftPaqs in `HPIA-Work\`.
- exit codes handled: `3010` means restart needed; `256/257` mean no recommendations.

**Lenovo branch:**
- runs `Remove-LenovoVantageApp` every day, before `Test-UpdateDue`. It removes the other Lenovo apps (the Vantage and Companion Appx packages, Lenovo System Update, Lenovo Now, Lenovo Service Bridge).
- `Enable-LenovoVantageLogging` runs before the install, so the service starts with logging on. It turns on Vantage file logging in the documented way: `LenovoVantageShell` and `AllLogs` are set to `Trace` under `HKLM:\SOFTWARE\WOW6432Node\Lenovo\VantageService\FileLogger`. The logs go to `%ProgramData%\Lenovo\Vantage\Logs\<component>\`. It is best effort: a failure is logged as a WARNING.
- `Install-LenovoVantageLite` runs `VantageInstaller.exe Install -Lite -SuHelper` (`$lenovoInstallArguments`) from the `LenovoCommercialVantage\` folder. That installs only the Vantage service and add-ins (no Vantage app) and SU Helper.
  - It does nothing if SU Helper and the `LenovoVantageService` service are already there.
  - The installer refuses to install Lite over a standard Vantage. `Remove-LenovoVantageApp` runs `Uninstall -Vantage` first in that case.
  - An install failure is not caught, so it ends the run with exit code 1.
- `Set-LenovoVantageConfiguration` disables the System Update add-in's own auto-update tasks under `\Lenovo\Vantage\Schedule\`: `LenovoSystemUpdateAddin_WeeklyTask`, `_TVSUUpdateTask` (monthly) and `_TVSUUpdateTask_Once`. Only this script applies updates. It runs after the install, because the add-in creates the tasks, and it is best effort.
- `Invoke-LenovoUpdate` runs SU Helper with `-autoupdate -reboottype 0,3,5 -noreboot`. Packages that need a restart are installed, but the restart is never done. If `$lenovoSuspendBitLockerForBios` is true, a `-scanonly` run first finds out whether a BIOS package is pending, and BitLocker is then suspended for one restart (`Suspend-BitLocker -RebootCount 1`) before the install. If this run suspended BitLocker, the `finally` block calls `Resume-BitLocker` only when the outcome shows that no BIOS update was staged: the update was declined, SU Helper was busy or reported a parameter error (exit 1), or every pending BIOS row is still in the history and changed to a failed status. SU Helper's exit code 0 only means the update session was triggered, so the session may still be running when the history is read. That is why an unchanged BIOS row also counts as unknown. In every other case (a staged BIOS, an unchanged BIOS row, exit 3, a timeout, an unreadable history, a missing row or an unrecognized status) BitLocker stays suspended with a WARNING and resumes itself after the next restart. Staying suspended is the safer mistake: a staged BIOS flashed with BitLocker on can ask for the recovery key. If it is false, BIOS packages are left out. Lenovo's own logs are copied in every case, named `<PC>-Lenovo-<component>-<file>.log`.
- exit codes handled: `0` is accepted; `2` means SU Helper is busy, so the run is deferred (`$lenovoBusyExitCode`); `1` (parameter error, `$lenovoParameterErrorExitCode`) and `3` throw.
- the result is judged from the `root\Lenovo` WMI update history (`Get-LenovoUpdateHistory`), read before and after the run. A restart status sets `$script:vendorRestartRequired`. A failed row makes the function throw `Lenovo update failed for: ...`. The main block catches that only to run `Test-PendingRestart` (so the restart marker is still written for packages that succeeded), then rethrows.
- **Not yet verified on real hardware (plan Task 9).** The main branch must not be deployed to Lenovo machines until that check is done.
- BIOS password: Lenovo's tools take no BIOS password. At default BIOS settings none is needed. The script still requires and stores the password for every vendor, but Lenovo never receives it.

## Conventions

- All output goes through `Write-UpdateLog -Level INFO|WARNING|ERROR`. Nothing is written to the console. The local log is `C:\Temp\<COMPUTERNAME>-UpdateFirmware.log` and is rotated to `.old` above 5 MB.
- Vendor logs and reports go to `C:\Temp\<COMPUTERNAME>-*`, which `Copy-UpdateLog` picks up automatically.
- Run external tools only through `Invoke-NativeProcess`. It handles the timeout and kills the process tree, keeps the exit code readable, and throws on any exit code not in `-AllowedExitCodes`. When you add a new success code, add it to that list and handle it after the call.
- `$ErrorActionPreference = "Stop"` applies to the whole script. Expected failures use `-ErrorAction SilentlyContinue` or try/catch. Anything unexpected reaches the top-level `catch` and ends with exit code 1.
- A deferral ("try again tomorrow") sets `$script:retryNeeded = $true`. It does not throw. A restart need sets `$script:vendorRestartRequired`.
- Installers must pass an Authenticode check (`Test-InstallerSignature`: signer must match `Dell`, or `HP Inc|Hewlett-Packard`; the Lenovo installer and SU Helper setup must match `Lenovo`) while `$enforceInstallerSignature` is true.
- `$networkLogFolderPath` is an internal UNC path for one organization. If the share is unreachable, the script logs a warning and continues.
- To update a vendor tool version, change `$dellInstallerName`/`$hpInstallerName` and `$dcuMinimumVersion` if needed, and replace the installer file in the repo. For Lenovo, replace the contents of the `LenovoCommercialVantage\` folder.
- Build native command lines with single-quoted `-f` format strings, for example `'/scan -outputLog="{0}"' -f $logPath`. Don't use backtick-escaped quotes.

## Exceptions to the style guide below

The script follows the PowerShell style guide below, which applies in full, except where it would break the script's design:

- **Output:** use `Write-UpdateLog` instead of `Write-Verbose`/`Write-Warning`/`Write-Output`. The script runs as a SYSTEM task with no console, and the log file is what gets copied to the share.
- **Credentials:** the BIOS password is a plain `[string]` and not a `[PSCredential]`. It is hardcoded once for deployment, stored DPAPI-encrypted, and passed to vendor tools that only accept plain text.
- **Helpers read script-scope settings** (`$logPath`, `$permanentFolderPath` and the like) directly, because they are a single script's constants. Pass in values that vary per call, such as `-Force`, as parameters.
- **`SupportsShouldProcess`:** the functions that change state (`Set-LockedFolderAcl`, `Remove-DellPasswordCache`, `Initialize-BiosPassword`, `Install-PermanentFile`, `Register-RecurringTask`, `Remove-LenovoVantageApp`, `Enable-LenovoVantageLogging`, `Install-LenovoVantageLite`, `Set-LenovoVantageConfiguration`, `Invoke-LenovoUpdate`, `Copy-LenovoLog`) support it, but the script itself does not take `-WhatIf`.
- **Checks before finishing a change:** all lines must be at most 115 characters, `Invoke-ScriptAnalyzer` must report no findings, the script must parse in Windows PowerShell 5.1, and `tests\Invoke-Test.ps1` must pass.

---
applyTo: '**/*.ps1,**/*.psm1,**/*.psd1'
description: 'PowerShell coding standards and best practices'
---

# PowerShell Style Guidelines

Style rules for PowerShell code based on Microsoft guidelines and community standards.

## Common Mistakes to Avoid

**IMPORTANT**: These are frequent violations that MUST be avoided:

1. **Plural nouns in function names** - ALWAYS use singular nouns regardless of how many items the
   function returns. Use `Get-User` not `Get-Users`, `Get-Item` not `Get-Items`.

## Function Structure

1. Always start functions with `[CmdletBinding()]` attribute
2. Always include explicit `param()` block
3. Use `process {}` block when accepting pipeline input
4. For system-modifying cmdlets, use `[CmdletBinding(SupportsShouldProcess)]`
5. Document output types with `[OutputType([TypeName])]` attribute
6. Include comment-based help for all functions
7. Do not define nested functions inside other functions; define helper functions at module or
   script scope

```powershell
# Bad - nested function
function Get-Data {
    [CmdletBinding()]
    param()

    function Format-Result {
        param($Value)
        # Helper logic
    }

    $result = Get-RawData
    Format-Result -Value $result
}

# Good - separate functions at module/script scope
function Format-Result {
    <#
    .SYNOPSIS
    Formats a raw result object for display.

    .PARAMETER Value
    The raw result object to format.
    #>
    [CmdletBinding()]
    [OutputType([psobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [psobject]
        $Value
    )
    # Helper logic
}


function Get-Data {
    <#
    .SYNOPSIS
    Retrieves the data record for a named entity.

    .PARAMETER Name
    The name of the entity to retrieve.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Name
    )

    # Implementation
}

# Function with pipeline input
function Get-PipelineInput {
    <#
    .SYNOPSIS
    Processes each item received from the pipeline.

    .PARAMETER InputData
    The item to process, accepted from the pipeline.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ValueFromPipeline)]
        [ValidateNotNull()]
        [string]
        $InputData
    )

    process {
        # Process each pipeline item
    }
}
```

## Type Accelerators

Prefer type accelerators over full .NET type names:

- `[string]`, `[int]`, `[bool]`, `[array]`, `[hashtable]`
- `[PSCustomObject]`, `[PSCredential]`, `[datetime]`, `[regex]`

```powershell
# Good - type accelerators in parameter declarations
function Get-Setting {
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable]
        $Configuration
    )
}

# Avoid - full .NET type names
function Get-Setting {
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.Hashtable]
        $Configuration
    )
}
```

## Naming Conventions

1. Use approved PowerShell verbs only (verify with `Get-Verb`)
2. Use singular nouns for function names (`Get-Item` not `Get-Items`)
3. Use PascalCase for function names and parameters
4. Use camelCase for local variables (`$userName`, `$itemCount`)
5. Use descriptive variable names that indicate purpose
6. Use full cmdlet names, never aliases (`Get-Process` not `gps`)

```powershell
# Good - descriptive variable names
$backupPath = 'C:\Backups'
$backupFiles = Get-ChildItem -Path $backupPath -Filter '*.bak'
$activeUsers = Get-ADUser -Filter { Enabled -eq $true }

# Bad - generic variable names
$files = Get-ChildItem -Path $backupPath -Filter '*.bak'
$users = Get-ADUser -Filter { Enabled -eq $true }
```

### Path vs Directory Naming

Use the appropriate suffix to indicate what the variable holds:

- Use `Path` for any string that names a location, whether it points at a file or a folder,
  and whether it is absolute, relative, or a bare folder name
- Reserve `Directory` for directory objects (e.g., `[System.IO.DirectoryInfo]`)

```powershell
# Good - Path suffix for path strings
$configurationPath = Join-Path -Path $PSScriptRoot -ChildPath 'config.json'
$outputPath = Join-Path -Path $PSScriptRoot -ChildPath 'results'
$backupPath = 'C:\Backups'
$moduleFolderPath = 'MyModule'

# Good - Directory suffix for a directory object
$logDirectory = [System.IO.DirectoryInfo]::new('C:\Logs')

# Bad - Directory suffix on a path string
$outputDirectory = 'C:\App\results'
$moduleFolderDirectory = 'MyModule'
```

## Parameters

1. Name parameters on calls that pass two or more arguments; a single-argument call may stay
   positional. Naming disambiguates which value maps to which parameter when there are several;
   with one argument there is nothing to disambiguate, so naming it only adds noise.
2. Always use quotes around string parameter values
3. Include validation on every parameter
4. Place each component on its own line

```powershell
# Good - 2+ arguments: name them (no positional guessing)
Get-ChildItem -Path 'C:\Logs' -Filter '*.log' -Recurse
Copy-Item -Path $sourcePath -Destination $destinationPath

# Good - single argument: positional is fine
Test-Path $configurationPath
Import-Module $modulePath

# Avoid - naming the only argument adds noise without removing ambiguity
Test-Path -Path $configurationPath
```

```powershell
# Good - string parameter values are quoted
Get-Process 'powershell'
Get-ChildItem -Path 'C:\Program Files' -Filter '*.txt'

# Bad - bare string parameter values
Get-Process powershell
Get-ChildItem -Path C:\Program Files -Filter *.txt
```

```powershell
function Get-UserData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $UserName,

        [Parameter()]
        [ValidateRange(1, 100)]
        [int]
        $MaxResults = 10,

        [Parameter(ValueFromPipeline)]
        [ValidateNotNull()]
        [string[]]
        $ComputerName
    )
}
```

## Formatting

1. Opening brace `{` at end of line, closing brace `}` on new line
2. Use 4 spaces per indentation level
3. Maximum line length: 115 characters
4. Use splatting for long parameter lists
5. Two blank lines before function definitions
6. One blank line at end of file

```powershell
function Test-Code {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, 100)]
        [int]
        $Value
    )

    if ($Value -gt 10) {
        Write-Output 'Greater'
    }
    elseif ($Value -eq 10) {
        Write-Output 'Equal'
    }
    else {
        Write-Output 'Lesser'
    }
}

# Good - splatting for readability
$invokeRestMethodParameters = @{
    Uri     = 'https://api.example.com/endpoint'
    Method  = 'Post'
    Headers = $headers
    Body    = $body
}
Invoke-RestMethod @invokeRestMethodParameters
```

## Line Continuation

1. Do not use backtick (`` ` ``) line continuation
2. Do not use semicolons (`;`) to chain multiple statements on one line
3. Prefer splatting (`@copyItemParameters`) for long parameter lists
4. Use natural continuation inside `()`, `@{}`, or `@()` when grouping expressions or collections
5. Place each hashtable element on its own line in multi-line hashtables
6. Pipelines continue without backticks when the line ends with `|`

```powershell
# Good - splatting for long parameter lists
$copyItemParameters = @{
    Path        = $sourcePath
    Destination = $destinationPath
    Recurse     = $true
    Force       = $true
}
Copy-Item @copyItemParameters

# Good - pipeline continues across lines
Get-ChildItem -Path $sourceDirectory -Recurse |
    Where-Object { $_.Length -gt 1MB } |
    Sort-Object -Property 'Length' -Descending

# Good - natural continuation inside parentheses
$summaryMessage = (
    "Processed $successCount of $totalCount records. " +
    "Skipped $skipCount records. " +
    "Encountered $errorCount errors."
)

# Good - for-loop semicolons are syntactic, not statement chaining
for ($i = 0; $i -lt 10; $i++) {
    Write-Output -InputObject $i
}

# Good - hashtable with each element on its own line
$webRequestOptions = @{
    Name = 'Value'
    Size = 100
}

# Bad - backtick line continuation
Copy-Item -Path $sourcePath `
    -Destination $destinationPath `
    -Recurse `
    -Force

# Bad - semicolons chaining statements
Import-Module -Name 'PSReadLine'; Set-PSReadLineOption -EditMode 'Emacs'

# Bad - hashtable elements chained with semicolons on one line
$webRequestOptions = @{ Name = 'Value'; Size = 100 }
```

## Paths and File System

1. Use `$PSScriptRoot` for script-relative paths
2. Use `$Env:UserProfile` or `$HOME` instead of `~`
3. Use `Join-Path` to construct paths

```powershell
# Good
$configurationPath = Join-Path -Path $PSScriptRoot -ChildPath 'config.json'
$documentsPath = Join-Path -Path $Env:UserProfile -ChildPath 'Documents'

# Bad
$configurationPath = '.\config.json'
$documentsPath = '~\Documents'
```

## Error Handling

1. Use `-ErrorAction 'Stop'` for cmdlets within try/catch
2. Immediately copy `$_` in catch blocks before other commands

```powershell
$filePath = 'C:\Data\settings.json'
try {
    Get-Item -Path $filePath -ErrorAction 'Stop'
}
catch {
    $errorRecord = $_  # Capture immediately
    Write-Error "Failed: $($errorRecord.Exception.Message)"
}
```

## Credential Handling

1. Use `[PSCredential]` for credential parameters, never `[string]` for passwords
2. Make credentials optional when the function can run without them
3. Use `[System.Management.Automation.Credential()]` attribute for flexibility

```powershell
function Connect-Service {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Server,

        [Parameter()]
        [ValidateNotNull()]
        [PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [PSCredential]::Empty
    )

    # Check if credentials were provided
    if ($Credential -eq [PSCredential]::Empty) {
        # Use current user context
    }
    else {
        # Use provided credentials
    }
}
```

## Output

1. Write objects to pipeline immediately, don't batch into arrays
2. Use `Write-Verbose` for detailed operation information
3. Use `Write-Warning` for potential issues

```powershell
# Good - immediate output
foreach ($item in $collection) {
    $result = Format-Item -InputObject $item
    $result  # Output immediately
}

# Bad - batching
$results = @()
foreach ($item in $collection) {
    $results += Format-Item -InputObject $item
}
$results
```

## Documentation

All functions must include comment-based help:

```powershell
function Get-UserData {
    <#
    .SYNOPSIS
    Brief one-line description.

    .DESCRIPTION
    Detailed description of behavior.

    .PARAMETER UserName
    Description of the parameter.

    .EXAMPLE
    Get-UserData -UserName 'jsmith'

    Retrieves data for user jsmith.

    .OUTPUTS
    System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $UserName
    )

    # Implementation
}
```

## Quotes

1. Use single quotes for string literals
2. Use double quotes only when variable expansion is needed
3. Quote hashtable keys only when necessary (hyphens, spaces)

```powershell
# Good
$headers = @{
    Authorization = "Bearer $token"  # Needs expansion
    'User-Agent'  = 'PowerShell'     # Key has hyphen
}

$branchName = "feature/issue-$issueNumber"
$title = 'Static string'
```

## Spacing

1. Spaces around all operators: `$x = 1 + 2`
2. Spaces around comparison operators: `$value -eq 10`
3. Space after commas and semicolons
4. No trailing spaces

## Build Systems

When a repository uses a build system (psake, Invoke-Build, etc.), use the build system's tasks for
operations like testing, building, publishing, and deployment rather than running commands directly
or creating separate scripts. Check for common build files:

- `psakefile.ps1` or `psake.ps1` (psake)
- `*.build.ps1` (Invoke-Build)
- `build.ps1` (general build script)

```powershell
# Good - use the build system
Invoke-psake -taskList Test
Invoke-Build -Task Test

# Avoid - bypassing the build system
Invoke-Pester -Path .\tests\
```

## Static Analysis

PSScriptAnalyzer warnings indicate real issues. Fix the underlying problem rather than suppressing warnings.

### Warnings to Always Fix

These warnings represent naming and style violations that should be corrected:

- **PSUseSingularNouns** - Rename function to use singular noun (`Get-Item` not `Get-Items`)
- **PSUseApprovedVerbs** - Use an approved verb from `Get-Verb`
- **PSAvoidUsingCmdletAliases** - Replace alias with full cmdlet name
- **PSAvoidUsingWriteHost** - Use `Write-Output`, `Write-Verbose`, or `Write-Information`

```powershell
# Bad - suppressing instead of fixing
function Get-Items {  # PSUseSingularNouns warning
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '')]
    [CmdletBinding()]
    param()
    # Returns multiple items
}

# Good - fix the naming
function Get-Item {
    [CmdletBinding()]
    param()
    # Returns zero, one, or more items (singular noun is correct regardless)
}
```

### Suppression Requirements

When suppression is genuinely necessary (rare), include a justification:

1. Use `SuppressMessageAttribute` with the `Justification` parameter
2. Explain why the warning cannot be resolved
3. Reference external constraints if applicable

```powershell
# Acceptable - justified suppression for API compatibility
function Get-AWSItems {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseSingularNouns',
        '',
        Justification = 'Matches AWS SDK naming convention for consistency with existing tooling'
    )]
    [CmdletBinding()]
    param()
}
```

### Never Suppress Without Justification

Suppressions without justification are not acceptable:

```powershell
# Never do this
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '')]
```

## Pester

### Skipping Tests

`Set-ItResult -Skipped` (and `-Inconclusive`) ends the `It` block immediately - it throws an
internal error record that Pester catches and records as the test result. Code after the call
does not run, so a trailing `return` is unreachable dead code; do not add one. Reviewers,
including automated ones, recurrently suggest the redundant `return`.

```powershell
# Good - Set-ItResult ends the test; nothing after it runs
It 'Validates the required version' {
    if (-not $dependency.ContainsKey('RequiredVersion')) {
        Set-ItResult -Skipped -Because 'No RequiredVersion to validate'
    }
    Test-VersionConstraint -Version $dependency.RequiredVersion | Should -BeTrue
}

# Bad - the return can never execute; Set-ItResult already threw
It 'Validates the required version' {
    if (-not $dependency.ContainsKey('RequiredVersion')) {
        Set-ItResult -Skipped -Because 'No RequiredVersion to validate'
        return
    }
    Test-VersionConstraint -Version $dependency.RequiredVersion | Should -BeTrue
}
```

Prefer `-Skip:$condition` on `It`, `Context`, or `Describe` when the condition is known at
discovery time; reserve `Set-ItResult -Skipped` for conditions only known at runtime inside
the test body.

```powershell
# Good - a discovery-time condition uses the -Skip parameter
It 'Runs only on Windows' -Skip:(-not $IsWindows) {
    Get-Service | Should -Not -BeNullOrEmpty
}
```

`-Skip:` is evaluated during discovery, so its expression can only read state that exists at
discovery time: automatic variables, script-scope values, and `-ForEach` data bound by an
enclosing block. A `-Skip:` expression that reads a variable assigned in `BeforeAll` sees
`$null`, because `BeforeAll` does not run until execution. The test then skips
unconditionally, and a skipped test reads as a passing build.

```powershell
# Bad - $expectedTracks is assigned in BeforeAll, so -Skip: sees $null and always skips
BeforeAll {
    $expectedTracks = Get-ExpectedTrackCount
}

It 'Reports the expected track count' -Skip:($null -eq $expectedTracks) {
    (Get-Album -Name 'Example').Tracks.Count | Should -Be $expectedTracks
}
```

`$_` inside a `-Skip:` expression is bound by an *enclosing* `Context` or `Describe`
`-ForEach`, never by the `It`'s own `-ForEach`. PowerShell evaluates the `-Skip:` argument
before `It` receives its `-ForEach` collection, so on an `It`-level `-ForEach` the `$_` in
the skip condition is always `$null` and the condition skips every generated case, including
the ones that should have run. Put the `-ForEach` on an enclosing `Context` when the skip
condition needs to read the current item.

Measured on Pester 6.1.0 with two cases, one of which should run: the `It`-level form skipped
both, and moving `-ForEach` to the enclosing `Context` correctly ran one and skipped the other.

```powershell
# Good - -ForEach on the enclosing Context, so $_ is bound when -Skip: is evaluated
BeforeDiscovery {
    $albums = @(
        @{ Name = 'First'; ExpectedTracks = 9 }
        @{ Name = 'Second'; ExpectedTracks = $null }
    )
}

Describe 'Get-Album' {
    Context 'Album <_.Name>' -ForEach $albums {
        It 'Reports the expected track count' -Skip:($null -eq $_.ExpectedTracks) {
            (Get-Album -Name $_.Name).Tracks.Count | Should -Be $_.ExpectedTracks
        }
    }
}

# Bad - $_ is not bound yet on the It block's own -ForEach, so every case skips
Describe 'Get-Album' {
    It 'Reports the expected track count' -ForEach $albums -Skip:($null -eq $_.ExpectedTracks) {
        (Get-Album -Name $_.Name).Tracks.Count | Should -Be $_.ExpectedTracks
    }
}
```

Compare against `$null` explicitly in skip conditions instead of relying on truthiness.
`-not 0` is `$true`, so a legitimately configured `0` silently skips the test that was meant
to verify it.

```powershell
# Good - only a missing value skips
Context 'Case <_.Name>' -ForEach $cases {
    It 'Honors the retry limit' -Skip:($null -eq $_.RetryLimit) {
        (Get-RetryPolicy).Limit | Should -Be $_.RetryLimit
    }
}

# Bad - a configured RetryLimit of 0 skips too
Context 'Case <_.Name>' -ForEach $cases {
    It 'Honors the retry limit' -Skip:(-not $_.RetryLimit) {
        (Get-RetryPolicy).Limit | Should -Be $_.RetryLimit
    }
}
```

### Pester Version Pinning

This rule is specific to Pester. Pin other dependencies normally.

Never pin Pester itself to an exact version in a dependency manifest such as `*.depend.psd1`;
use `Version = 'latest'`. Pester 6 runs discovery for each test file separately, and resolving
`Describe` triggers PowerShell module autoloading. Autoloading always selects the highest
installed version, overriding whatever version was explicitly imported beforehand. A pin below
the version already baked into the CI runner image therefore can never be honored, and the run
fails during discovery:

```text
Could not load file or assembly 'Pester, Version=6.0.1.0'. Assembly with same name is already loaded
```

This was observed twice on hosted runners: one module repository pinned `6.0.1` against an
image carrying `6.1.0` and all 19 of its test files failed to run, and another repository's CI
was red for eight days for the same reason.

The rule governs the Pester version the suite itself runs on. A deliberate side-by-side compatibility
matrix is the exception: a repository that verifies its code against more than one Pester major
installs those extra versions on purpose, from a manifest that is installed but never imported,
and selects one explicitly inside a separate process. Autoloading never competes with that pin,
because a version is already imported by the time discovery runs. Keep the exact pins in an
install-only manifest, and keep `latest` for the version the suite itself runs on.

```powershell
# Good - always resolve whatever Pester the runner already has
@{
    Pester = @{
        Version = 'latest'
    }
}

# Bad - a pin below the runner's installed version can never win against autoloading
@{
    Pester = @{
        Version = '6.0.1'
    }
}
```

`Version = 'latest'` does cost reproducibility, and a new Pester release can land in a build
that was green yesterday. That trade-off is real, but for Pester there is no alternative that
works: an exact pin below the installed version cannot be honored however it is expressed.
`Import-Module -RequiredVersion` does not rescue it either, because autoloading re-resolves
`Describe` for every test file during discovery and picks the highest installed version
regardless of what was imported first. The only way to make a lower pin stick is to remove the
higher version from the machine before discovery starts, which a dependency manifest cannot
express. The real choice is between a build that resolves the newest Pester and a build that
does not run at all.

### Data-Driven Tests with -ForEach

An empty or `$null` `-ForEach` collection throws in Pester 6; Pester 5 silently generated no
tests instead. The throw happens during discovery, so it kills the whole container, and a
container that dies during discovery does not increment `FailedCount`. The build stays green
while every test in that file silently disappears.

Add `-AllowNullOrEmptyForEach` only to collections that can legitimately be empty. Leave it off
wherever an empty collection means something upstream is broken - there the throw is the signal
that is wanted.

```powershell
# Good - an optional set of extra cases may legitimately be empty
Describe 'Optional case' -ForEach $optionalCase -AllowNullOrEmptyForEach {
    It 'Runs when the case exists' {
        $_ | Should -Not -BeNullOrEmpty
    }
}

# Bad - hides a glob that matched no public functions at all
Describe 'Public function' -ForEach $publicFunction -AllowNullOrEmptyForEach {
    It 'Has comment-based help' {
        Get-Help -Name $_.Name | Should -Not -BeNullOrEmpty
    }
}
```

### Gating the Build on Pester Results

Set `Run.PassThru = $true` before gating on anything. With `-Configuration` and no `PassThru`,
`Invoke-Pester` returns nothing at all, so `$testResult` is `$null`, every gate below reads
`$null` as `0`, and the build passes unconditionally - the exact failure this section exists to
prevent.

Gate the build on `$testResult.FailedContainersCount`, not on filtering `Containers` by
`Passed`. A container that died during discovery still reports `Passed = $true`, so the obvious
filter matches nothing and silently reproduces the very failure it was written to catch.

Gate on `FailedBlocksCount` as well. `FailedCount` counts failed tests, and a `BeforeAll` or
`AfterAll` that throws is not a test. An `AfterAll` failure is the clearest case: its tests have
already passed, so the run reports `FailedCount = 0` and `FailedContainersCount = 0` while
`FailedBlocksCount = 1`. Without that gate a broken teardown ships green.

Also assert that tests actually ran, using `PassedCount + FailedCount`. `TotalCount` includes
tests that never ran, and skipped tests report `Executed = $true` and are not counted in
`NotRunCount`, so only passed plus failed distinguishes a suite that ran from one that did not.

```powershell
# Good - catches failed tests, broken setup/teardown, dead containers, and an empty run
$pesterConfiguration = New-PesterConfiguration
$pesterConfiguration.Run.Path = './tests'
$pesterConfiguration.Run.PassThru = $true

$testResult = Invoke-Pester -Configuration $pesterConfiguration
if ($testResult.FailedCount -gt 0) {
    throw "$($testResult.FailedCount) test(s) failed"
}

if ($testResult.FailedBlocksCount -gt 0) {
    throw "$($testResult.FailedBlocksCount) block(s) failed in setup or teardown"
}

if ($testResult.FailedContainersCount -gt 0) {
    throw "$($testResult.FailedContainersCount) container(s) failed during discovery"
}

if (($testResult.PassedCount + $testResult.FailedCount) -eq 0) {
    throw 'No tests executed'
}

# Bad - without Run.PassThru, Invoke-Pester returns $null and every gate below is a no-op
$testResult = Invoke-Pester -Configuration $pesterConfiguration

# Bad - a container that failed discovery still reports Passed = $true, so this matches nothing
$failedContainer = $testResult.Containers | Where-Object { -not $_.Passed }
if ($failedContainer) {
    throw 'Container failure'
}

# Bad - TotalCount includes tests that never ran, so it hides an empty run
if ($testResult.TotalCount -eq 0) {
    throw 'No tests executed'
}
```

`Set-ItResult -Inconclusive` interacts with the last gate. An inconclusive test executes but
lands in `InconclusiveCount` without incrementing `PassedCount` or `FailedCount`, so a suite
whose tests are all inconclusive reports `0 + 0` and trips the "No tests executed" check even
though it ran. Where inconclusive results are an expected outcome, include `InconclusiveCount`
in the sum; where they are not, leave it out so an all-inconclusive suite is caught.

### InModuleScope Placement

Put `InModuleScope` inside the `Context` or `It` that needs it; never wrap it around `Describe`
or `It`. Pester's own documentation advises against that enclosing placement. A top-level
`InModuleScope` is file-scope code, so it runs during discovery rather than execution -- and
because it requires the module to be loaded already, the `Import-Module` that satisfies it has
to sit at file scope too, where it also runs during discovery. Combined with Pester 6
discovering each test file separately, those discovery-time imports accumulate across files
until a later file's discovery hard-errors:

```text
Multiple script or manifest modules named 'ExampleModule' are currently loaded
```

Prefer the documented `InModuleScope -ModuleName <Name> -ScriptBlock { }` form inside the block
that needs module-internal access. `InModuleScope` requires the module to be loaded already -
otherwise the test fails with `No modules named 'X' are currently loaded` - so import it in
`BeforeAll`, which runs during execution rather than discovery.

```powershell
# Good - the module loads during execution, inside the block that needs it
Describe 'Get-Thing' {
    BeforeAll {
        Import-Module 'ExampleModule'
    }

    It 'Calls the private helper' {
        InModuleScope -ModuleName 'ExampleModule' -ScriptBlock {
            Get-Thing -Name 'example' | Should -Not -BeNullOrEmpty
        }
    }
}

# Bad - runs during discovery, and needs a file-scope import that runs during discovery too
InModuleScope 'ExampleModule' {
    Describe 'Get-Thing' {
        It 'Calls the private helper' {
            Get-Thing -Name 'example' | Should -Not -BeNullOrEmpty
        }
    }
}
```

### Matching Test Files Cross-Platform

`Get-ChildItem -Filter` is case-sensitive on Linux and case-insensitive on Windows. A build
script that collects test files with `-Filter` therefore finds them on Windows runners and
silently finds none on Linux ones, which reads as a passing build with zero tests. Match on
`Where-Object` with `-like`, which is case-insensitive on every platform.

```powershell
# Good - matches on Windows and Linux runners alike
$testFiles = Get-ChildItem -Path $testPath -Recurse -File |
    Where-Object { $_.Name -like '*.Tests.ps1' }

# Bad - case-sensitive on Linux, so 'Example.tests.ps1' is never found there
$testFiles = Get-ChildItem -Path $testPath -Recurse -File -Filter '*.Tests.ps1'
```
