#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs the vendor update tool (Dell Command | Update, HP Image Assistant or Lenovo Commercial
    Vantage with SU Helper) and applies all available updates (BIOS, firmware, drivers) silently,
    WITHOUT restarting the computer.

.DESCRIPTION
    DEPLOYMENT RUN (script started from SCCM / a share / USB, i.e. not from the saved copy)
      - The real BIOS password must be filled in below and the vendor installers must be next to the script.
      - Locks C:\ProgramData\Manufacturer-Updates to SYSTEM + Administrators.
      - Stores the BIOS password there (DPAPI, machine-bound) and saves a copy of this script WITHOUT the
        password. Lenovo's tools take no BIOS password, so Lenovo machines do not use it.
      - Registers a daily SYSTEM task that runs the saved copy, then runs the updates once right away.

    SCHEDULED RUNS (saved copy)
      - Only do work when the last successful run is older than 14 days, or when an earlier run was
        deferred (no AC power / battery under 50%, vendor tool busy, restart pending). Deferred runs
        are retried on the next daily trigger.
      - Use -Force to ignore the "not due yet" check when starting the saved copy by hand.

    No restart is ever initiated. A pending restart is logged (and tracked in a marker file).

.PARAMETER Force
    Run even if the last successful run is less than 14 days old (saved copy only).

.EXAMPLE
    .\UpdateFirmware.ps1

    Deployment run: stores the password, saves the copy, registers the task and applies updates.

.EXAMPLE
    & 'C:\ProgramData\Manufacturer-Updates\UpdateFirmware.ps1' -Force

    Runs the saved copy by hand even though the last successful run is less than 14 days old.
#>
[CmdletBinding()]
param(
    [Parameter()]
    [switch]
    $Force
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName 'System.Security'

# ----------------------------------------------------------------------------------------------
# Settings
# ----------------------------------------------------------------------------------------------
$computerName = $env:COMPUTERNAME
$logFolderPath = 'C:\Temp'
# The only log file that this script writes and the only file that it copies to the share. Above
# $logMaximumBytes only its newest $logKeptLineCount lines are kept.
$logPath = Join-Path -Path $logFolderPath -ChildPath "$computerName-UpdateFirmware.log"
$logMaximumBytes = 5MB
$logKeptLineCount = 5000
$networkLogFolderPath = '\\hus.fi\hussccmfs\Mediacenter\Siirto\WilleS\PS\CoreSisu\Logs'
$permanentFolderPath = 'C:\ProgramData\Manufacturer-Updates'
$permanentScriptPath = Join-Path -Path $permanentFolderPath -ChildPath 'UpdateFirmware.ps1'
$restartMarkerPath = Join-Path -Path $permanentFolderPath -ChildPath 'FirmwareRestartPending.json'
$lastSuccessPath = Join-Path -Path $permanentFolderPath -ChildPath 'LastSuccess.txt'
$biosPasswordPath = Join-Path -Path $permanentFolderPath -ChildPath 'bios.dat'
$dellPasswordFolderPath = Join-Path -Path $permanentFolderPath -ChildPath 'DellPwd'
$hpiaFolderPath = Join-Path -Path $permanentFolderPath -ChildPath 'HPIA'
$hpWorkFolderPath = Join-Path -Path $permanentFolderPath -ChildPath 'HPIA-Work'
$sourceScriptPath = $PSCommandPath
$sourceFolderPath = $PSScriptRoot

# Only the $biosPassword line may contain the real password; the saved copy gets the placeholder back.
# Single quotes: nothing in the password is expanded. Write a ' inside the password as ''.
$biosPasswordPlaceholder = '<BIOS_PASSWORD>'
$biosPassword = '<BIOS_PASSWORD>'

$dellInstallerName = 'Dell_Command_Update_5.7.2.EXE'
$hpInstallerName = 'HP_Image-Assistant_5.3.4.exe'
$lenovoPackageFolderName = 'LenovoCommercialVantage'
$lenovoInstallerName = 'VantageInstaller.exe'
# ThinInstaller = the Vantage service, add-ins and SU Helper without the Vantage app.
$lenovoInstallArguments = 'Install -ThinInstaller'
$lenovoSuHelperSetupRelativePath = 'SystemUpdate\SuHelperSetup.exe'
$lenovoAppxNames = @(
    'E046963F.LenovoCompanion'
    'E046963F.LenovoCompanionBeta'
    'E046963F.LenovoSettingsforEnterprise'
)
$lenovoUpdateToolNames = @('Lenovo System Update', 'Lenovo Now', 'Lenovo Service Bridge')
$suHelperPath = Join-Path -Path $env:ProgramFiles -ChildPath 'Lenovo\SUHelper\suhelper.exe'
$lenovoServiceName = 'LenovoVantageService'
# VantageInstaller.exe returns while this process still installs or removes Vantage.
$lenovoInstallerHelperName = 'Lenovo.Vantage.InstallerHelper'
$lenovoInstallerHelperMinutes = 30
# How long to wait for the Vantage service to disappear after 'Uninstall -Vantage'.
$lenovoUninstallMinutes = 10
# The System Update add-in's own auto-update triggers: weekly, monthly and once after installation.
$lenovoScheduledTaskPath = '\Lenovo\Vantage\Schedule\'
$lenovoScheduledTaskNames = @(
    'LenovoSystemUpdateAddin_WeeklyTask'
    'LenovoSystemUpdateAddin_TVSUUpdateTask'
    'LenovoSystemUpdateAddin_TVSUUpdateTask_Once'
)
$lenovoSessionPath = Join-Path -Path $env:ProgramData -ChildPath (
    'Lenovo\Vantage\AddinData\LenovoSystemUpdateAddin\session'
)
$lenovoUpdateSchedulePath = Join-Path -Path $lenovoSessionPath -ChildPath 'UpdateSchedule.xml'
$lenovoFileLoggerPath = 'HKLM:\SOFTWARE\WOW6432Node\Lenovo\VantageService\FileLogger'
# $true = a pending BIOS package on a BitLocker machine suspends BitLocker for one restart so it can be
# installed (BitLocker resumes after that restart). $false = BIOS packages are excluded from the update,
# no BIOS row counts as pending and BitLocker is never touched. The scan runs in both cases.
$lenovoSuspendBitLockerForBios = $true
# SU Helper returns within seconds while the add-in goes on working. The add-in's own log (a new file each
# time it starts) holds one start line and one end line per session. The script polls that log every
# $lenovoSessionPollSeconds, gives up after $lenovoSessionStartMinutes when no session has started and
# after the scan or update wait limit when it has not ended. Only the poll count is used, not the clock.
$lenovoSessionStartText = 'SystemUpdate_DoAutoUpdate auto update start!'
$lenovoSessionEndText = 'SystemUpdate_DoAutoUpdate auto update end!'
# The same log names the proxy that the add-in uses.
$lenovoProxyPattern = 'Proxy connection found:(https?://\S+)'
$lenovoSessionPollSeconds = 10
$lenovoSessionStartMinutes = 5
# While a session runs, the log says so this often. A silent log looks like a stopped script.
$lenovoSessionReportMinutes = 5
$lenovoScanMinutes = 30
$lenovoUpdateMinutes = 120
# SU Helper reboot types that are allowed (reported, never performed) and the package types without BIOS.
$lenovoRebootTypes = '0,3,5'
$lenovoNonBiosPackageTypes = '0,1,2,4'
# SU Helper exit code for "another update is running": retry later.
$lenovoBusyExitCode = 2
# SU Helper exit code for a parameter error: nothing was installed, so the run fails.
$lenovoParameterErrorExitCode = 1
$lenovoUpdateClassNames = @('Lenovo_Updates', 'LenovoUpdates')
$lenovoLogSourcePath = Join-Path -Path $env:ProgramData -ChildPath 'Lenovo\Vantage\Logs'
# Status values in Lenovo_Updates, and the reboot types in UpdateTaskList.xml.
$lenovoFailedStatusPattern = 'Fail|Timeout|NotExist'
$lenovoInstalledStatusPattern = '^(Already)?Installed|^InstallSuccess|^Success'
$lenovoNotApplicableStatus = 'NotApplicable'
$lenovoForcedRestartType = 'RebootForced'
$lenovoNoRestartType = 'NoRebootRequired'
# The reboot types that SU Helper is told to install (-reboottype 0,3,5): none, requested and delayed. A
# package of one of these that is still not installed after the update session is retried.
$lenovoInstallableRestartTypes = @('NoRebootRequired', 'RebootRequested', 'RebootDelayed')
$lenovoRestartStatusPattern = 'Reboot|Restart'
$lenovoBiosTitlePattern = 'BIOS|UEFI'
# A BIOS that forces a restart is staged with Lenovo's own WINUPTP -s, so that it completes when the
# user restarts. WINUPTP exit codes: staged, staged but unconfirmed, restart first, rejected.
$lenovoBiosFolderPath = Join-Path -Path $permanentFolderPath -ChildPath 'LenovoBios'
$lenovoBiosMarkerPath = Join-Path -Path $permanentFolderPath -ChildPath 'LenovoBiosStaged.json'
$lenovoDownloadRoot = 'https://download.lenovo.com/'
$lenovoBiosStagedExitCodes = @(0, 14, 3010)
$lenovoBiosUnconfirmedExitCodes = @(1, 2)
$lenovoBiosRestartFirstExitCode = 13
$lenovoBiosRejectedExitCodes = @(3, 4, 5, 6, 7, 8, 9, 10, 11)
# WINUPTP writes its own log next to itself; this many of its last lines go to the log of this script.
$lenovoBiosLogLineCount = 30
$dcuPath = Join-Path -Path $env:SystemDrive -ChildPath 'Program Files\Dell\CommandUpdate\dcu-cli.exe'
$dcuMinimumVersion = [version]'5.7.2'
# 'enable' = BIOS updates are installed on BitLocker machines (BitLocker stays suspended until the next
# restart). 'disable' = DCU silently skips BIOS updates.
$dellAutoSuspendBitLocker = 'enable'
# DCU busy / another instance / service updating: retry later.
$dellTransientCodes = @(6, 3003, 3004, 3005)
# Require a valid Authenticode signature from Dell / HP on the installers.
$enforceInstallerSignature = $true

$taskName = 'ManufacturerFirmwareUpdates'
$previousTaskName = 'ManufacturerFirmwareUpdates-Weekly'
$updateIntervalDays = 14

$script:exitCode = 0
$script:vendorRestartRequired = $false
$script:retryNeeded = $false
$script:skipLogCopy = $false
$script:isDeploymentRun = $true
$script:passwordProvided = $false

# ----------------------------------------------------------------------------------------------
# Logging
# ----------------------------------------------------------------------------------------------


function Write-UpdateLog {
    <#
    .SYNOPSIS
    Appends a timestamped line to the local update log.

    .DESCRIPTION
    All script output goes through this function; nothing is written to the console, because the
    script normally runs as a SYSTEM scheduled task.

    .PARAMETER Level
    Severity of the entry: INFO, WARNING or ERROR.

    .PARAMETER Message
    The text to log.

    .EXAMPLE
    Write-UpdateLog -Level 'INFO' -Message 'Started.'
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('INFO', 'WARNING', 'ERROR')]
        [string]
        $Level,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Message
    )

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $logLine = '{0} [{1}] {2}' -f $timestamp, $Level, $Message
    Add-Content -LiteralPath $logPath -Value $logLine -Encoding 'UTF8' -ErrorAction 'Continue'
}


function Limit-UpdateLog {
    <#
    .SYNOPSIS
    Shortens the local log when it has grown too large.

    .DESCRIPTION
    When the log is larger than $logMaximumBytes, only its newest $logKeptLineCount lines are kept. They
    stay in the same file, so there is never a second log file.

    .EXAMPLE
    Limit-UpdateLog
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if (-not (Test-Path -LiteralPath $logPath -PathType 'Leaf')) {
        return
    }
    if ((Get-Item -LiteralPath $logPath).Length -le $logMaximumBytes) {
        return
    }
    $newestLines = @(Get-Content -LiteralPath $logPath -Tail $logKeptLineCount -Encoding 'UTF8')
    Set-Content -LiteralPath $logPath -Value $newestLines -Encoding 'UTF8'
}


function Copy-UpdateLog {
    <#
    .SYNOPSIS
    Copies the local log to the network log share.

    .DESCRIPTION
    Copies only $logPath, never a log or a report of a vendor tool. Does nothing when the run was not
    due. A missing share or a failed copy is logged as a warning and never fails the run.

    .EXAMPLE
    Copy-UpdateLog
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:skipLogCopy) {
        return
    }

    try {
        if (-not (Test-Path -LiteralPath $networkLogFolderPath)) {
            Write-UpdateLog -Level 'WARNING' -Message "Network log folder is unavailable: $networkLogFolderPath"
            return
        }

        Write-UpdateLog -Level 'INFO' -Message "Copying the log to $networkLogFolderPath"
        Copy-Item -LiteralPath $logPath -Destination $networkLogFolderPath -Force -ErrorAction 'Stop'
        Write-UpdateLog -Level 'INFO' -Message 'Log copy completed; this confirmation is recorded locally.'
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'WARNING' -Message "Log copy failed: $($errorRecord.Exception.Message)"
    }
}

# ----------------------------------------------------------------------------------------------
# Process helper (with timeout)
# ----------------------------------------------------------------------------------------------


function Invoke-NativeProcess {
    <#
    .SYNOPSIS
    Runs an external program, waits for it with a timeout and checks its exit code.

    .DESCRIPTION
    Kills the whole process tree when the timeout expires. Throws when the exit code is not in
    AllowedExitCodes; otherwise returns the exit code so the caller can act on it.

    .PARAMETER FilePath
    The program to run.

    .PARAMETER ArgumentList
    The complete command line arguments, as one string.

    .PARAMETER Description
    A short description used in log entries and error messages.

    .PARAMETER AllowedExitCodes
    Exit codes that count as success. Defaults to 0 only.

    .PARAMETER TimeoutMinutes
    How long to wait before the process tree is killed. Defaults to 60.

    .PARAMETER WorkingDirectory
    The folder the program starts in. When it is not given, the program starts in the caller's
    current folder, as before.

    .EXAMPLE
    Invoke-NativeProcess -FilePath $dcuPath -ArgumentList '/scan -silent' -Description 'Dell update scan'

    .OUTPUTS
    System.Int32
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $FilePath,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ArgumentList,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Description,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [int[]]
        $AllowedExitCodes = @(0),

        [Parameter()]
        [ValidateRange(1, 1440)]
        [double]
        $TimeoutMinutes = 60,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $WorkingDirectory
    )

    Write-UpdateLog -Level 'INFO' -Message "Starting: $Description"
    $startProcessParameters = @{
        FilePath     = $FilePath
        ArgumentList = $ArgumentList
        PassThru     = $true
        NoNewWindow  = $true
        ErrorAction  = 'Stop'
    }
    if ($PSBoundParameters.ContainsKey('WorkingDirectory')) {
        $startProcessParameters['WorkingDirectory'] = $WorkingDirectory
    }
    $process = Start-Process @startProcessParameters
    # Cache the handle so ExitCode stays readable after the process exits.
    $null = $process.Handle

    $timeoutMilliseconds = [int]($TimeoutMinutes * 60 * 1000)
    if (-not $process.WaitForExit($timeoutMilliseconds)) {
        & taskkill.exe /PID $process.Id /T /F | Out-Null
        throw "$Description timed out after $TimeoutMinutes minutes and was stopped: $FilePath"
    }
    $process.WaitForExit()

    $processExitCode = $process.ExitCode
    if ($processExitCode -in $AllowedExitCodes) {
        Write-UpdateLog -Level 'INFO' -Message "$Description completed with exit code $processExitCode"
        return $processExitCode
    }

    throw "$Description failed with exit code ${processExitCode}: $FilePath"
}

# ----------------------------------------------------------------------------------------------
# Secrets, permissions, signatures
# ----------------------------------------------------------------------------------------------


function Protect-Secret {
    <#
    .SYNOPSIS
    Encrypts a string with DPAPI (LocalMachine scope) and returns it as Base64.

    .DESCRIPTION
    The SYSTEM task and an administrator can both decrypt the result; a copy taken to another
    computer cannot. The real protection is the folder ACL (SYSTEM + Administrators only).

    .PARAMETER PlainText
    The secret to encrypt.

    .EXAMPLE
    Protect-Secret -PlainText $biosPassword

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $PlainText
    )

    $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($PlainText)
    $protectionScope = [System.Security.Cryptography.DataProtectionScope]::LocalMachine
    $protectedBytes = [System.Security.Cryptography.ProtectedData]::Protect($plainBytes, $null, $protectionScope)
    return [Convert]::ToBase64String($protectedBytes)
}


function Unprotect-Secret {
    <#
    .SYNOPSIS
    Decrypts a Base64 string produced by Protect-Secret.

    .PARAMETER ProtectedText
    The Base64 DPAPI blob to decrypt.

    .EXAMPLE
    Unprotect-Secret -ProtectedText (Get-Content -LiteralPath $biosPasswordPath -Raw)

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ProtectedText
    )

    $protectedBytes = [Convert]::FromBase64String($ProtectedText)
    $protectionScope = [System.Security.Cryptography.DataProtectionScope]::LocalMachine
    $plainBytes = [System.Security.Cryptography.ProtectedData]::Unprotect($protectedBytes, $null, $protectionScope)
    return [System.Text.Encoding]::UTF8.GetString($plainBytes)
}


function Set-LockedFolderAcl {
    <#
    .SYNOPSIS
    Removes inherited permissions from a folder and grants full control to SYSTEM and Administrators only.

    .DESCRIPTION
    Uses SIDs instead of names so this works on localized Windows:
    S-1-5-18 = SYSTEM, S-1-5-32-544 = Administrators.

    .PARAMETER Path
    The folder to lock down.

    .EXAMPLE
    Set-LockedFolderAcl -Path 'C:\ProgramData\Manufacturer-Updates'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path
    )

    if (-not $PSCmdlet.ShouldProcess($Path, 'Restrict access to SYSTEM and Administrators')) {
        return
    }

    & icacls.exe $Path /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to restrict permissions on $Path (icacls exit code $LASTEXITCODE)."
    }
}


function Test-InstallerSignature {
    <#
    .SYNOPSIS
    Throws unless an installer has a valid Authenticode signature from the expected signer.

    .DESCRIPTION
    Only logs a warning when $enforceInstallerSignature is turned off in the settings.

    .PARAMETER Path
    The installer to check.

    .PARAMETER SignerPattern
    A regular expression the signer certificate subject must match.

    .EXAMPLE
    Test-InstallerSignature -Path $dellInstallerPath -SignerPattern 'Dell'
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SignerPattern
    )

    $installerName = Split-Path -Path $Path -Leaf
    if (-not $enforceInstallerSignature) {
        Write-UpdateLog -Level 'WARNING' -Message (
            "Signature check skipped for $installerName (disabled in settings)."
        )
        return
    }

    $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction 'Stop'
    $signerSubject = $signature.SignerCertificate.Subject
    if ($signature.Status -ne 'Valid' -or $signerSubject -notmatch $SignerPattern) {
        throw (
            "Installer signature check failed for ${Path}: " +
            "status '$($signature.Status)', signer '$signerSubject'."
        )
    }
    Write-UpdateLog -Level 'INFO' -Message "Signature verified for ${installerName}: $signerSubject"
}


function Resolve-InstallerPath {
    <#
    .SYNOPSIS
    Finds a vendor installer in the permanent folder or next to the script.

    .PARAMETER FileName
    The installer's file name.

    .PARAMETER Label
    The product name used in the error message.

    .EXAMPLE
    Resolve-InstallerPath -FileName $hpInstallerName -Label 'HP Image Assistant'

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $FileName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Label
    )

    $candidatePaths = @(Join-Path -Path $permanentFolderPath -ChildPath $FileName)
    if ($sourceFolderPath) {
        $candidatePaths += Join-Path -Path $sourceFolderPath -ChildPath $FileName
    }
    foreach ($candidatePath in $candidatePaths) {
        if (Test-Path -LiteralPath $candidatePath -PathType 'Leaf') {
            return $candidatePath
        }
    }

    throw "$Label installer ($FileName) not found in $permanentFolderPath or next to the script."
}


function Resolve-LenovoPackagePath {
    <#
    .SYNOPSIS
    Finds the Lenovo Commercial Vantage package folder.

    .DESCRIPTION
    Returns the folder in the permanent folder if its installer exists there, otherwise the folder next
    to the script if its installer exists there.

    .EXAMPLE
    Resolve-LenovoPackagePath

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $candidateRootPaths = @($permanentFolderPath)
    if ($sourceFolderPath) {
        $candidateRootPaths += $sourceFolderPath
    }
    foreach ($candidateRootPath in $candidateRootPaths) {
        $packagePath = Join-Path -Path $candidateRootPath -ChildPath $lenovoPackageFolderName
        $installerPath = Join-Path -Path $packagePath -ChildPath $lenovoInstallerName
        if (Test-Path -LiteralPath $installerPath -PathType 'Leaf') {
            return $packagePath
        }
    }

    throw (
        "Lenovo package folder ($lenovoPackageFolderName) not found in $permanentFolderPath " +
        'or next to the script.'
    )
}


function Initialize-BiosPassword {
    <#
    .SYNOPSIS
    Stores the BIOS password on a deployment run, or checks that a stored one exists.

    .DESCRIPTION
    When the script contains the real password, it is saved DPAPI-encrypted in the restricted folder
    and the Dell encrypted-password cache is cleared so it is regenerated. Otherwise a stored password
    must already exist.

    .EXAMPLE
    Initialize-BiosPassword
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param()

    if ($script:passwordProvided) {
        if ($PSCmdlet.ShouldProcess($biosPasswordPath, 'Store the BIOS password')) {
            $setPasswordParameters = @{
                LiteralPath = $biosPasswordPath
                Value       = Protect-Secret -PlainText $biosPassword
                Encoding    = 'ASCII'
                ErrorAction = 'Stop'
            }
            Set-Content @setPasswordParameters
            Remove-DellPasswordCache
            Write-UpdateLog -Level 'INFO' -Message (
                'BIOS password stored (machine-bound DPAPI) in the restricted folder.'
            )
        }
    }
    elseif (-not (Test-Path -LiteralPath $biosPasswordPath -PathType 'Leaf')) {
        throw (
            "No stored BIOS password found ($biosPasswordPath). " +
            'Run the deployment copy of the script (with the real password) once on this computer.'
        )
    }
}


function Get-BiosPassword {
    <#
    .SYNOPSIS
    Returns the stored BIOS password in plain text.

    .EXAMPLE
    Get-BiosPassword

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $protectedText = (Get-Content -LiteralPath $biosPasswordPath -Raw -ErrorAction 'Stop').Trim()
    return Unprotect-Secret -ProtectedText $protectedText
}


function Remove-DellPasswordCache {
    <#
    .SYNOPSIS
    Deletes the cached Dell encrypted-password file and its key.

    .EXAMPLE
    Remove-DellPasswordCache
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param()

    if (-not (Test-Path -LiteralPath $dellPasswordFolderPath)) {
        return
    }

    if ($PSCmdlet.ShouldProcess($dellPasswordFolderPath, 'Remove cached Dell encrypted-password files')) {
        Remove-Item -LiteralPath $dellPasswordFolderPath -Recurse -Force -ErrorAction 'Stop'
        Write-UpdateLog -Level 'INFO' -Message 'Removed cached Dell encrypted-password files.'
    }
}


function Get-DellEncryptedPasswordArgument {
    <#
    .SYNOPSIS
    Returns the dcu-cli arguments that pass the BIOS password as an encrypted-password file.

    .DESCRIPTION
    Generates the Dell encrypted-password file ONCE (inside the restricted folder) and reuses it on
    later runs, so the plaintext BIOS password only appears on a command line when the file is
    created. The encryption key is stored DPAPI-protected next to it.

    .EXAMPLE
    $applyArguments += Get-DellEncryptedPasswordArgument

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $encryptedPasswordFilePath = Join-Path -Path $dellPasswordFolderPath -ChildPath 'encryptedPassword.txt'
    $keyFilePath = Join-Path -Path $dellPasswordFolderPath -ChildPath 'encryptionKey.dat'

    $cacheIsComplete = (
        (Test-Path -LiteralPath $encryptedPasswordFilePath -PathType 'Leaf') -and
        (Test-Path -LiteralPath $keyFilePath -PathType 'Leaf')
    )
    if (-not $cacheIsComplete) {
        Remove-DellPasswordCache
        New-Item -ItemType 'Directory' -Path $dellPasswordFolderPath -Force | Out-Null

        $plainPassword = Get-BiosPassword
        if ($plainPassword.Contains('"')) {
            throw 'The BIOS password contains a double quote, which cannot be passed safely to dcu-cli.'
        }

        $newKey = 'Aa1' + [guid]::NewGuid().ToString('N').Substring(0, 16)
        $generateArguments = (
            '/generateEncryptedPassword -encryptionKey="{0}" -password="{1}" -outputPath="{2}"' -f
            $newKey, $plainPassword, $dellPasswordFolderPath
        )
        $generateParameters = @{
            FilePath       = $dcuPath
            ArgumentList   = $generateArguments
            Description    = 'Dell encrypted BIOS password generation'
            TimeoutMinutes = 10
        }
        Invoke-NativeProcess @generateParameters | Out-Null
        if (-not (Test-Path -LiteralPath $encryptedPasswordFilePath -PathType 'Leaf')) {
            throw "Dell did not create the expected encrypted password file: $encryptedPasswordFilePath"
        }

        $setKeyParameters = @{
            LiteralPath = $keyFilePath
            Value       = Protect-Secret -PlainText $newKey
            Encoding    = 'ASCII'
            ErrorAction = 'Stop'
        }
        Set-Content @setKeyParameters
    }

    $protectedKey = (Get-Content -LiteralPath $keyFilePath -Raw -ErrorAction 'Stop').Trim()
    $key = Unprotect-Secret -ProtectedText $protectedKey
    return ' -encryptedPasswordFile="{0}" -encryptionKey="{1}"' -f $encryptedPasswordFilePath, $key
}

# ----------------------------------------------------------------------------------------------
# Power / restart checks
# ----------------------------------------------------------------------------------------------


function Test-BiosUpdatePower {
    <#
    .SYNOPSIS
    Returns $true when it is safe to install BIOS updates: AC power connected and battery at least 50%.

    .DESCRIPTION
    A non-portable system without a battery passes. A portable system whose battery or AC status
    cannot be read fails, so the update is deferred.

    .EXAMPLE
    $powerReady = Test-BiosUpdatePower

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $batteryInfo = Get-CimInstance -ClassName 'Win32_Battery' -ErrorAction 'Stop'
    if (-not $batteryInfo) {
        $chassisTypes = (Get-CimInstance -ClassName 'Win32_SystemEnclosure' -ErrorAction 'Stop').ChassisTypes
        $portableChassisTypes = @(8, 9, 10, 14, 30, 31, 32)
        if ($chassisTypes | Where-Object { $_ -in $portableChassisTypes }) {
            Write-UpdateLog -Level 'WARNING' -Message (
                'BIOS update deferred: this is a portable system but its battery and AC status ' +
                'could not be read.'
            )
            return $false
        }

        Write-UpdateLog -Level 'INFO' -Message (
            'No battery detected on a non-portable system; BIOS power check considered satisfied.'
        )
        return $true
    }

    try {
        $batteryStatusParameters = @{
            Namespace   = 'root\wmi'
            ClassName   = 'BatteryStatus'
            ErrorAction = 'Stop'
        }
        $batteryPowerStatus = @(Get-CimInstance @batteryStatusParameters)
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'WARNING' -Message (
            "BIOS update deferred: unable to read AC power status. Details: $($errorRecord.Exception.Message)"
        )
        return $false
    }

    if (-not $batteryPowerStatus) {
        Write-UpdateLog -Level 'WARNING' -Message (
            'BIOS update deferred: battery is present but AC power status is unavailable.'
        )
        return $false
    }

    $minimumCharge = ($batteryInfo | Measure-Object -Property 'EstimatedChargeRemaining' -Minimum).Minimum
    $estimatedCharge = [int]$minimumCharge
    $isPluggedIn = [bool]($batteryPowerStatus | Where-Object { $_.Active -and $_.PowerOnline })
    if (-not $isPluggedIn) {
        Write-UpdateLog -Level 'WARNING' -Message (
            "BIOS update deferred: AC charger is not plugged in. Battery level: $estimatedCharge%."
        )
    }
    elseif ($estimatedCharge -lt 50) {
        Write-UpdateLog -Level 'WARNING' -Message (
            "BIOS update deferred: battery level is $estimatedCharge%; at least 50% is required."
        )
    }
    else {
        Write-UpdateLog -Level 'INFO' -Message (
            "BIOS power check satisfied: AC power connected and battery level is $estimatedCharge%."
        )
    }

    return ($isPluggedIn -and $estimatedCharge -ge 50)
}


function Write-BitLockerStatus {
    <#
    .SYNOPSIS
    Logs the BitLocker protection status of the system drive.

    .EXAMPLE
    Write-BitLockerStatus
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    try {
        $volume = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction 'Stop'
        Write-UpdateLog -Level 'INFO' -Message (
            "BitLocker on $($env:SystemDrive): protection $($volume.ProtectionStatus), " +
            "volume status $($volume.VolumeStatus)."
        )
        if ($volume.VolumeStatus -ne 'FullyDecrypted' -and $volume.ProtectionStatus -ne 'On') {
            Write-UpdateLog -Level 'WARNING' -Message (
                'BitLocker protection is not On. If a BIOS update was just installed it is suspended ' +
                'and only resumes after the restart.'
            )
        }
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'INFO' -Message (
            "BitLocker status could not be read: $($errorRecord.Exception.Message)"
        )
    }
}


function Test-PendingRestart {
    <#
    .SYNOPSIS
    Returns $true when a restart is pending; never restarts the computer.

    .DESCRIPTION
    Records a vendor restart request in the marker file, clears the marker once the computer has
    restarted since it was written, and checks the Windows pending-restart registry indicators.

    .PARAMETER VendorRestartRequired
    The vendor tool reported in this run that a restart is required.

    .EXAMPLE
    Test-PendingRestart -VendorRestartRequired:$script:vendorRestartRequired

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()]
        [switch]
        $VendorRestartRequired
    )

    $windowsRestartPending = $false
    $persistedVendorRestart = $false

    if ($VendorRestartRequired) {
        $restartMarker = [PSCustomObject]@{
            RequestedAt = (Get-Date).ToUniversalTime().ToString('o')
        }
        $restartMarker |
            ConvertTo-Json |
            Set-Content -LiteralPath $restartMarkerPath -Encoding 'UTF8' -ErrorAction 'Stop'
    }

    if (Test-Path -LiteralPath $restartMarkerPath -PathType 'Leaf') {
        try {
            $markerData = Get-Content -LiteralPath $restartMarkerPath -Raw -ErrorAction 'Stop' |
                ConvertFrom-Json -ErrorAction 'Stop'
            $requestedAtValue = $markerData.RequestedAt
            if ($requestedAtValue -is [datetime]) {
                $restartRequestedAt = $requestedAtValue.ToUniversalTime()
            }
            else {
                $parsedRequestedAt = [datetime]::Parse(
                    [string]$requestedAtValue,
                    [cultureinfo]::InvariantCulture,
                    [System.Globalization.DateTimeStyles]::RoundtripKind
                )
                $restartRequestedAt = $parsedRequestedAt.ToUniversalTime()
            }
            $operatingSystem = Get-CimInstance -ClassName 'Win32_OperatingSystem' -ErrorAction 'Stop'
            $lastBootAt = $operatingSystem.LastBootUpTime.ToUniversalTime()
            if ($restartRequestedAt -gt $lastBootAt) {
                $persistedVendorRestart = $true
            }
            else {
                Remove-Item -LiteralPath $restartMarkerPath -Force -ErrorAction 'Stop'
                Write-UpdateLog -Level 'INFO' -Message (
                    'A system restart occurred after the recorded firmware update; ' +
                    'cleared its pending-restart marker.'
                )
            }
        }
        catch {
            $errorRecord = $_
            $persistedVendorRestart = $true
            Write-UpdateLog -Level 'WARNING' -Message (
                'Could not validate the saved firmware restart marker; treating a restart as pending. ' +
                "Details: $($errorRecord.Exception.Message)"
            )
        }
    }

    $windowsUpdateKeyPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update'
    $componentBasedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
    $windowsUpdatePath = Join-Path -Path $windowsUpdateKeyPath -ChildPath 'RebootRequired'
    $sessionManagerPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'

    $componentBased = Get-ItemProperty -LiteralPath $componentBasedPath -ErrorAction 'SilentlyContinue'
    $windowsUpdate = Get-ItemProperty -LiteralPath $windowsUpdatePath -ErrorAction 'SilentlyContinue'
    $sessionManager = Get-ItemProperty -LiteralPath $sessionManagerPath -ErrorAction 'SilentlyContinue'
    $pendingFileRename = $sessionManager.PendingFileRenameOperations

    if ($componentBased -or $windowsUpdate -or $pendingFileRename) {
        $windowsRestartPending = $true
    }
    $vendorRestartPending = $VendorRestartRequired -or $persistedVendorRestart
    $pending = $vendorRestartPending -or $windowsRestartPending

    if ($pending) {
        $pendingSources = @()
        if ($vendorRestartPending) {
            $pendingSources += 'manufacturer update utility or saved firmware marker'
        }
        if ($windowsRestartPending) {
            $pendingSources += 'Windows pending-restart indicators'
        }
        Write-UpdateLog -Level 'WARNING' -Message (
            "A restart is pending according to $($pendingSources -join ' and '). " +
            'The computer was not restarted automatically.'
        )
        if ($vendorRestartPending) {
            if (Test-BiosUpdatePower) {
                Write-UpdateLog -Level 'INFO' -Message (
                    'AC power and battery requirements are satisfied for the pending firmware restart.'
                )
            }
            else {
                Write-UpdateLog -Level 'WARNING' -Message (
                    'The pending firmware restart should wait until AC power is connected and battery ' +
                    'charge is at least 50%.'
                )
            }
            Write-BitLockerStatus
        }
    }
    else {
        Write-UpdateLog -Level 'INFO' -Message 'No pending restart detected.'
    }

    return $pending
}

# ----------------------------------------------------------------------------------------------
# Scheduling / deployment
# ----------------------------------------------------------------------------------------------


function Test-UpdateDue {
    <#
    .SYNOPSIS
    Returns $true when updates should run now.

    .DESCRIPTION
    Always $true on a deployment run or with -Force. Otherwise $true when no successful run is
    recorded, the record cannot be read, or the last success is at least $updateIntervalDays old.

    .PARAMETER Force
    Treat updates as due regardless of the last successful run.

    .EXAMPLE
    Test-UpdateDue -Force:$Force

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()]
        [switch]
        $Force
    )

    if ($Force -or $script:isDeploymentRun) {
        return $true
    }

    if (-not (Test-Path -LiteralPath $lastSuccessPath -PathType 'Leaf')) {
        return $true
    }

    try {
        $lastSuccessText = (Get-Content -LiteralPath $lastSuccessPath -Raw -ErrorAction 'Stop').Trim()
        $parsedLastSuccess = [datetime]::Parse(
            $lastSuccessText,
            [cultureinfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::RoundtripKind
        )
        $lastSuccess = $parsedLastSuccess.ToUniversalTime()
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'WARNING' -Message (
            'Could not read the last-success timestamp; treating updates as due. ' +
            "Details: $($errorRecord.Exception.Message)"
        )
        return $true
    }

    $ageDays = ([datetime]::UtcNow - $lastSuccess).TotalDays
    if ($ageDays -lt $updateIntervalDays) {
        Write-UpdateLog -Level 'INFO' -Message (
            'Not due: last successful run was {0:N1} days ago (interval {1} days).' -f
            $ageDays, $updateIntervalDays
        )
        return $false
    }

    return $true
}


function Install-PermanentFile {
    <#
    .SYNOPSIS
    Prepares the restricted permanent folder and, on a deployment run, fills it.

    .DESCRIPTION
    Always creates and locks the permanent folder. On a deployment run it also saves a copy of this
    script without the BIOS password and copies the installer for this computer's manufacturer.

    .PARAMETER Vendor
    The detected manufacturer: Dell, HP or Lenovo.

    .EXAMPLE
    Install-PermanentFile -Vendor 'Dell'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Dell', 'HP', 'Lenovo')]
        [string]
        $Vendor
    )

    if (-not $PSCmdlet.ShouldProcess($permanentFolderPath, 'Prepare the permanent update folder')) {
        return
    }

    if (-not (Test-Path -LiteralPath $permanentFolderPath)) {
        New-Item -ItemType 'Directory' -Path $permanentFolderPath -Force | Out-Null
        Write-UpdateLog -Level 'INFO' -Message "Created permanent script folder: $permanentFolderPath"
    }

    # Lock the folder BEFORE anything sensitive is written into it.
    Set-LockedFolderAcl -Path $permanentFolderPath
    Write-UpdateLog -Level 'INFO' -Message (
        "Permissions on $permanentFolderPath restricted to SYSTEM and Administrators."
    )

    if (-not $script:isDeploymentRun) {
        return
    }

    # Saved copy of this script: identical, except the real password is replaced by the placeholder.
    $placeholderLine = '$biosPassword = ''{0}''' -f $biosPasswordPlaceholder
    $replacedLineCount = 0
    $sourceLines = Get-Content -LiteralPath $sourceScriptPath -Encoding 'UTF8' -ErrorAction 'Stop'
    $savedLines = foreach ($sourceLine in $sourceLines) {
        if ($sourceLine -match '^\s*\$biosPassword\s*=') {
            $replacedLineCount++
            $placeholderLine
        }
        else {
            $sourceLine
        }
    }
    if ($replacedLineCount -ne 1) {
        throw (
            'Could not create the password-free script copy: expected exactly one $biosPassword ' +
            "assignment line, found $replacedLineCount."
        )
    }
    Set-Content -LiteralPath $permanentScriptPath -Value $savedLines -Encoding 'UTF8' -ErrorAction 'Stop'
    Write-UpdateLog -Level 'INFO' -Message "Saved script copy (without the BIOS password) to $permanentScriptPath"

    # Only the package for this computer's manufacturer is copied.
    if ($Vendor -eq 'Lenovo') {
        $packageSourcePath = $null
        if ($sourceFolderPath) {
            $packageSourcePath = Join-Path -Path $sourceFolderPath -ChildPath $lenovoPackageFolderName
        }
        if ($packageSourcePath -and (Test-Path -LiteralPath $packageSourcePath -PathType 'Container')) {
            $copyPackageParameters = @{
                LiteralPath = $packageSourcePath
                Destination = $permanentFolderPath
                Recurse     = $true
                Force       = $true
                ErrorAction = 'Stop'
            }
            Copy-Item @copyPackageParameters
            Write-UpdateLog -Level 'INFO' -Message "Copied package folder: $lenovoPackageFolderName"
            $suHelperSetupPath = Join-Path -Path $packageSourcePath -ChildPath $lenovoSuHelperSetupRelativePath
            if (-not (Test-Path -LiteralPath $suHelperSetupPath -PathType 'Leaf')) {
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Package folder is missing $lenovoSuHelperSetupRelativePath; " +
                    'Lenovo System Update cannot be installed from it.'
                )
            }
        }
        else {
            Write-UpdateLog -Level 'WARNING' -Message (
                "Package folder $lenovoPackageFolderName was not found next to the script; " +
                'it will only work if the vendor tool is already installed.'
            )
        }
        return
    }

    $installerName = if ($Vendor -eq 'Dell') { $dellInstallerName } else { $hpInstallerName }
    $installerSourcePath = $null
    if ($sourceFolderPath) {
        $installerSourcePath = Join-Path -Path $sourceFolderPath -ChildPath $installerName
    }
    if ($installerSourcePath -and (Test-Path -LiteralPath $installerSourcePath -PathType 'Leaf')) {
        Copy-Item -LiteralPath $installerSourcePath -Destination $permanentFolderPath -Force -ErrorAction 'Stop'
        Write-UpdateLog -Level 'INFO' -Message "Copied package file: $installerName"
    }
    else {
        Write-UpdateLog -Level 'WARNING' -Message (
            "Package file $installerName was not found next to the script; " +
            'it will only work if the vendor tool is already installed.'
        )
    }
}


function Register-RecurringTask {
    <#
    .SYNOPSIS
    Registers the daily SYSTEM scheduled task that runs the saved script copy.

    .DESCRIPTION
    On a scheduled run the task is only re-created if it is missing. The previous weekly task is
    removed when found.

    .PARAMETER ScriptPath
    The script the task runs.

    .EXAMPLE
    Register-RecurringTask -ScriptPath $permanentScriptPath
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ScriptPath
    )

    $existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction 'SilentlyContinue'
    if (-not $script:isDeploymentRun -and $existingTask) {
        return
    }

    if (-not $PSCmdlet.ShouldProcess($taskName, 'Register the scheduled task')) {
        return
    }

    $powerShellPath = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    $taskArgument = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}"' -f $ScriptPath
    $taskAction = New-ScheduledTaskAction -Execute $powerShellPath -Argument $taskArgument
    $taskTrigger = New-ScheduledTaskTrigger -Daily -At '12:00' -RandomDelay (New-TimeSpan -Hours 2)
    $taskSettingsParameters = @{
        StartWhenAvailable         = $true
        AllowStartIfOnBatteries    = $true
        DontStopIfGoingOnBatteries = $true
        RunOnlyIfNetworkAvailable  = $true
        ExecutionTimeLimit         = (New-TimeSpan -Hours 4)
        MultipleInstances          = 'IgnoreNew'
    }
    $taskSettings = New-ScheduledTaskSettingsSet @taskSettingsParameters
    $taskPrincipal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType 'ServiceAccount' -RunLevel 'Highest'

    if (Get-ScheduledTask -TaskName $previousTaskName -ErrorAction 'SilentlyContinue') {
        Unregister-ScheduledTask -TaskName $previousTaskName -Confirm:$false -ErrorAction 'Stop'
        Write-UpdateLog -Level 'INFO' -Message "Removed previous 7-day scheduled task '$previousTaskName'."
    }

    $registerTaskParameters = @{
        TaskName    = $taskName
        Action      = $taskAction
        Trigger     = $taskTrigger
        Settings    = $taskSettings
        Principal   = $taskPrincipal
        Force       = $true
        ErrorAction = 'Stop'
    }
    Register-ScheduledTask @registerTaskParameters | Out-Null
    Write-UpdateLog -Level 'INFO' -Message (
        "Registered SYSTEM task '$taskName': checks daily, runs the updates when the last success is " +
        "older than $updateIntervalDays days or an earlier run was deferred."
    )
}

# ----------------------------------------------------------------------------------------------
# Vendor helpers
# ----------------------------------------------------------------------------------------------


function Get-UpdateVendor {
    <#
    .SYNOPSIS
    Returns the vendor of this computer: Dell, HP or Lenovo.

    .DESCRIPTION
    Reads the manufacturer from Win32_ComputerSystem. For Lenovo it also reads the model family from
    Win32_ComputerSystemProduct.Version and accepts only ThinkPad, ThinkCentre and ThinkStation.
    Writes nothing to the log, so a run that is not due stays silent.

    .EXAMPLE
    Get-UpdateVendor

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $manufacturer = (Get-CimInstance -ClassName 'Win32_ComputerSystem' -ErrorAction 'Stop').Manufacturer
    if ([string]::IsNullOrWhiteSpace($manufacturer)) {
        throw 'Unable to determine the computer manufacturer.'
    }

    if ($manufacturer -like '*Dell*') {
        return 'Dell'
    }
    if ($manufacturer -like 'HP*' -or $manufacturer -like '*Hewlett*') {
        return 'HP'
    }
    if ($manufacturer -like '*Lenovo*') {
        $modelFamily = (Get-CimInstance -ClassName 'Win32_ComputerSystemProduct' -ErrorAction 'Stop').Version
        if ($modelFamily -match '^Think(Pad|Centre|Station)\b') {
            return 'Lenovo'
        }
        throw (
            "Unsupported Lenovo model '$modelFamily'; " +
            'only ThinkPad, ThinkCentre and ThinkStation are supported.'
        )
    }
    throw "Unsupported manufacturer '$manufacturer'."
}


function Wait-LenovoInstallerHelper {
    <#
    .SYNOPSIS
    Waits until Lenovo's installer has finished in the background.

    .DESCRIPTION
    VantageInstaller.exe returns while its helper process $lenovoInstallerHelperName is still working.
    Returns $true when no helper process is left and $false when one is still running after
    $lenovoInstallerHelperMinutes.

    .EXAMPLE
    $isFinished = Wait-LenovoInstallerHelper

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $helperProcesses = @(Get-Process -Name $lenovoInstallerHelperName -ErrorAction 'SilentlyContinue')
    if ($helperProcesses.Count -eq 0) {
        return $true
    }
    $helperProcesses |
        Wait-Process -Timeout ($lenovoInstallerHelperMinutes * 60) -ErrorAction 'SilentlyContinue'
    $stillRunning = @(Get-Process -Name $lenovoInstallerHelperName -ErrorAction 'SilentlyContinue')
    return $stillRunning.Count -eq 0
}


function Remove-LenovoVantageApp {
    <#
    .SYNOPSIS
    Removes Lenovo Vantage, Lenovo Companion and the Lenovo update tools from this computer.

    .DESCRIPTION
    Removes the installed and provisioned Appx packages, the Lenovo System Update, Lenovo Now and Lenovo
    Service Bridge desktop programs, and runs the Commercial Vantage 'Uninstall -Vantage' when the
    headless Vantage service is present without SU Helper or an Appx package was just removed. That
    uninstaller goes on in the background, so this waits until the Vantage service is gone. Otherwise
    Install-LenovoThinInstaller finds the old service and skips the installation.
    Logs only what it tries to remove; a computer with nothing to remove produces no log lines.
    A failed removal is logged as a WARNING and never stops the run, so cleanup cannot block updates.
    Returns $true when any removal was attempted.

    .EXAMPLE
    Remove-LenovoVantageApp

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()

    $removedAnything = $false
    $removedAppx = $false

    foreach ($appxName in $lenovoAppxNames) {
        $packages = @()
        try {
            $packages = @(Get-AppxPackage -AllUsers -Name $appxName -ErrorAction 'Stop')
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'WARNING' -Message (
                "Could not list Appx package ${appxName}: $($errorRecord.Exception.Message)"
            )
        }
        foreach ($package in $packages) {
            if ($PSCmdlet.ShouldProcess($package.PackageFullName, 'Remove Appx package')) {
                $removedAnything = $true
                Write-UpdateLog -Level 'INFO' -Message "Removing Appx package: $($package.PackageFullName)"
                try {
                    Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction 'Stop'
                    $removedAppx = $true
                }
                catch {
                    $errorRecord = $_
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "Could not remove $($package.PackageFullName): $($errorRecord.Exception.Message)"
                    )
                }
            }
        }
    }

    $provisionedPackages = @()
    try {
        $provisionedPackages = @(
            Get-AppxProvisionedPackage -Online -ErrorAction 'Stop' |
                Where-Object { $_.DisplayName -in $lenovoAppxNames }
        )
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'WARNING' -Message (
            "Could not list provisioned Appx packages: $($errorRecord.Exception.Message)"
        )
    }
    foreach ($provisionedPackage in $provisionedPackages) {
        if ($PSCmdlet.ShouldProcess($provisionedPackage.PackageName, 'Remove provisioned Appx package')) {
            $removedAnything = $true
            Write-UpdateLog -Level 'INFO' -Message (
                "Removing provisioned Appx package: $($provisionedPackage.PackageName)"
            )
            try {
                $removeProvisionedParameters = @{
                    Online      = $true
                    PackageName = $provisionedPackage.PackageName
                    ErrorAction = 'Stop'
                }
                Remove-AppxProvisionedPackage @removeProvisionedParameters | Out-Null
            }
            catch {
                $errorRecord = $_
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Could not remove $($provisionedPackage.PackageName): $($errorRecord.Exception.Message)"
                )
            }
        }
    }

    $uninstallKeyPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $installedPrograms = @(
        Get-ItemProperty -Path $uninstallKeyPaths -ErrorAction 'SilentlyContinue' |
            Where-Object { $_.DisplayName -and $_.UninstallString }
    )
    $handledKeys = @{}
    foreach ($toolName in $lenovoUpdateToolNames) {
        foreach ($program in ($installedPrograms | Where-Object { $_.DisplayName -like "$toolName*" })) {
            $uninstallString = [string]$program.UninstallString
            $isMsi = $false
            if ($uninstallString -match '^\s*"?msiexec(\.exe)?"?\s+.*?(?<code>\{[0-9A-Fa-f-]+\})') {
                $isMsi = $true
                $filePath = 'msiexec.exe'
                $argumentList = "/x $($Matches['code']) /qn /norestart"
                $allowedExitCodes = @(0, 1605, 1641, 3010)
                $dedupeKey = $Matches['code'].ToUpperInvariant()
            }
            else {
                if ($uninstallString -match '^\s*"(?<exe>[^"]+)"') {
                    $filePath = $Matches['exe']
                }
                else {
                    $filePath = ($uninstallString.Trim() -split '\s+/', 2)[0]
                }
                $argumentList = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
                $allowedExitCodes = @(0)
                $dedupeKey = [string]$program.DisplayName
            }
            if ($handledKeys.ContainsKey($dedupeKey)) {
                continue
            }
            $handledKeys[$dedupeKey] = $true
            if ($PSCmdlet.ShouldProcess($program.DisplayName, 'Uninstall program')) {
                $removedAnything = $true
                Write-UpdateLog -Level 'INFO' -Message "Uninstalling $($program.DisplayName)"
                try {
                    $uninstallParameters = @{
                        FilePath         = $filePath
                        ArgumentList     = $argumentList
                        Description      = "Uninstall $($program.DisplayName)"
                        AllowedExitCodes = $allowedExitCodes
                        TimeoutMinutes   = 30
                    }
                    $exitCode = Invoke-NativeProcess @uninstallParameters
                    if ($isMsi -and $exitCode -eq 1605) {
                        Write-UpdateLog -Level 'INFO' -Message "$($program.DisplayName) was already removed."
                    }
                    elseif ($isMsi -and $exitCode -in 1641, 3010) {
                        Write-UpdateLog -Level 'INFO' -Message (
                            "$($program.DisplayName) removed; a restart is needed to finish."
                        )
                        $script:vendorRestartRequired = $true
                    }
                }
                catch {
                    $errorRecord = $_
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "Could not uninstall $($program.DisplayName): $($errorRecord.Exception.Message)"
                    )
                }
            }
        }
    }

    $vantageService = Get-Service -Name $lenovoServiceName -ErrorAction 'SilentlyContinue'
    $suHelperMissing = -not (Test-Path -LiteralPath $suHelperPath -PathType 'Leaf')
    if ($vantageService -and ($removedAppx -or $suHelperMissing)) {
        try {
            $installerPath = Join-Path -Path (Resolve-LenovoPackagePath) -ChildPath $lenovoInstallerName
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'WARNING' -Message (
                "Cannot remove Vantage service: $($errorRecord.Exception.Message)"
            )
            return $removedAnything
        }
        if ($PSCmdlet.ShouldProcess($installerPath, 'Run Uninstall -Vantage')) {
            $removedAnything = $true
            Write-UpdateLog -Level 'INFO' -Message 'Removing the Lenovo Vantage service (Uninstall -Vantage)'
            try {
                Test-InstallerSignature -Path $installerPath -SignerPattern 'Lenovo'
                $vantageParameters = @{
                    FilePath       = $installerPath
                    ArgumentList   = 'Uninstall -Vantage'
                    Description    = 'Lenovo Commercial Vantage Uninstall -Vantage'
                    TimeoutMinutes = 30
                }
                Invoke-NativeProcess @vantageParameters | Out-Null
                Wait-LenovoInstallerHelper | Out-Null
                $pollLimit = [int][math]::Ceiling($lenovoUninstallMinutes * 60 / $lenovoSessionPollSeconds)
                $pollCount = 0
                while ($pollCount -lt $pollLimit -and
                    (Get-Service -Name $lenovoServiceName -ErrorAction 'SilentlyContinue')) {
                    Start-Sleep -Seconds $lenovoSessionPollSeconds
                    $pollCount++
                }
                if (Get-Service -Name $lenovoServiceName -ErrorAction 'SilentlyContinue') {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "The $lenovoServiceName service is still there $lenovoUninstallMinutes minutes after " +
                        'Uninstall -Vantage'
                    )
                }
            }
            catch {
                $errorRecord = $_
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Uninstall -Vantage failed: $($errorRecord.Exception.Message)"
                )
            }
        }
    }

    return $removedAnything
}


function Install-LenovoThinInstaller {
    <#
    .SYNOPSIS
    Installs the Lenovo Commercial Vantage service, add-ins and SU Helper without the Vantage app.

    .DESCRIPTION
    Does nothing when SU Helper and the Vantage service are already present. Otherwise it verifies the
    signatures of the installer and SuHelperSetup.exe in the package folder, runs the installer with
    $lenovoInstallArguments ('Install -ThinInstaller': the Vantage service, add-ins and SU Helper without the
    Vantage app), waits for Lenovo's installer to finish in the background, checks that SU Helper
    exists and starts the Vantage service if it is not running.
    The installer refuses to install over a standard Vantage; Remove-LenovoVantageApp runs
    'Uninstall -Vantage' before this when it removed a Vantage app or SU Helper is missing.
    Logs nothing when there is nothing to install.

    .EXAMPLE
    Install-LenovoThinInstaller

    .OUTPUTS
    None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param()

    $vantageService = Get-Service -Name $lenovoServiceName -ErrorAction 'SilentlyContinue'
    if ((Test-Path -LiteralPath $suHelperPath -PathType 'Leaf') -and $vantageService) {
        return
    }

    $packagePath = Resolve-LenovoPackagePath
    $installerPath = Join-Path -Path $packagePath -ChildPath $lenovoInstallerName
    $suHelperSetupPath = Join-Path -Path $packagePath -ChildPath $lenovoSuHelperSetupRelativePath
    Test-InstallerSignature -Path $installerPath -SignerPattern 'Lenovo'
    Test-InstallerSignature -Path $suHelperSetupPath -SignerPattern 'Lenovo'

    if (-not $PSCmdlet.ShouldProcess($installerPath, 'Install the Lenovo Vantage service and SU Helper')) {
        return
    }

    Write-UpdateLog -Level 'INFO' -Message (
        "Installing the Lenovo Vantage service and SU Helper ($lenovoInstallArguments)"
    )
    $installParameters = @{
        FilePath       = $installerPath
        ArgumentList   = $lenovoInstallArguments
        Description    = 'Lenovo Vantage service and SU Helper installation'
        TimeoutMinutes = 30
    }
    Invoke-NativeProcess @installParameters | Out-Null

    if (-not (Wait-LenovoInstallerHelper)) {
        throw "$lenovoInstallerHelperName is still running after $lenovoInstallerHelperMinutes minutes."
    }

    if (-not (Test-Path -LiteralPath $suHelperPath -PathType 'Leaf')) {
        throw "SU Helper was not found after installation: $suHelperPath"
    }

    $vantageService = Get-Service -Name $lenovoServiceName -ErrorAction 'SilentlyContinue'
    if ($vantageService -and $vantageService.Status -ne 'Running') {
        Write-UpdateLog -Level 'INFO' -Message "Starting the $lenovoServiceName service"
        Start-Service -Name $lenovoServiceName
        $vantageService.WaitForStatus('Running', [timespan]::FromSeconds(60))
    }
    elseif (-not $vantageService) {
        Write-UpdateLog -Level 'WARNING' -Message (
            "The $lenovoServiceName service was not found after the Lenovo installation"
        )
    }
}


function Set-LenovoVantageConfiguration {
    <#
    .SYNOPSIS
    Keeps Lenovo's own System Update schedule switched off.

    .DESCRIPTION
    Sets the SchedulerAbility item in $lenovoUpdateSchedulePath (loaded without an XmlResolver) to OFF,
    and disables the System Update
    add-in's weekly, monthly and run-once auto-update tasks under $lenovoScheduledTaskPath, so that only this
    script applies updates. The add-in creates the tasks later and re-enables one of them each time it
    starts, so call this every day and before and after each update session. The call before the session
    matters when a restart ends the script in the middle of it. A missing file or task is skipped
    silently, a file with no SchedulerAbility item or with the value already OFF is left alone, and a task
    that is already disabled is left alone. A failure is logged as a WARNING and never thrown, so nothing is
    logged when there is nothing to change.

    .EXAMPLE
    Set-LenovoVantageConfiguration

    .OUTPUTS
    None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param()

    try {
        if (Test-Path -LiteralPath $lenovoUpdateSchedulePath -PathType 'Leaf') {
            # XmlDocument keeps the file's UTF-16 encoding when it saves.
            $scheduleDocument = New-Object -TypeName 'System.Xml.XmlDocument'
            $scheduleDocument.XmlResolver = $null
            $scheduleDocument.Load($lenovoUpdateSchedulePath)
            $schedulerItem = $scheduleDocument.SelectSingleNode('//Item[@name="SchedulerAbility"]')
            if ($schedulerItem -and $schedulerItem.GetAttribute('value') -ne 'OFF') {
                $action = 'Switch off the Lenovo update schedule'
                if ($PSCmdlet.ShouldProcess($lenovoUpdateSchedulePath, $action)) {
                    $schedulerItem.SetAttribute('value', 'OFF')
                    $scheduleDocument.Save($lenovoUpdateSchedulePath)
                    Write-UpdateLog -Level 'INFO' -Message 'Switched off the Lenovo update schedule'
                }
            }
        }
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'WARNING' -Message (
            "Lenovo's UpdateSchedule.xml could not be changed: $($errorRecord.Exception.Message)"
        )
    }

    foreach ($taskName in $lenovoScheduledTaskNames) {
        try {
            $taskParameters = @{
                TaskPath    = $lenovoScheduledTaskPath
                TaskName    = $taskName
                ErrorAction = 'SilentlyContinue'
            }
            $task = Get-ScheduledTask @taskParameters
            if ($task -and $task.State -ne 'Disabled') {
                if ($PSCmdlet.ShouldProcess($taskName, 'Disable Lenovo scheduled task')) {
                    Disable-ScheduledTask -TaskPath $lenovoScheduledTaskPath -TaskName $taskName | Out-Null
                    Write-UpdateLog -Level 'INFO' -Message "Disabled Lenovo scheduled task $taskName"
                }
            }
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'WARNING' -Message (
                "Lenovo scheduled task $taskName could not be disabled: $($errorRecord.Exception.Message)"
            )
        }
    }
}


function Write-LenovoVantageStatus {
    <#
    .SYNOPSIS
    Logs whether Lenovo's own updates are off and whether a Vantage app is installed.

    .DESCRIPTION
    Writes one line with the SchedulerAbility value in $lenovoUpdateSchedulePath, the System Update add-in's
    tasks that are still enabled and the installed packages of $lenovoAppxNames. The level is WARNING when
    the schedule is not off, a task is enabled or an app is installed. It changes nothing, and a failure is
    logged as a WARNING and never thrown.

    .EXAMPLE
    Write-LenovoVantageStatus
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    try {
        $scheduleState = 'not created yet'
        if (Test-Path -LiteralPath $lenovoUpdateSchedulePath -PathType 'Leaf') {
            $scheduleState = 'unknown'
            $scheduleText = Get-Content -LiteralPath $lenovoUpdateSchedulePath -Raw -ErrorAction 'Stop'
            if ($scheduleText -match 'name="SchedulerAbility"\s+value="([^"]*)"') {
                $scheduleState = $Matches[1]
            }
        }
        # The pattern, not $lenovoScheduledTaskNames, so that a task with a new name is noticed too.
        $enabledTaskNames = @(
            Get-ScheduledTask -TaskPath $lenovoScheduledTaskPath -ErrorAction 'SilentlyContinue' |
                Where-Object { $_.TaskName -like 'LenovoSystemUpdateAddin*' -and $_.State -ne 'Disabled' } |
                ForEach-Object { $_.TaskName }
        )
        $installedAppNames = @(
            foreach ($appxName in $lenovoAppxNames) {
                Get-AppxPackage -AllUsers -Name $appxName -ErrorAction 'Stop' | ForEach-Object { $_.Name }
            }
        )

        $level = 'INFO'
        if ($scheduleState -notin 'OFF', 'not created yet' -or
            $enabledTaskNames.Count -gt 0 -or $installedAppNames.Count -gt 0) {
            $level = 'WARNING'
        }
        $taskText = if ($enabledTaskNames.Count -gt 0) { $enabledTaskNames -join ' and ' } else { 'none' }
        $appText = if ($installedAppNames.Count -gt 0) { $installedAppNames -join ' and ' } else { 'none' }
        Write-UpdateLog -Level $level -Message (
            "Lenovo's own updates after this run: schedule $scheduleState, enabled tasks: $taskText, " +
            "Vantage app: $appText"
        )
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'WARNING' -Message (
            "The state of Lenovo's own updates could not be checked: $($errorRecord.Exception.Message)"
        )
    }
}


function Enable-LenovoVantageLogging {
    <#
    .SYNOPSIS
    Turns on Lenovo Vantage file logging.

    .DESCRIPTION
    Sets LenovoVantageShell and AllLogs to Trace under the Vantage service FileLogger key, creating the key
    if needed (Lenovo's documented way to enable logging, which is off by default). The logs are written
    under $lenovoLogSourcePath, one subfolder per component. Call it before Install-LenovoThinInstaller so the
    service starts with logging on. Running it again gives the same state.

    .EXAMPLE
    Enable-LenovoVantageLogging

    .OUTPUTS
    None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param()

    if ($PSCmdlet.ShouldProcess($lenovoFileLoggerPath, 'Enable Vantage file logging')) {
        if (-not (Test-Path -LiteralPath $lenovoFileLoggerPath)) {
            New-Item -Path $lenovoFileLoggerPath -Force | Out-Null
        }
        foreach ($valueName in 'LenovoVantageShell', 'AllLogs') {
            $loggerValueParameters = @{
                LiteralPath  = $lenovoFileLoggerPath
                Name         = $valueName
                Value        = 'Trace'
                PropertyType = 'String'
                Force        = $true
            }
            New-ItemProperty @loggerValueParameters | Out-Null
        }
        Write-UpdateLog -Level 'INFO' -Message 'Vantage file logging set to Trace'
    }
}


function Get-LenovoUpdateHistory {
    <#
    .SYNOPSIS
    Reads the Lenovo update history from WMI.

    .DESCRIPTION
    Reads the first class in $lenovoUpdateClassNames that exists in the root\Lenovo namespace and returns
    PackageID, Title, Version, Severity and Status for each row. Returns an empty array when no class
    exists or it has no rows. Wrap the result in @() because PowerShell unrolls empty arrays.

    .EXAMPLE
    $history = @(Get-LenovoUpdateHistory)

    .OUTPUTS
    System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()

    $foundClassName = $null
    foreach ($className in $lenovoUpdateClassNames) {
        try {
            Get-CimClass -Namespace 'root\Lenovo' -ClassName $className -ErrorAction 'Stop' | Out-Null
            $foundClassName = $className
            break
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'INFO' -Message (
                "Lenovo WMI class $className is not available: $($errorRecord.Exception.Message)"
            )
        }
    }
    if (-not $foundClassName) {
        Write-UpdateLog -Level 'INFO' -Message 'No Lenovo update history class was found'
        return
    }

    Write-UpdateLog -Level 'INFO' -Message "Reading the Lenovo update history from class $foundClassName"
    $rows = @(Get-CimInstance -Namespace 'root\Lenovo' -ClassName $foundClassName -ErrorAction 'Stop')
    foreach ($row in $rows) {
        [PSCustomObject]@{
            PackageID = $row.PackageID
            Title     = $row.Title
            Version   = $row.Version
            Severity  = $row.Severity
            Status    = $row.Status
        }
    }
}


function Get-LenovoSessionLogOffset {
    <#
    .SYNOPSIS
    Returns the current length of each Lenovo System Update add-in log.

    .DESCRIPTION
    Lists LenovoSystemUpdateAddin\*.log under $lenovoLogSourcePath and returns a hashtable of full path to
    length in bytes. Wait-LenovoUpdateSession reads only what is written after these offsets. The add-in
    keeps its log open, and the directory listing can then report an old, smaller length, so each length is
    taken from the opened file (the listing length is used only for a file that cannot be opened). The
    result is empty when the folder does not exist or cannot be read.

    .EXAMPLE
    $offset = Get-LenovoSessionLogOffset

    .OUTPUTS
    System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $offset = @{}
    $addinLogPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
    try {
        $logFiles = @(
            Get-ChildItem -LiteralPath $addinLogPath -Filter '*.log' -File -ErrorAction 'Stop'
        )
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'INFO' -Message (
            "The Lenovo add-in logs could not be listed: $($errorRecord.Exception.Message)"
        )
        return $offset
    }
    foreach ($logFile in $logFiles) {
        $length = [long]$logFile.Length
        try {
            $stream = [System.IO.FileStream]::new(
                $logFile.FullName,
                [System.IO.FileMode]::Open,
                [System.IO.FileAccess]::Read,
                [System.IO.FileShare]'ReadWrite, Delete'
            )
            try {
                $length = $stream.Length
            }
            finally {
                $stream.Dispose()
            }
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'INFO' -Message (
                "The length of $($logFile.Name) could not be read from the open file: " +
                $errorRecord.Exception.Message
            )
        }
        $offset[$logFile.FullName] = $length
    }
    return $offset
}


function Wait-LenovoUpdateSession {
    <#
    .SYNOPSIS
    Waits until the Lenovo update session that started after the given log offsets has ended.

    .DESCRIPTION
    SU Helper returns before the add-in has finished. This polls the add-in logs every
    $lenovoSessionPollSeconds and reads only the bytes after LogOffset (a file shorter than its offset is
    read from the start, a file without an offset is read whole). The session is finished when at least one
    start line has appeared and there are as many end lines as start lines. It gives up when no start line
    has appeared after $lenovoSessionStartMinutes, or when the session has not ended after TimeoutMinutes.
    Only the number of polls is counted. A file that cannot be read counts as nothing new in that poll.
    Once the session has started, it logs every $lenovoSessionReportMinutes that Lenovo is still working.
    The timestamps in the logs depend on the Windows language and are never parsed.

    .PARAMETER LogOffset
    The hashtable from Get-LenovoSessionLogOffset, taken right before SU Helper was started.

    .PARAMETER TimeoutMinutes
    How long to wait for the session, counted as polls times $lenovoSessionPollSeconds.

    .EXAMPLE
    Wait-LenovoUpdateSession -LogOffset $offset -TimeoutMinutes $lenovoScanMinutes

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [hashtable]
        $LogOffset,

        [Parameter(Mandatory)]
        [ValidateRange(1, 1440)]
        [int]
        $TimeoutMinutes
    )

    $startPollLimit = [int][math]::Ceiling($lenovoSessionStartMinutes * 60 / $lenovoSessionPollSeconds)
    $totalPollLimit = [int][math]::Ceiling($TimeoutMinutes * 60 / $lenovoSessionPollSeconds)
    $reportPollCount = [int][math]::Ceiling($lenovoSessionReportMinutes * 60 / $lenovoSessionPollSeconds)
    $startPattern = [regex]::Escape($lenovoSessionStartText)
    $endPattern = [regex]::Escape($lenovoSessionEndText)
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $addinLogPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
    $pollCount = 0

    while ($true) {
        $startCount = 0
        $endCount = 0
        try {
            $logFiles = @(
                Get-ChildItem -LiteralPath $addinLogPath -Filter '*.log' -File -ErrorAction 'Stop'
            )
        }
        catch {
            $logFiles = @()
        }
        foreach ($logFile in $logFiles) {
            try {
                $stream = [System.IO.FileStream]::new(
                    $logFile.FullName,
                    [System.IO.FileMode]::Open,
                    [System.IO.FileAccess]::Read,
                    [System.IO.FileShare]'ReadWrite, Delete'
                )
                try {
                    $startAt = 0L
                    if ($LogOffset.ContainsKey($logFile.FullName)) {
                        $startAt = [long]$LogOffset[$logFile.FullName]
                    }
                    if ($startAt -gt $stream.Length) {
                        $startAt = 0L
                    }
                    $stream.Seek($startAt, [System.IO.SeekOrigin]::Begin) | Out-Null
                    $buffer = [byte[]]::new($stream.Length - $startAt)
                    $readCount = 0
                    while ($readCount -lt $buffer.Length) {
                        $chunkCount = $stream.Read($buffer, $readCount, $buffer.Length - $readCount)
                        if ($chunkCount -le 0) {
                            break
                        }
                        $readCount += $chunkCount
                    }
                }
                finally {
                    $stream.Dispose()
                }
                $newText = $utf8.GetString($buffer, 0, $readCount)
                $startCount += [regex]::Matches($newText, $startPattern).Count
                $endCount += [regex]::Matches($newText, $endPattern).Count
            }
            catch {
                continue
            }
        }

        if ($startCount -gt 0 -and $endCount -ge $startCount) {
            return $true
        }
        if ($pollCount -ge $totalPollLimit -or ($startCount -eq 0 -and $pollCount -ge $startPollLimit)) {
            return $false
        }
        Start-Sleep -Seconds $lenovoSessionPollSeconds
        $pollCount++
        if ($startCount -gt 0 -and $pollCount % $reportPollCount -eq 0) {
            $waitedMinutes = [int]($pollCount * $lenovoSessionPollSeconds / 60)
            Write-UpdateLog -Level 'INFO' -Message (
                "Lenovo is still working after $waitedMinutes minutes. Do not restart the computer yet."
            )
        }
    }
}


function Get-LenovoPendingUpdate {
    <#
    .SYNOPSIS
    Reads the packages that Lenovo's last scan found applicable.

    .DESCRIPTION
    Reads UpdateTaskList.xml in $lenovoSessionPath (UTF-16) and returns one object for each
    /UpateTaskListInfo/CheckForUpdatesResult/UpdateList/UpdateInformation element (the root element is
    spelled so by Lenovo), with the properties PackageID, PackageType, RebootType, Title, Version,
    ReadmeUrl and DescriptorPath as strings. Logs the number of packages read. Returns nothing when the
    file does not exist, because Lenovo can delete the list when nothing is left, and logs a WARNING and
    returns nothing when the root element has no CheckForUpdatesResult child (an up-to-date computer may
    look like that). Throws when the file cannot be read or parsed, or when the root element has another
    name, so that a changed format cannot look like "nothing pending". The file is read as SYSTEM from
    ProgramData, so the XML is loaded without an XmlResolver.

    .EXAMPLE
    $pendingUpdates = @(Get-LenovoPendingUpdate)

    .OUTPUTS
    System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()

    $listPath = Join-Path -Path $lenovoSessionPath -ChildPath 'UpdateTaskList.xml'
    if (-not (Test-Path -LiteralPath $listPath -PathType 'Leaf')) {
        Write-UpdateLog -Level 'INFO' -Message 'Lenovo left no UpdateTaskList.xml; no package is pending'
        return
    }

    $listDocument = New-Object -TypeName 'System.Xml.XmlDocument'
    $listDocument.XmlResolver = $null
    $listDocument.Load($listPath)
    if ($listDocument.DocumentElement.Name -cne 'UpateTaskListInfo') {
        throw (
            'UpdateTaskList.xml has the root element ' +
            "'$($listDocument.DocumentElement.Name)', not 'UpateTaskListInfo'; the format has changed"
        )
    }
    if ($null -eq $listDocument.SelectSingleNode('/UpateTaskListInfo/CheckForUpdatesResult')) {
        Write-UpdateLog -Level 'WARNING' -Message (
            'UpdateTaskList.xml has no CheckForUpdatesResult element; no package is pending'
        )
        return
    }
    $updateNodes = @(
        $listDocument.SelectNodes('/UpateTaskListInfo/CheckForUpdatesResult/UpdateList/UpdateInformation')
    )
    Write-UpdateLog -Level 'INFO' -Message "Read $($updateNodes.Count) pending Lenovo packages from the list"
    foreach ($updateNode in $updateNodes) {
        [PSCustomObject]@{
            PackageID      = [string]$updateNode.PackageID
            PackageType    = [string]$updateNode.PackageType
            RebootType     = [string]$updateNode.PackageRebootType
            Title          = [string]$updateNode.PackageDesc
            Version        = [string]$updateNode.PackageVersion
            ReadmeUrl      = [string]$updateNode.ReadmeUrl
            DescriptorPath = [string]$updateNode.PackageDescPath
        }
    }
}


function Get-LenovoBiosPackage {
    <#
    .SYNOPSIS
    Reads from a Lenovo BIOS descriptor what is needed to download and check the BIOS installer.

    .DESCRIPTION
    Call this after the scan and before the update session: that session deletes the files of every
    package that SU Helper does not install, and SU Helper never installs a BIOS that forces a restart.
    The descriptor is untrusted input. It must lie under $lenovoSessionPath and is loaded without an
    XmlResolver. This throws when it lies elsewhere (before the file is opened), when it cannot be read,
    when it describes another package, when the installer name is not a plain .exe file name, or when the
    package is not on download.lenovo.com. A package that does not use winuptp.exe is logged as a WARNING
    and returns nothing, because this script cannot stage it.

    .PARAMETER Package
    A Get-LenovoPendingUpdate object (PackageID, ReadmeUrl and DescriptorPath are used).

    .EXAMPLE
    $biosPackage = Get-LenovoBiosPackage -Package $pendingUpdate

    .OUTPUTS
    System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSCustomObject]
        $Package
    )

    $packageId = [string]$Package.PackageID
    $sessionRoot = [System.IO.Path]::GetFullPath($lenovoSessionPath).TrimEnd('\') + '\'
    $descriptorPath = [System.IO.Path]::GetFullPath([string]$Package.DescriptorPath)
    if (-not $descriptorPath.StartsWith($sessionRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "The descriptor of Lenovo BIOS update $packageId is not in the session folder $sessionRoot"
    }
    $descriptor = New-Object -TypeName 'System.Xml.XmlDocument'
    $descriptor.XmlResolver = $null
    $descriptor.Load($descriptorPath)
    $packageNode = $descriptor.SelectSingleNode('/Package')
    if ($null -eq $packageNode -or $packageNode.GetAttribute('id') -ne $packageId) {
        throw "The descriptor of Lenovo BIOS update $packageId does not describe that package"
    }
    $fileNode = $descriptor.SelectSingleNode('/Package/Files/Installer/File')
    $installerName = ''
    $expectedHash = ''
    if ($null -ne $fileNode) {
        $installerName = [string]$fileNode.SelectSingleNode('Name').InnerText
        $expectedHash = ([string]$fileNode.SelectSingleNode('CRC').InnerText).Trim()
    }
    # \z, not $, so that a trailing line feed cannot slip into the file name.
    if ($installerName -notmatch '^[A-Za-z0-9_]+\.exe\z') {
        throw "The installer name of Lenovo BIOS update $packageId is not a plain .exe file name"
    }
    $readmeUrl = [string]$Package.ReadmeUrl
    if (-not $readmeUrl.StartsWith($lenovoDownloadRoot, [System.StringComparison]::Ordinal)) {
        throw "Lenovo BIOS update $packageId points outside ${lenovoDownloadRoot}: $readmeUrl"
    }
    $installNode = $descriptor.SelectSingleNode('/Package/Install/Cmdline')
    if ($null -eq $installNode -or $installNode.InnerText -notmatch 'winuptp\.exe') {
        Write-UpdateLog -Level 'WARNING' -Message (
            "Lenovo BIOS update $packageId does not use winuptp.exe and is not staged by this script"
        )
        return
    }

    [PSCustomObject]@{
        PackageID     = $packageId
        InstallerName = $installerName
        # The installer lies next to the readme.
        DownloadUri   = $readmeUrl.Substring(0, $readmeUrl.LastIndexOf('/') + 1) + $installerName
        Sha256        = $expectedHash
    }
}


function Get-LenovoProxyUri {
    <#
    .SYNOPSIS
    Returns the proxy that Lenovo's System Update add-in used last, or nothing.

    .DESCRIPTION
    The add-in runs as SYSTEM, but it looks up the proxy of the signed-in user and writes it to its log.
    The account that runs this script may have no proxy setting of its own, so the proxy in that log is the
    second choice for a download from Lenovo. The log is not a documented Lenovo interface.

    .EXAMPLE
    $proxyUri = Get-LenovoProxyUri

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $addinLogPath = Join-Path -Path $lenovoLogSourcePath -ChildPath 'LenovoSystemUpdateAddin'
    # The file names contain the start time, so the last name is the newest log.
    $logFiles = Get-ChildItem -LiteralPath $addinLogPath -Filter '*.log' -File -ErrorAction 'SilentlyContinue' |
        Sort-Object -Property 'Name' -Descending
    foreach ($logFile in $logFiles) {
        $proxyLine = Select-String -LiteralPath $logFile.FullName -Pattern $lenovoProxyPattern |
            Select-Object -Last 1
        if ($proxyLine) {
            return $proxyLine.Matches[0].Groups[1].Value
        }
    }
}


function Suspend-SystemDriveBitLocker {
    <#
    .SYNOPSIS
    Suspends BitLocker on the system drive for one restart when it is on.

    .DESCRIPTION
    Returns $true only when this call suspended BitLocker, so the caller knows that it may resume it.
    Returns $false when BitLocker is not on, its status cannot be read, or -WhatIf is used. A failed
    status read is logged and never thrown.

    .EXAMPLE
    $suspendedByThisRun = Suspend-SystemDriveBitLocker

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()

    $protectionStatus = $null
    try {
        $volume = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction 'Stop'
        $protectionStatus = [string]$volume.ProtectionStatus
    }
    catch {
        $errorRecord = $_
        Write-UpdateLog -Level 'INFO' -Message (
            'BitLocker status could not be read, BitLocker is not suspended: ' +
            $errorRecord.Exception.Message
        )
    }
    if ($protectionStatus -eq 'On' -and
        $PSCmdlet.ShouldProcess($env:SystemDrive, 'Suspend BitLocker for one restart')) {
        $suspendParameters = @{
            MountPoint  = $env:SystemDrive
            RebootCount = 1
            ErrorAction = 'Stop'
        }
        Suspend-BitLocker @suspendParameters | Out-Null
        Write-UpdateLog -Level 'INFO' -Message (
            "Suspended BitLocker on $($env:SystemDrive) for one restart (BIOS package pending)"
        )
        return $true
    }
    return $false
}


function Install-LenovoBiosUpdate {
    <#
    .SYNOPSIS
    Stages a Lenovo BIOS update that forces a restart, so that it completes when the user restarts.

    .DESCRIPTION
    SU Helper does not install a package whose reboot type is RebootForced. This function downloads the
    installer that Get-LenovoBiosPackage found, checks its SHA-256 and signature, extracts it, checks
    winuptp.exe and runs it with -s, which stages the update without a restart. The descriptor's own
    arguments are never used, because they contain -r (restart). BitLocker is suspended for one restart,
    then a marker file is written, then winuptp.exe is started, so that a timeout, an unknown exit code or
    a crash also stops a second flash. A marker that is newer than the last boot blocks staging whatever
    its package is: this function logs which package is waiting, asks for a restart and suspends BitLocker
    again. A marker that cannot be read counts with the time it was last written. An older marker is deleted
    (with a WARNING when it was for the same package, as that BIOS did not take effect). Exit codes 0,
    14 and 3010 mean staged, 1 and 2 are staged but unconfirmed, 13 defers the update, and 3 to 11 are
    failures. Exit codes 13 and 3 to 11 mean that nothing was staged: the marker is deleted and BitLocker
    is resumed. The restart flag is set for every outcome except 3 to 11. Any other outcome (a timeout
    or an unknown exit code) throws, keeps the marker and leaves BitLocker suspended. If the marker cannot
    be written, winuptp.exe is not started, BitLocker is resumed and this throws. BitLocker is resumed
    only when this function suspended it. The last $lenovoBiosLogLineCount lines of WINUPTP.log, which
    winuptp.exe writes next to itself, are added to the log.

    .PARAMETER Package
    A Get-LenovoBiosPackage object.

    .EXAMPLE
    Install-LenovoBiosUpdate -Package $biosPackage
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSCustomObject]
        $Package
    )

    $packageId = [string]$Package.PackageID
    $extractedPath = Join-Path -Path $lenovoBiosFolderPath -ChildPath 'Extracted'

    # Step 1: a BIOS that was staged since the last boot blocks every other BIOS from being flashed.
    if (Test-Path -LiteralPath $lenovoBiosMarkerPath -PathType 'Leaf') {
        $lastBoot = (Get-CimInstance -ClassName 'Win32_OperatingSystem' -ErrorAction 'Stop').LastBootUpTime
        $markerPackageId = 'unknown'
        $markerReadable = $true
        try {
            $marker = Get-Content -LiteralPath $lenovoBiosMarkerPath -Raw -ErrorAction 'Stop' |
                ConvertFrom-Json -ErrorAction 'Stop'
            $markerPackageId = [string]$marker.PackageID
            $stagedAt = [datetime]::Parse(
                [string]$marker.StagedAt,
                [System.Globalization.CultureInfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::RoundtripKind
            )
        }
        catch {
            $errorRecord = $_
            $markerReadable = $false
            $stagedAt = (Get-Item -LiteralPath $lenovoBiosMarkerPath -ErrorAction 'Stop').LastWriteTimeUtc
            Write-UpdateLog -Level 'WARNING' -Message (
                'The Lenovo BIOS marker could not be read, so the time it was last written is used: ' +
                $errorRecord.Exception.Message
            )
        }
        if ($stagedAt.ToUniversalTime() -gt $lastBoot.ToUniversalTime()) {
            Write-UpdateLog -Level 'INFO' -Message (
                "Lenovo BIOS update $markerPackageId is already staged and completes at the next restart; " +
                "Lenovo BIOS update $packageId is not staged before then"
            )
            $script:vendorRestartRequired = $true
            # BitLocker may have been turned on again since the staging.
            Suspend-SystemDriveBitLocker | Out-Null
            return
        }
        if ($markerReadable -and $markerPackageId -eq $packageId) {
            Write-UpdateLog -Level 'WARNING' -Message (
                "Lenovo BIOS update $packageId was staged before the last restart but did not take " +
                'effect; staging it again'
            )
        }
        elseif ($markerReadable) {
            Write-UpdateLog -Level 'INFO' -Message (
                "The marker of Lenovo BIOS update $markerPackageId is older than the last restart and is deleted"
            )
        }
        Remove-Item -LiteralPath $lenovoBiosMarkerPath -Force -ErrorAction 'SilentlyContinue'
    }

    # Step 2
    if (-not (Test-BiosUpdatePower)) {
        Write-UpdateLog -Level 'WARNING' -Message (
            "Lenovo BIOS update $packageId is deferred until the computer has AC power"
        )
        $script:retryNeeded = $true
        return
    }
    if (-not $PSCmdlet.ShouldProcess($lenovoBiosFolderPath, "Stage Lenovo BIOS update $packageId")) {
        return
    }

    $suspendedHere = $false
    $nothingStaged = $false
    try {
        # Step 3
        if (Test-Path -LiteralPath $lenovoBiosFolderPath) {
            Remove-Item -LiteralPath $lenovoBiosFolderPath -Recurse -Force -ErrorAction 'Stop'
        }
        New-Item -ItemType 'Directory' -Path $lenovoBiosFolderPath -Force | Out-Null

        $downloadUri = [string]$Package.DownloadUri
        $installerPath = Join-Path -Path $lenovoBiosFolderPath -ChildPath $Package.InstallerName
        $previousProgress = $ProgressPreference
        try {
            $ProgressPreference = 'SilentlyContinue'
            [System.Net.ServicePointManager]::SecurityProtocol = (
                [System.Net.ServicePointManager]::SecurityProtocol -bor
                [System.Net.SecurityProtocolType]::Tls12
            )
            Write-UpdateLog -Level 'INFO' -Message "Downloading Lenovo BIOS update $packageId from $downloadUri"
            # Without TimeoutSec this waits forever for a server or proxy that accepts but never answers.
            $downloadParameters = @{
                Uri             = $downloadUri
                OutFile         = $installerPath
                UseBasicParsing = $true
                TimeoutSec      = 120
                ErrorAction     = 'Stop'
            }
            try {
                Invoke-WebRequest @downloadParameters
            }
            catch {
                $errorRecord = $_
                $proxyUri = Get-LenovoProxyUri
                if (-not $proxyUri) {
                    throw
                }
                Write-UpdateLog -Level 'INFO' -Message (
                    "The download failed ($($errorRecord.Exception.Message)); trying again through " +
                    "$proxyUri, the proxy that Lenovo's add-in uses"
                )
                Invoke-WebRequest @downloadParameters -Proxy $proxyUri
            }
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'WARNING' -Message (
                "Lenovo BIOS update $packageId could not be downloaded and is retried later: " +
                $errorRecord.Exception.Message
            )
            $script:retryNeeded = $true
            return
        }
        finally {
            $ProgressPreference = $previousProgress
        }

        # Step 4
        $actualHash = (Get-FileHash -LiteralPath $installerPath -Algorithm 'SHA256' -ErrorAction 'Stop').Hash
        if ($actualHash -ne $Package.Sha256) {
            throw "The SHA-256 of Lenovo BIOS update $packageId does not match its descriptor"
        }
        Test-InstallerSignature -Path $installerPath -SignerPattern 'Lenovo'

        # Step 5
        $extractParameters = @{
            FilePath       = $installerPath
            ArgumentList   = '/VERYSILENT /DIR="{0}" /EXTRACT="YES"' -f $extractedPath
            Description    = "Extract Lenovo BIOS update $packageId"
            TimeoutMinutes = 10
        }
        Invoke-NativeProcess @extractParameters | Out-Null
        $winuptpPath = Join-Path -Path $extractedPath -ChildPath 'winuptp.exe'
        if (-not (Test-Path -LiteralPath $winuptpPath -PathType 'Leaf')) {
            throw "Lenovo BIOS update $packageId did not extract winuptp.exe"
        }
        # The installer's hash and signature cover every file in it, and only SYSTEM and Administrators can
        # write to this folder, so a missing signature on winuptp.exe itself is only reported.
        try {
            Test-InstallerSignature -Path $winuptpPath -SignerPattern 'Lenovo'
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'WARNING' -Message (
                'winuptp.exe has no valid Lenovo signature of its own. It is used anyway, because it comes ' +
                "from the signed installer. Details: $($errorRecord.Exception.Message)"
            )
        }

        # Step 6: -s stages the update. The descriptor's own arguments contain -r and are never used. The
        # marker comes first, so that a timeout or a crash cannot lead to a second flash.
        $suspendedHere = Suspend-SystemDriveBitLocker
        try {
            [PSCustomObject]@{
                PackageID = $packageId
                StagedAt  = (Get-Date).ToUniversalTime().ToString('o')
            } | ConvertTo-Json |
                Set-Content -LiteralPath $lenovoBiosMarkerPath -Encoding 'UTF8' -ErrorAction 'Stop'
        }
        catch {
            $nothingStaged = $true
            throw
        }
        $stageParameters = @{
            FilePath         = $winuptpPath
            ArgumentList     = '-s'
            Description      = "Stage Lenovo BIOS update $packageId"
            AllowedExitCodes = @(
                $lenovoBiosStagedExitCodes + $lenovoBiosUnconfirmedExitCodes +
                $lenovoBiosRestartFirstExitCode + $lenovoBiosRejectedExitCodes
            )
            TimeoutMinutes   = 60
            WorkingDirectory = $extractedPath
        }
        try {
            $stageExitCode = Invoke-NativeProcess @stageParameters
        }
        catch {
            # A timeout or a crash: the BIOS may be staged, so the marker stays.
            $script:vendorRestartRequired = $true
            throw
        }

        # Step 7
        $failureMessage = $null
        $stagedCodes = $lenovoBiosStagedExitCodes + $lenovoBiosUnconfirmedExitCodes
        if ($stageExitCode -in $stagedCodes) {
            $markerLevel = 'INFO'
            $markerText = "Lenovo BIOS update $packageId is staged and completes at the next restart."
            if ($stageExitCode -in $lenovoBiosUnconfirmedExitCodes) {
                $markerLevel = 'WARNING'
                $markerText = (
                    "Lenovo BIOS update $packageId returned exit code $stageExitCode, so staging is " +
                    'unconfirmed; see the WINUPTP.log lines in this log.'
                )
            }
            $script:vendorRestartRequired = $true
            Write-UpdateLog -Level $markerLevel -Message (
                "$markerText The user must choose Restart, not Shut down, for the update to complete."
            )
        }
        elseif ($stageExitCode -eq $lenovoBiosRestartFirstExitCode) {
            Write-UpdateLog -Level 'WARNING' -Message (
                "Lenovo BIOS update $packageId needs a restart before it can be staged; it is retried later"
            )
            $script:vendorRestartRequired = $true
            $script:retryNeeded = $true
            $nothingStaged = $true
        }
        elseif ($stageExitCode -in $lenovoBiosRejectedExitCodes) {
            $nothingStaged = $true
            $failureMessage = "Lenovo BIOS update $packageId failed with exit code $stageExitCode"
        }
        else {
            $script:vendorRestartRequired = $true
            throw "Lenovo BIOS update $packageId returned the unexpected exit code $stageExitCode"
        }
        if ($nothingStaged) {
            Remove-Item -LiteralPath $lenovoBiosMarkerPath -Force -ErrorAction 'SilentlyContinue'
        }
        if ($null -ne $failureMessage) {
            throw $failureMessage
        }
    }
    catch {
        if ($suspendedHere -and -not $nothingStaged) {
            Write-UpdateLog -Level 'WARNING' -Message (
                "BitLocker stays suspended on $($env:SystemDrive) until the next restart, because a BIOS " +
                'update may have been staged'
            )
        }
        throw
    }
    finally {
        if ($suspendedHere -and $nothingStaged) {
            try {
                Resume-BitLocker -MountPoint $env:SystemDrive -ErrorAction 'Stop' | Out-Null
                Write-UpdateLog -Level 'INFO' -Message (
                    "BitLocker on $($env:SystemDrive) was resumed because no BIOS update was staged"
                )
            }
            catch {
                $errorRecord = $_
                Write-UpdateLog -Level 'WARNING' -Message (
                    "BitLocker could not be resumed: $($errorRecord.Exception.Message)"
                )
            }
        }
        $winuptpLogPath = Join-Path -Path $extractedPath -ChildPath 'WINUPTP.log'
        if (Test-Path -LiteralPath $winuptpLogPath -PathType 'Leaf') {
            try {
                $winuptpLines = Get-Content -LiteralPath $winuptpLogPath -ErrorAction 'Stop' |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                    Select-Object -Last $lenovoBiosLogLineCount
                foreach ($winuptpLine in $winuptpLines) {
                    Write-UpdateLog -Level 'INFO' -Message "WINUPTP.log: $winuptpLine"
                }
            }
            catch {
                $errorRecord = $_
                Write-UpdateLog -Level 'WARNING' -Message (
                    "WINUPTP.log could not be read: $($errorRecord.Exception.Message)"
                )
            }
        }
    }
}


function Invoke-LenovoUpdate {
    <#
    .SYNOPSIS
    Applies Lenovo updates with SU Helper without restarting and records the results.

    .DESCRIPTION
    Takes a history snapshot, optionally suspends BitLocker for one restart when a BIOS package is pending,
    runs SU Helper with -noreboot and compares the history afterwards. The scan always runs; only when
    $lenovoSuspendBitLockerForBios is $true does a pending BIOS row lead to a BitLocker suspend. Sets
    $script:retryNeeded when SU Helper is busy or when the scan or update session does not finish in time,
    and $script:vendorRestartRequired when a package needs a restart. Throws when a package failed. SU
    Helper's exit code 0 only means that a session was triggered and it returns within seconds, so after
    the scan and after the update Wait-LenovoUpdateSession waits for the add-in's own log to report the
    end of the session before the Lenovo_Updates history is read. Lenovo's own update schedule is
    switched off before the update and again at the end, and the final state is logged.
    Get-LenovoPendingUpdate is read once after the scan: a BIOS package that
    forces a restart is not installed by SU Helper and does not suspend BitLocker, and a damaged list
    throws before BitLocker is touched. When this run
    suspended BitLocker, it is resumed only when the outcome shows that no BIOS update was staged: the
    update was declined, SU Helper was busy or reported a parameter error, or every pending BIOS row is
    still in the history and now reports a failure. Any other outcome (an unchanged BIOS row, an
    unexpected exit code, an unfinished update session, an unreadable history, a missing row or an
    unrecognized status)
    leaves BitLocker suspended until the next restart, which is safer than flashing a staged BIOS with
    BitLocker on. A BIOS that forces a restart is staged by Install-LenovoBiosUpdate after the other
    updates, and BitLocker then stays suspended whatever the SU Helper rows say. A package in the list
    whose reboot type SU Helper was told to install (NoRebootRequired, RebootRequested, RebootDelayed) and
    whose history row has not changed after the session is logged as not installed and sets
    $script:retryNeeded, except a BIOS package while BIOS updates are switched off. A package with another
    known reboot type is skipped by design, and one without a reboot type is logged as not installed for
    an unknown reason, with no retry. A package that is not in the list needs nothing: Lenovo keeps the old
    status of some packages that it has installed since, so these get one INFO line. An update history with
    no rows after the session also sets $script:retryNeeded. The caller checks Test-BiosUpdatePower first.

    .EXAMPLE
    Invoke-LenovoUpdate
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param()

    $busyMessage = 'SU Helper is busy; the Lenovo update is retried later'
    $suspendedByThisRun = $false
    # Set only when the outcome is known and no BIOS update can have been staged. Any other outcome
    # (an unexpected exit code, a timeout, an unreadable history) leaves BitLocker suspended, because
    # -RebootCount 1 resumes it after the next restart, and a staged BIOS flash needs it suspended.
    $noBiosStaged = $false
    $biosPending = @()
    $changedRows = [System.Collections.Generic.List[object]]::new()

    try {
        $scanParameters = @{
            FilePath         = $suHelperPath
            ArgumentList     = '-autoupdate -scanonly'
            Description      = 'Lenovo SU Helper scan'
            AllowedExitCodes = 0, $lenovoBusyExitCode
            TimeoutMinutes   = 120
        }
        $logOffset = Get-LenovoSessionLogOffset
        if ((Invoke-NativeProcess @scanParameters) -eq $lenovoBusyExitCode) {
            Write-UpdateLog -Level 'WARNING' -Message $busyMessage
            $script:retryNeeded = $true
            return
        }
        if (-not (Wait-LenovoUpdateSession -LogOffset $logOffset -TimeoutMinutes $lenovoScanMinutes)) {
            Write-UpdateLog -Level 'WARNING' -Message (
                'The Lenovo scan did not finish in time; the Lenovo update is retried later'
            )
            $script:retryNeeded = $true
            return
        }

        # A damaged list throws here, before BitLocker is touched.
        $pendingUpdates = @(Get-LenovoPendingUpdate)
        $forcedRestartIds = @(
            $pendingUpdates | Where-Object { $_.RebootType -eq $lenovoForcedRestartType } |
                ForEach-Object { $_.PackageID }
        )

        # The scan adds the available packages to the history; this snapshot is the diff baseline.
        $baseline = @(Get-LenovoUpdateHistory)

        # SU Helper skips these; Install-LenovoBiosUpdate stages them after the other updates. The list can
        # be left over from an earlier scan, so a package that the history shows as installed is left out.
        $biosToStage = @()
        if ($lenovoSuspendBitLockerForBios) {
            foreach ($candidate in @($pendingUpdates | Where-Object {
                        $_.PackageType -eq 'Bios' -and $_.RebootType -eq $lenovoForcedRestartType
                    })) {
                $candidateRow = $baseline | Where-Object { [string]$_.PackageID -eq $candidate.PackageID } |
                    Select-Object -First 1
                if ($null -ne $candidateRow -and
                    ([string]$candidateRow.Status -match $lenovoInstalledStatusPattern -or
                    [string]$candidateRow.Status -eq $lenovoNotApplicableStatus)) {
                    Write-UpdateLog -Level 'INFO' -Message (
                        "Lenovo BIOS package $($candidate.PackageID) is not staged: its status is " +
                        "$($candidateRow.Status)"
                    )
                }
                else {
                    $biosToStage += $candidate
                }
            }
        }
        $biosToStageIds = @($biosToStage | ForEach-Object { $_.PackageID })
        # Read the descriptors now: the update session deletes the files of every package that SU Helper
        # skips. A descriptor that cannot be read is reported at the end and does not stop the other updates.
        $stagingErrors = @()
        $biosPackages = @()
        foreach ($candidate in $biosToStage) {
            try {
                $biosPackages += @(Get-LenovoBiosPackage -Package $candidate)
            }
            catch {
                $errorRecord = $_
                $stagingErrors += $errorRecord.Exception.Message
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Lenovo BIOS package $($candidate.PackageID) cannot be staged: " +
                    $errorRecord.Exception.Message
                )
            }
        }
        if ($lenovoSuspendBitLockerForBios) {
            $biosPending = @(
                $baseline | Where-Object {
                    $_.Title -match $lenovoBiosTitlePattern -and
                    [string]$_.Status -notmatch $lenovoInstalledStatusPattern -and
                    [string]$_.Status -ne $lenovoNotApplicableStatus -and
                    [string]$_.PackageID -notin $forcedRestartIds
                }
            )
            if ($biosPending.Count -gt 0) {
                $suspendedByThisRun = Suspend-SystemDriveBitLocker
            }
        }

        $updateArguments = '-autoupdate -reboottype {0} -noreboot' -f $lenovoRebootTypes
        if (-not $lenovoSuspendBitLockerForBios) {
            $updateArguments += ' -packagetype {0}' -f $lenovoNonBiosPackageTypes
        }
        $updateParameters = @{
            FilePath         = $suHelperPath
            ArgumentList     = $updateArguments
            Description      = 'Lenovo SU Helper update'
            AllowedExitCodes = 0, $lenovoBusyExitCode, $lenovoParameterErrorExitCode
            TimeoutMinutes   = 120
        }
        if (-not $PSCmdlet.ShouldProcess($suHelperPath, 'Apply Lenovo updates with SU Helper')) {
            $noBiosStaged = $true
            return
        }
        # The add-in has created its tasks by now. A restart during the update would skip the finally block.
        Set-LenovoVantageConfiguration
        $logOffset = Get-LenovoSessionLogOffset
        $updateExitCode = Invoke-NativeProcess @updateParameters
        if ($updateExitCode -eq $lenovoBusyExitCode) {
            $noBiosStaged = $true
            Write-UpdateLog -Level 'WARNING' -Message $busyMessage
            $script:retryNeeded = $true
            return
        }
        if ($updateExitCode -eq $lenovoParameterErrorExitCode) {
            $noBiosStaged = $true
            throw "Lenovo SU Helper reported a parameter error (exit code $updateExitCode)"
        }
        Write-UpdateLog -Level 'INFO' -Message 'SU Helper triggered the update session; waiting for it to end'
        if (-not (Wait-LenovoUpdateSession -LogOffset $logOffset -TimeoutMinutes $lenovoUpdateMinutes)) {
            Write-UpdateLog -Level 'WARNING' -Message (
                'The Lenovo update session did not finish in time; the Lenovo update is retried later'
            )
            $script:retryNeeded = $true
            return
        }
        Write-UpdateLog -Level 'INFO' -Message 'The update session ended; reading the Lenovo update history'

        $baselineStatus = @{}
        foreach ($row in $baseline) {
            $baselineStatus[[string]$row.PackageID] = [string]$row.Status
        }
        $afterRows = @(Get-LenovoUpdateHistory)
        if ($afterRows.Count -eq 0) {
            Write-UpdateLog -Level 'WARNING' -Message (
                'The Lenovo update history has no rows after the update session; the update is retried later'
            )
            $script:retryNeeded = $true
        }
        $unchangedRows = [System.Collections.Generic.List[object]]::new()
        foreach ($row in $afterRows) {
            $packageId = [string]$row.PackageID
            if ($baselineStatus.ContainsKey($packageId) -and
                $baselineStatus[$packageId] -eq [string]$row.Status) {
                $unchangedRows.Add($row)
            }
            else {
                $changedRows.Add($row)
            }
        }

        # No BIOS update was staged only if every pending BIOS row is still in the history and now reports
        # a failure. An unchanged row is unknown too: SU Helper may return before its session has finished.
        $afterStatus = @{}
        foreach ($row in $afterRows) {
            $afterStatus[[string]$row.PackageID] = [string]$row.Status
        }
        $unsettledBiosRows = @(
            $biosPending | Where-Object {
                $packageId = [string]$_.PackageID
                -not $afterStatus.ContainsKey($packageId) -or
                $afterStatus[$packageId] -notmatch $lenovoFailedStatusPattern -or
                $afterStatus[$packageId] -eq [string]$_.Status
            }
        )
        $changedBiosRows = @(
            $changedRows | Where-Object {
                $_.Title -match $lenovoBiosTitlePattern -and
                [string]$_.Status -notmatch $lenovoFailedStatusPattern
            }
        )
        $noBiosStaged = ($unsettledBiosRows.Count -eq 0 -and $changedBiosRows.Count -eq 0)

        foreach ($row in $changedRows) {
            $rowLevel = 'INFO'
            if ([string]$row.Status -match $lenovoFailedStatusPattern) {
                $rowLevel = 'WARNING'
            }
            Write-UpdateLog -Level $rowLevel -Message (
                "Lenovo package $($row.PackageID) '$($row.Title)' $($row.Version) ($($row.Severity)): " +
                $row.Status
            )
            $pendingUpdate = $pendingUpdates | Where-Object { $_.PackageID -eq [string]$row.PackageID } |
                Select-Object -First 1
            $needsRestart = $null -ne $pendingUpdate -and
                -not [string]::IsNullOrEmpty($pendingUpdate.RebootType) -and
                $pendingUpdate.RebootType -ne $lenovoNoRestartType
            if ([string]$row.Status -match $lenovoRestartStatusPattern -or
                ([string]$row.Status -match $lenovoInstalledStatusPattern -and $needsRestart)) {
                $script:vendorRestartRequired = $true
            }
        }
        $outdatedRows = @()
        foreach ($row in $unchangedRows) {
            if ([string]$row.Status -match $lenovoInstalledStatusPattern -or
                [string]$row.Status -eq $lenovoNotApplicableStatus) {
                continue
            }
            $pendingUpdate = $pendingUpdates | Where-Object { $_.PackageID -eq [string]$row.PackageID } |
                Select-Object -First 1
            if ($null -eq $pendingUpdate) {
                # Lenovo does not always correct the row of a package that a later session installed.
                $outdatedRows += $row
            }
            elseif ([string]$row.Status -match $lenovoFailedStatusPattern) {
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Lenovo package $($row.PackageID) '$($row.Title)' is still failing since an " +
                    "earlier run (Status: $($row.Status))"
                )
            }
            elseif ([string]$row.PackageID -notin $biosToStageIds) {
                $notInstalledText = "Lenovo package $($row.PackageID) '$($row.Title)' was not installed"
                if ([string]::IsNullOrEmpty($pendingUpdate.RebootType)) {
                    Write-UpdateLog -Level 'WARNING' -Message "$notInstalledText (reason unknown)"
                }
                elseif ($pendingUpdate.RebootType -eq $lenovoForcedRestartType) {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "$notInstalledText (the package forces a restart, so it is skipped by design)"
                    )
                }
                elseif ($pendingUpdate.RebootType -notin $lenovoInstallableRestartTypes) {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "$notInstalledText (needs a forced restart or power-off, skipped by design)"
                    )
                }
                elseif (-not $lenovoSuspendBitLockerForBios -and $pendingUpdate.PackageType -eq 'Bios') {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "$notInstalledText (BIOS updates are switched off, so it is left out on purpose)"
                    )
                }
                else {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "${notInstalledText}: it is still $($row.Status) after the update session; " +
                        'it is retried later'
                    )
                    $script:retryNeeded = $true
                }
            }
        }
        if ($outdatedRows.Count -gt 0) {
            $outdatedText = ($outdatedRows | ForEach-Object { "$($_.PackageID) ($($_.Status))" }) -join ', '
            Write-UpdateLog -Level 'INFO' -Message (
                "Lenovo no longer offers these packages, so their old status needs no action: $outdatedText"
            )
        }

        foreach ($biosPackage in $biosPackages) {
            # The outcome is unknown until Install-LenovoBiosUpdate has finished, so BitLocker stays
            # suspended even when an SU Helper BIOS row failed.
            $noBiosStaged = $false
            try {
                Install-LenovoBiosUpdate -Package $biosPackage
            }
            catch {
                $errorRecord = $_
                $stagingErrors += $errorRecord.Exception.Message
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Lenovo BIOS package $($biosPackage.PackageID) was not staged: " +
                    $errorRecord.Exception.Message
                )
            }
        }

        $failedRows = @($changedRows | Where-Object { [string]$_.Status -match $lenovoFailedStatusPattern })
        $failureMessages = @($stagingErrors)
        if ($failedRows.Count -gt 0) {
            $failedIds = ($failedRows | ForEach-Object { $_.PackageID }) -join ', '
            $failureMessages += "Lenovo update failed for: $failedIds"
        }
        if ($failureMessages.Count -gt 0) {
            throw ($failureMessages -join '; ')
        }
    }
    finally {
        if ($suspendedByThisRun -and -not $noBiosStaged) {
            Write-UpdateLog -Level 'WARNING' -Message (
                "BitLocker stays suspended on $($env:SystemDrive) until the next restart, because a BIOS " +
                'update may have been staged'
            )
        }
        elseif ($suspendedByThisRun -and $PSCmdlet.ShouldProcess($env:SystemDrive, 'Resume BitLocker')) {
            try {
                Resume-BitLocker -MountPoint $env:SystemDrive -ErrorAction 'Stop' | Out-Null
                Write-UpdateLog -Level 'INFO' -Message (
                    "BitLocker on $($env:SystemDrive) was resumed because no BIOS update was staged"
                )
            }
            catch {
                $errorRecord = $_
                Write-UpdateLog -Level 'WARNING' -Message (
                    "BitLocker could not be resumed: $($errorRecord.Exception.Message)"
                )
            }
        }
        Set-LenovoVantageConfiguration
        Write-LenovoVantageStatus
    }
}


function Get-InstalledDcuVersion {
    <#
    .SYNOPSIS
    Returns the installed Dell Command | Update version.

    .EXAMPLE
    Get-InstalledDcuVersion

    .OUTPUTS
    System.Version
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param()

    $versionText = (Get-Item -LiteralPath $dcuPath -ErrorAction 'Stop').VersionInfo.ProductVersion
    $parsedVersion = $null
    if (-not [version]::TryParse($versionText, [ref]$parsedVersion)) {
        throw "Unable to determine the installed Dell Command Update version from '$versionText'."
    }
    return $parsedVersion
}


function Find-Hpia {
    <#
    .SYNOPSIS
    Returns the path of HPImageAssistant.exe under the HPIA folder, or $null when it is not there.

    .EXAMPLE
    Find-Hpia

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (-not (Test-Path -LiteralPath $hpiaFolderPath)) {
        return $null
    }

    $findHpiaParameters = @{
        LiteralPath = $hpiaFolderPath
        Filter      = 'HPImageAssistant.exe'
        File        = $true
        Recurse     = $true
        ErrorAction = 'SilentlyContinue'
    }
    $hpiaExecutable = Get-ChildItem @findHpiaParameters | Select-Object -First 1
    if ($hpiaExecutable) {
        return $hpiaExecutable.FullName
    }

    return $null
}

# ----------------------------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------------------------
try {
    if (-not (Test-Path -LiteralPath $logFolderPath)) {
        New-Item -ItemType 'Directory' -Path $logFolderPath -Force | Out-Null
    }
    Limit-UpdateLog

    # Deployment run = not started from the saved copy.
    if ($sourceScriptPath -and (Test-Path -LiteralPath $sourceScriptPath -PathType 'Leaf')) {
        $resolvedSourcePath = (Resolve-Path -LiteralPath $sourceScriptPath).Path
        $script:isDeploymentRun = ($resolvedSourcePath -ne $permanentScriptPath)
    }
    $script:passwordProvided = (
        (-not [string]::IsNullOrWhiteSpace($biosPassword)) -and
        ($biosPassword -ne $biosPasswordPlaceholder)
    )

    # A deployment run is always due, so the password check can come before anything else happens.
    if ($script:isDeploymentRun -and -not $script:passwordProvided) {
        throw 'Replace the BIOS password placeholder before deploying this script.'
    }

    # Detect the manufacturer first, so unsupported hardware gets no files and no scheduled task.
    # Lenovo apps are removed and Lenovo's own update schedule is switched off every day, before the due
    # check.
    $vendor = Get-UpdateVendor
    $lenovoRemoved = $false
    if ($vendor -eq 'Lenovo') {
        $lenovoRemoved = Remove-LenovoVantageApp
        Set-LenovoVantageConfiguration
    }

    if (-not (Test-UpdateDue -Force:$Force)) {
        $script:skipLogCopy = -not $lenovoRemoved
        return
    }

    $runType = if ($script:isDeploymentRun) { 'deployment' } else { 'scheduled/saved copy' }
    Write-UpdateLog -Level 'INFO' -Message "UpdateFirmware started. Computer: $computerName. Run type: $runType"
    Write-UpdateLog -Level 'INFO' -Message "Detected vendor: $vendor"
    # When the previous run stops in the middle of the log, this shows whether a restart cut it off.
    $operatingSystem = Get-CimInstance -ClassName 'Win32_OperatingSystem' -ErrorAction 'SilentlyContinue'
    Write-UpdateLog -Level 'INFO' -Message (
        'Last restart of the computer: {0:yyyy-MM-dd HH:mm:ss}' -f $operatingSystem.LastBootUpTime
    )

    Install-PermanentFile -Vendor $vendor
    Initialize-BiosPassword
    Register-RecurringTask -ScriptPath $permanentScriptPath

    $powerReady = Test-BiosUpdatePower

    if ($vendor -eq 'Dell') {
        $installDcu = -not (Test-Path -LiteralPath $dcuPath -PathType 'Leaf')
        if (-not $installDcu) {
            $installedDcuVersion = Get-InstalledDcuVersion
            if ($installedDcuVersion -lt $dcuMinimumVersion) {
                Write-UpdateLog -Level 'WARNING' -Message (
                    "Installed Dell Command Update version $installedDcuVersion is older than required " +
                    "$dcuMinimumVersion; attempting upgrade."
                )
                $installDcu = $true
            }
        }

        if ($installDcu) {
            $dellInstallerPath = Resolve-InstallerPath -FileName $dellInstallerName -Label 'Dell Command Update'
            Test-InstallerSignature -Path $dellInstallerPath -SignerPattern 'Dell'
            $dellInstallParameters = @{
                FilePath       = $dellInstallerPath
                ArgumentList   = '/s'
                Description    = 'Dell Command Update installation'
                TimeoutMinutes = 30
            }
            Invoke-NativeProcess @dellInstallParameters | Out-Null
        }

        if (-not (Test-Path -LiteralPath $dcuPath -PathType 'Leaf')) {
            throw "Dell Command Update was not found after installation: $dcuPath"
        }
        $installedDcuVersion = Get-InstalledDcuVersion
        if ($installedDcuVersion -lt $dcuMinimumVersion) {
            throw (
                "Dell Command Update $dcuMinimumVersion or newer is required for encrypted-password-file " +
                "support. Detected: $installedDcuVersion"
            )
        }

        # dcu-cli needs the Dell Client Management Service running.
        $dellServiceName = 'DellClientManagementService'
        Set-Service -Name $dellServiceName -StartupType 'Manual' -ErrorAction 'Stop'
        $dellService = Get-Service -Name $dellServiceName -ErrorAction 'Stop'
        if ($dellService.Status -ne 'Running') {
            Start-Service -Name $dellServiceName -ErrorAction 'Stop'
            $dellService.WaitForStatus('Running', [timespan]::FromSeconds(60))
        }
        Write-UpdateLog -Level 'INFO' -Message 'Dell Command Update is installed and its service is running.'

        $dellScanParameters = @{
            FilePath         = $dcuPath
            ArgumentList     = '/scan -silent'
            Description      = 'Dell update scan'
            AllowedExitCodes = @(0, 1, 500) + $dellTransientCodes
            TimeoutMinutes   = 30
        }
        $dellScanExitCode = Invoke-NativeProcess @dellScanParameters

        $dellSkipApply = $false
        if ($dellScanExitCode -in $dellTransientCodes) {
            Write-UpdateLog -Level 'WARNING' -Message (
                "Dell Command Update is busy (scan exit code $dellScanExitCode); " +
                'updates will be retried on the next scheduled run.'
            )
            $script:retryNeeded = $true
            $dellSkipApply = $true
        }
        elseif ($dellScanExitCode -eq 500) {
            Write-UpdateLog -Level 'INFO' -Message (
                'Dell scan found no applicable updates; the system is up to date.'
            )
            $dellSkipApply = $true
        }
        elseif ($dellScanExitCode -eq 1) {
            $script:vendorRestartRequired = $true
        }

        if ($dellSkipApply) {
            # Nothing to apply.
        }
        elseif ($powerReady) {
            $dellApplyArguments = (
                '/applyUpdates -silent -reboot=disable -forceUpdate=enable ' +
                ('-autoSuspendBitLocker={0}' -f $dellAutoSuspendBitLocker) +
                (Get-DellEncryptedPasswordArgument)
            )
            $dellApplyParameters = @{
                FilePath         = $dcuPath
                ArgumentList     = $dellApplyArguments
                Description      = 'Dell update application'
                AllowedExitCodes = @(0, 1, 5, 500, 2500, 2501, 2502) + $dellTransientCodes
                TimeoutMinutes   = 120
            }
            $dellApplyExitCode = Invoke-NativeProcess @dellApplyParameters

            switch ($dellApplyExitCode) {
                { $_ -eq 1 } {
                    $script:vendorRestartRequired = $true
                }
                { $_ -eq 5 } {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        'Dell could not apply updates because a restart from an earlier operation is still ' +
                        'pending; will retry after the restart.'
                    )
                    $script:vendorRestartRequired = $true
                    $script:retryNeeded = $true
                }
                { $_ -eq 500 } {
                    Write-UpdateLog -Level 'INFO' -Message 'Dell reported no updates to apply.'
                }
                { $_ -in $dellTransientCodes } {
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "Dell Command Update is busy (apply exit code $_); " +
                        'updates will be retried on the next scheduled run.'
                    )
                    $script:retryNeeded = $true
                }
                { $_ -in 2500, 2501, 2502 } {
                    Remove-DellPasswordCache
                    throw (
                        "Dell rejected the cached encrypted BIOS password (exit code $_). " +
                        'The cache was removed and will be regenerated on the next run.'
                    )
                }
            }
        }
        else {
            Write-UpdateLog -Level 'WARNING' -Message (
                'Dell update application was skipped until AC power and battery conditions are satisfied.'
            )
            $script:retryNeeded = $true
        }
    }
    elseif ($vendor -eq 'HP') {
        $hpiaPath = Find-Hpia
        if (-not $hpiaPath) {
            $hpInstallerPath = Resolve-InstallerPath -FileName $hpInstallerName -Label 'HP Image Assistant'
            Test-InstallerSignature -Path $hpInstallerPath -SignerPattern 'HP Inc|Hewlett-Packard'

            # Extract into the restricted folder (not C:\SWSetup, which regular users can normally write to).
            New-Item -ItemType 'Directory' -Path $hpiaFolderPath -Force | Out-Null
            $hpInstallParameters = @{
                FilePath       = $hpInstallerPath
                ArgumentList   = '/s /e /f "{0}"' -f $hpiaFolderPath
                Description    = 'HP Image Assistant installation'
                TimeoutMinutes = 30
            }
            Invoke-NativeProcess @hpInstallParameters | Out-Null

            $hpiaPath = Find-Hpia
            if (-not $hpiaPath) {
                throw "HP Image Assistant was not found after installation under: $hpiaFolderPath"
            }
        }

        Write-UpdateLog -Level 'INFO' -Message "HP Image Assistant is installed: $hpiaPath"

        if ($powerReady) {
            $hpReportFolderPath = Join-Path -Path $hpWorkFolderPath -ChildPath 'Report'
            $hpDownloadFolderPath = Join-Path -Path $hpWorkFolderPath -ChildPath 'SoftPaqs'
            New-Item -ItemType 'Directory' -Path $hpReportFolderPath -Force | Out-Null
            New-Item -ItemType 'Directory' -Path $hpDownloadFolderPath -Force | Out-Null

            $hpPasswordVariableName = 'HPIA_BIOS_PASSWORD'
            $hpArguments = (
                '/Operation:Analyze /Category:All /Selection:All /Action:Install /Silent /Noninteractive ' +
                ('/ReportFolder:"{0}" ' -f $hpReportFolderPath) +
                ('/SoftpaqDownloadFolder:"{0}" ' -f $hpDownloadFolderPath) +
                "/BIOSPwdEnv:$hpPasswordVariableName"
            )

            $previousHpPassword = [Environment]::GetEnvironmentVariable($hpPasswordVariableName, 'Process')
            [Environment]::SetEnvironmentVariable($hpPasswordVariableName, (Get-BiosPassword), 'Process')
            try {
                $hpApplyParameters = @{
                    FilePath         = $hpiaPath
                    ArgumentList     = $hpArguments
                    Description      = 'HP update application'
                    AllowedExitCodes = @(0, 256, 257, 3010)
                    TimeoutMinutes   = 120
                }
                $hpApplyExitCode = Invoke-NativeProcess @hpApplyParameters
            }
            finally {
                [Environment]::SetEnvironmentVariable($hpPasswordVariableName, $previousHpPassword, 'Process')
            }

            if ($hpApplyExitCode -eq 3010) {
                $script:vendorRestartRequired = $true
            }
            elseif ($hpApplyExitCode -in 256, 257) {
                Write-UpdateLog -Level 'INFO' -Message (
                    "HP Image Assistant reported no applicable recommendations (exit code $hpApplyExitCode); " +
                    'the system is up to date.'
                )
            }
        }
        else {
            Write-UpdateLog -Level 'WARNING' -Message (
                'HP update application was skipped until AC power and battery conditions are satisfied.'
            )
            $script:retryNeeded = $true
        }
    }
    elseif ($vendor -eq 'Lenovo') {
        # Best effort, and before the install so the Vantage service starts with logging on.
        try {
            Enable-LenovoVantageLogging
        }
        catch {
            $errorRecord = $_
            Write-UpdateLog -Level 'WARNING' -Message (
                "Vantage file logging could not be enabled: $($errorRecord.Exception.Message)"
            )
        }

        Install-LenovoThinInstaller

        if ($powerReady) {
            try {
                Invoke-LenovoUpdate
            }
            catch {
                # Keep the restart marker for packages that succeeded while another failed.
                $errorRecord = $_
                try {
                    Test-PendingRestart -VendorRestartRequired:$script:vendorRestartRequired | Out-Null
                }
                catch {
                    $restartError = $_
                    Write-UpdateLog -Level 'WARNING' -Message (
                        "The restart marker could not be saved: $($restartError.Exception.Message)"
                    )
                }
                throw $errorRecord
            }
        }
        else {
            Write-UpdateLog -Level 'WARNING' -Message (
                'Lenovo update application was skipped until AC power and battery conditions are satisfied.'
            )
            $script:retryNeeded = $true
        }
    }

    Test-PendingRestart -VendorRestartRequired:$script:vendorRestartRequired | Out-Null

    if ($script:retryNeeded) {
        Write-UpdateLog -Level 'WARNING' -Message (
            'Updates were deferred; the next daily scheduled run will try again.'
        )
    }
    else {
        $lastSuccessText = [datetime]::UtcNow.ToString('o')
        Set-Content -LiteralPath $lastSuccessPath -Value $lastSuccessText -Encoding 'ASCII' -ErrorAction 'Stop'
        Write-UpdateLog -Level 'INFO' -Message (
            "Run recorded as successful; next updates are due in $updateIntervalDays days."
        )
    }
    Write-UpdateLog -Level 'INFO' -Message 'UpdateFirmware completed. No automatic restart was initiated.'
}
catch {
    $errorRecord = $_
    $script:exitCode = 1
    $errorLineNumber = $errorRecord.InvocationInfo.ScriptLineNumber
    Write-UpdateLog -Level 'ERROR' -Message "$($errorRecord.Exception.Message) (script line $errorLineNumber)"
}
finally {
    Copy-UpdateLog
    exit $script:exitCode
}
