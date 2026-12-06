#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs the vendor update tool (Dell Command | Update or HP Image Assistant) and applies all
    available updates (BIOS, firmware, drivers) silently, WITHOUT restarting the computer.

.DESCRIPTION
    DEPLOYMENT RUN (script started from SCCM / a share / USB, i.e. not from the saved copy)
      - The real BIOS password must be filled in below and the vendor installers must be next to the script.
      - Locks C:\ProgramData\Manufacturer-Updates to SYSTEM + Administrators.
      - Stores the BIOS password there (DPAPI, machine-bound) and saves a copy of this script WITHOUT the password.
      - Registers a daily SYSTEM task that runs the saved copy, then runs the updates once right away.

    SCHEDULED RUNS (saved copy)
      - Only do work when the last successful run is older than 30 days, or when an earlier run was
        deferred (no AC power / battery under 50%, vendor tool busy, restart pending). Deferred runs
        are retried on the next daily trigger.
      - Use -Force to ignore the "not due yet" check when starting the saved copy by hand.

    No restart is ever initiated. A pending restart is logged (and tracked in a marker file).

.PARAMETER Force
    Run even if the last successful run is less than 30 days old (saved copy only).
#>
[CmdletBinding()]
param(
    [switch]$Force
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Security

# ----------------------------------------------------------------------------------------------
# Settings
# ----------------------------------------------------------------------------------------------
$computerName = $env:COMPUTERNAME
$logFolder = "C:\Temp"
$logPath = Join-Path $logFolder "$computerName-UpdateFirmware.log"
$networkLogFolder = "\\hus.fi\hussccmfs\Siirto\WilleS\PS\UpdateFirmware"
$permanentFolder = "C:\ProgramData\Manufacturer-Updates"
$permanentScript = Join-Path $permanentFolder "UpdateFirmware.ps1"
$restartMarkerPath = Join-Path $permanentFolder "FirmwareRestartPending.json"
$lastSuccessPath = Join-Path $permanentFolder "LastSuccess.txt"
$biosPasswordPath = Join-Path $permanentFolder "bios.dat"
$dellPasswordDirectory = Join-Path $permanentFolder "DellPwd"
$hpiaFolder = Join-Path $permanentFolder "HPIA"
$hpWorkFolder = Join-Path $permanentFolder "HPIA-Work"
$sourceScriptPath = $PSCommandPath

# Only this line may contain the real password; the saved copy gets the placeholder back..
$biosPassword = "<BIOS_PASSWORD>"

$dellInstallerName = "DCU_M9H5F_WIN64_5.7.2_A00.exe"
$hpInstallerName = "hp-hpia-5.3.4.exe"
$dcuPath = Join-Path $env:SystemDrive "Program Files\Dell\CommandUpdate\dcu-cli.exe"
$dcuMinimumVersion = [version]"5.7.2"
$dellAutoSuspendBitLocker = "enable"   # "enable" = BIOS updates are installed on BitLocker machines (BitLocker stays
                                       # suspended until the next restart). "disable" = DCU silently skips BIOS updates.
$dellTransientCodes = @(6, 3003, 3004, 3005)   # DCU busy / another instance / service updating: retry later
$enforceInstallerSignature = $true     # require a valid Authenticode signature from Dell / HP on the installers

$taskName = "ManufacturerFirmwareUpdates-30Day"        # name kept: updates still happen every 30 days
$previousTaskName = "ManufacturerFirmwareUpdates-Weekly"
$updateIntervalDays = 30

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
    param(
        [Parameter(Mandatory)]
        [ValidateSet("INFO", "WARNING", "ERROR")]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message
    )

    $line = "{0} [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8 -ErrorAction Continue
}

function Copy-UpdateLog {
    if ($script:skipLogCopy) {
        return
    }

    try {
        if (-not (Test-Path -LiteralPath $networkLogFolder)) {
            Write-UpdateLog -Level "WARNING" -Message "Network log folder is unavailable: $networkLogFolder"
            return
        }

        Write-UpdateLog -Level "INFO" -Message "Copying logs to $networkLogFolder"
        Copy-Item -LiteralPath $logPath -Destination $networkLogFolder -Force -ErrorAction Stop

        # Vendor tool logs / reports written by this script (C:\Temp\<computer>-*)
        $extraFiles = @(Get-ChildItem -LiteralPath $logFolder -File -Filter "$computerName-*" -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -ne $logPath })
        foreach ($extraFile in $extraFiles) {
            Copy-Item -LiteralPath $extraFile.FullName -Destination $networkLogFolder -Force -ErrorAction Stop
        }

        $hpReportFolder = Join-Path $hpWorkFolder "Report"
        if (Test-Path -LiteralPath $hpReportFolder) {
            $hpReportDestination = Join-Path $networkLogFolder "$computerName-HPIA-Report"
            New-Item -ItemType Directory -Path $hpReportDestination -Force | Out-Null
            Copy-Item -Path (Join-Path $hpReportFolder "*") -Destination $hpReportDestination -Recurse -Force -ErrorAction Stop
        }

        Write-UpdateLog -Level "INFO" -Message "Log copy completed; this confirmation is recorded locally."
    }
    catch {
        Write-UpdateLog -Level "WARNING" -Message "Log copy failed: $($_.Exception.Message)"
    }
}

# ----------------------------------------------------------------------------------------------
# Process helper (with timeout)
# ----------------------------------------------------------------------------------------------
function Invoke-NativeProcess {
    param(
        [Parameter(Mandatory)]
        [string]$FilePath,

        [Parameter(Mandatory)]
        [string]$ArgumentList,

        [Parameter(Mandatory)]
        [string]$Description,

        [int[]]$AllowedExitCodes = @(0),

        [double]$TimeoutMinutes = 60
    )

    Write-UpdateLog -Level "INFO" -Message "Starting: $Description"
    $process = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -PassThru -NoNewWindow -ErrorAction Stop
    $null = $process.Handle   # cache the handle so ExitCode stays readable after the process exits

    if (-not $process.WaitForExit([int]($TimeoutMinutes * 60 * 1000))) {
        & taskkill.exe /PID $process.Id /T /F | Out-Null
        throw "$Description timed out after $TimeoutMinutes minutes and was stopped: $FilePath"
    }
    $process.WaitForExit()

    $exitCode = $process.ExitCode
    if ($exitCode -in $AllowedExitCodes) {
        Write-UpdateLog -Level "INFO" -Message "$Description completed with exit code $exitCode"
        return $exitCode
    }

    throw "$Description failed with exit code ${exitCode}: $FilePath"
}

# ----------------------------------------------------------------------------------------------
# Secrets, permissions, signatures
# ----------------------------------------------------------------------------------------------
# DPAPI LocalMachine scope: the SYSTEM task and an administrator can both decrypt it, a copy taken to
# another computer cannot. The real protection is the folder ACL (SYSTEM + Administrators only).
function Protect-Secret {
    param([Parameter(Mandatory)][string]$PlainText)

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($PlainText)
    $protectedBytes = [System.Security.Cryptography.ProtectedData]::Protect($bytes, $null, [System.Security.Cryptography.DataProtectionScope]::LocalMachine)
    return [Convert]::ToBase64String($protectedBytes)
}

function Unprotect-Secret {
    param([Parameter(Mandatory)][string]$ProtectedText)

    $protectedBytes = [Convert]::FromBase64String($ProtectedText)
    $bytes = [System.Security.Cryptography.ProtectedData]::Unprotect($protectedBytes, $null, [System.Security.Cryptography.DataProtectionScope]::LocalMachine)
    return [System.Text.Encoding]::UTF8.GetString($bytes)
}

function Set-LockedFolderAcl {
    param([Parameter(Mandatory)][string]$Path)

    # SIDs instead of names so this works on localized Windows: S-1-5-18 = SYSTEM, S-1-5-32-544 = Administrators
    & icacls.exe $Path /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to restrict permissions on $Path (icacls exit code $LASTEXITCODE)."
    }
}

function Test-InstallerSignature {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$SignerPattern
    )

    if (-not $enforceInstallerSignature) {
        Write-UpdateLog -Level "WARNING" -Message "Signature check skipped for $(Split-Path -Leaf $Path) (disabled in settings)."
        return
    }

    $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($signature.Status -ne "Valid" -or $signature.SignerCertificate.Subject -notmatch $SignerPattern) {
        throw "Installer signature check failed for ${Path}: status '$($signature.Status)', signer '$($signature.SignerCertificate.Subject)'."
    }
    Write-UpdateLog -Level "INFO" -Message "Signature verified for $(Split-Path -Leaf $Path): $($signature.SignerCertificate.Subject)"
}

function Resolve-InstallerPath {
    param(
        [Parameter(Mandatory)][string]$FileName,
        [Parameter(Mandatory)][string]$Label
    )

    $candidates = @(Join-Path $permanentFolder $FileName)
    if ($PSScriptRoot) {
        $candidates += Join-Path $PSScriptRoot $FileName
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }

    throw "$Label installer ($FileName) not found in $permanentFolder or next to the script."
}

function Initialize-BiosPassword {
    if ($script:passwordProvided) {
        Set-Content -LiteralPath $biosPasswordPath -Value (Protect-Secret -PlainText $biosPassword) -Encoding ASCII -ErrorAction Stop
        Remove-DellPasswordCache
        Write-UpdateLog -Level "INFO" -Message "BIOS password stored (machine-bound DPAPI) in the restricted folder."
    }
    elseif (-not (Test-Path -LiteralPath $biosPasswordPath -PathType Leaf)) {
        throw "No stored BIOS password found ($biosPasswordPath). Run the deployment copy of the script (with the real password) once on this computer."
    }
}

function Get-BiosPassword {
    $protectedText = (Get-Content -LiteralPath $biosPasswordPath -Raw -ErrorAction Stop).Trim()
    return Unprotect-Secret -ProtectedText $protectedText
}

function Remove-DellPasswordCache {
    if (Test-Path -LiteralPath $dellPasswordDirectory) {
        Remove-Item -LiteralPath $dellPasswordDirectory -Recurse -Force -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Removed cached Dell encrypted-password files."
    }
}

# Generates the Dell encrypted-password file ONCE (inside the restricted folder) and reuses it on later runs,
# so the plaintext BIOS password only appears on a command line when the file is created.
function Get-DellEncryptedPasswordArguments {
    $encryptedPasswordFile = Join-Path $dellPasswordDirectory "encryptedPassword.txt"
    $keyFile = Join-Path $dellPasswordDirectory "encryptionKey.dat"

    $cacheIsComplete = (Test-Path -LiteralPath $encryptedPasswordFile -PathType Leaf) -and (Test-Path -LiteralPath $keyFile -PathType Leaf)
    if (-not $cacheIsComplete) {
        Remove-DellPasswordCache
        New-Item -ItemType Directory -Path $dellPasswordDirectory -Force | Out-Null

        $plainPassword = Get-BiosPassword
        if ($plainPassword.Contains('"')) {
            throw "The BIOS password contains a double quote, which cannot be passed safely to dcu-cli."
        }

        $newKey = "Aa1" + [Guid]::NewGuid().ToString("N").Substring(0, 16)
        $generateArguments = "/generateEncryptedPassword -encryptionKey=`"$newKey`" -password=`"$plainPassword`" -outputPath=`"$dellPasswordDirectory`""
        Invoke-NativeProcess -FilePath $dcuPath -ArgumentList $generateArguments -Description "Dell encrypted BIOS password generation" -TimeoutMinutes 10 | Out-Null
        if (-not (Test-Path -LiteralPath $encryptedPasswordFile -PathType Leaf)) {
            throw "Dell did not create the expected encrypted password file: $encryptedPasswordFile"
        }

        Set-Content -LiteralPath $keyFile -Value (Protect-Secret -PlainText $newKey) -Encoding ASCII -ErrorAction Stop
    }

    $key = Unprotect-Secret -ProtectedText ((Get-Content -LiteralPath $keyFile -Raw -ErrorAction Stop).Trim())
    return " -encryptedPasswordFile=`"$encryptedPasswordFile`" -encryptionKey=`"$key`""
}

# ----------------------------------------------------------------------------------------------
# Power / restart checks
# ----------------------------------------------------------------------------------------------
function Test-BiosUpdatePower {
    $battery = Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop
    if (-not $battery) {
        $chassisTypes = (Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction Stop).ChassisTypes
        $portableChassisTypes = @(8, 9, 10, 14, 30, 31, 32)
        if ($chassisTypes | Where-Object { $_ -in $portableChassisTypes }) {
            Write-UpdateLog -Level "WARNING" -Message "BIOS update deferred: this is a portable system but its battery and AC status could not be read."
            return $false
        }

        Write-UpdateLog -Level "INFO" -Message "No battery detected on a non-portable system; BIOS power check considered satisfied."
        return $true
    }

    try {
        $batteryPowerStatus = @(Get-CimInstance -Namespace "root\wmi" -ClassName "BatteryStatus" -ErrorAction Stop)
    }
    catch {
        Write-UpdateLog -Level "WARNING" -Message "BIOS update deferred: unable to read AC power status. Details: $($_.Exception.Message)"
        return $false
    }

    if (-not $batteryPowerStatus) {
        Write-UpdateLog -Level "WARNING" -Message "BIOS update deferred: battery is present but AC power status is unavailable."
        return $false
    }

    $estimatedCharge = [int](($battery | Measure-Object -Property EstimatedChargeRemaining -Minimum).Minimum)
    $isPluggedIn = [bool]($batteryPowerStatus | Where-Object { $_.Active -and $_.PowerOnline })
    if (-not $isPluggedIn) {
        Write-UpdateLog -Level "WARNING" -Message "BIOS update deferred: AC charger is not plugged in. Battery level: $estimatedCharge%."
    }
    elseif ($estimatedCharge -lt 50) {
        Write-UpdateLog -Level "WARNING" -Message "BIOS update deferred: battery level is $estimatedCharge%; at least 50% is required."
    }
    else {
        Write-UpdateLog -Level "INFO" -Message "BIOS power check satisfied: AC power connected and battery level is $estimatedCharge%."
    }

    return ($isPluggedIn -and $estimatedCharge -ge 50)
}

function Write-BitLockerStatus {
    try {
        $volume = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "BitLocker on $($env:SystemDrive): protection $($volume.ProtectionStatus), volume status $($volume.VolumeStatus)."
        if ($volume.VolumeStatus -ne "FullyDecrypted" -and $volume.ProtectionStatus -ne "On") {
            Write-UpdateLog -Level "WARNING" -Message "BitLocker protection is not On. If a BIOS update was just installed it is suspended and only resumes after the restart."
        }
    }
    catch {
        Write-UpdateLog -Level "INFO" -Message "BitLocker status could not be read: $($_.Exception.Message)"
    }
}

function Test-PendingRestart {
    param(
        [bool]$VendorRestartRequired = $false
    )

    $windowsRestartPending = $false
    $persistedVendorRestart = $false

    if ($VendorRestartRequired) {
        $marker = [pscustomobject]@{
            RequestedAt = (Get-Date).ToUniversalTime().ToString("o")
        }
        $marker | ConvertTo-Json | Set-Content -LiteralPath $restartMarkerPath -Encoding UTF8 -ErrorAction Stop
    }

    if (Test-Path -LiteralPath $restartMarkerPath -PathType Leaf) {
        try {
            $markerData = Get-Content -LiteralPath $restartMarkerPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            $requestedAtValue = $markerData.RequestedAt
            if ($requestedAtValue -is [DateTime]) {
                $restartRequestedAt = $requestedAtValue.ToUniversalTime()
            }
            else {
                $restartRequestedAt = [DateTime]::Parse([string]$requestedAtValue, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
            }
            $lastBootAt = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime.ToUniversalTime()
            if ($restartRequestedAt -gt $lastBootAt) {
                $persistedVendorRestart = $true
            }
            else {
                Remove-Item -LiteralPath $restartMarkerPath -Force -ErrorAction Stop
                Write-UpdateLog -Level "INFO" -Message "A system restart occurred after the recorded firmware update; cleared its pending-restart marker."
            }
        }
        catch {
            $persistedVendorRestart = $true
            Write-UpdateLog -Level "WARNING" -Message "Could not validate the saved firmware restart marker; treating a restart as pending. Details: $($_.Exception.Message)"
        }
    }

    $componentBased = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending" -ErrorAction SilentlyContinue
    $windowsUpdate = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired" -ErrorAction SilentlyContinue
    $pendingFileRename = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" -ErrorAction SilentlyContinue).PendingFileRenameOperations

    if ($componentBased -or $windowsUpdate -or $pendingFileRename) {
        $windowsRestartPending = $true
    }
    $vendorRestartPending = $VendorRestartRequired -or $persistedVendorRestart
    $pending = $vendorRestartPending -or $windowsRestartPending

    if ($pending) {
        $pendingSources = @()
        if ($vendorRestartPending) { $pendingSources += "manufacturer update utility or saved firmware marker" }
        if ($windowsRestartPending) { $pendingSources += "Windows pending-restart indicators" }
        Write-UpdateLog -Level "WARNING" -Message "A restart is pending according to $($pendingSources -join ' and '). The computer was not restarted automatically."
        if ($vendorRestartPending) {
            if (Test-BiosUpdatePower) {
                Write-UpdateLog -Level "INFO" -Message "AC power and battery requirements are satisfied for the pending firmware restart."
            }
            else {
                Write-UpdateLog -Level "WARNING" -Message "The pending firmware restart should wait until AC power is connected and battery charge is at least 50%."
            }
            Write-BitLockerStatus
        }
    }
    else {
        Write-UpdateLog -Level "INFO" -Message "No pending restart detected."
    }

    return $pending
}

# ----------------------------------------------------------------------------------------------
# Scheduling / deployment
# ----------------------------------------------------------------------------------------------
function Test-UpdateDue {
    if ($Force -or $script:isDeploymentRun) {
        return $true
    }

    if (-not (Test-Path -LiteralPath $lastSuccessPath -PathType Leaf)) {
        return $true
    }

    try {
        $lastSuccess = [DateTime]::Parse((Get-Content -LiteralPath $lastSuccessPath -Raw -ErrorAction Stop).Trim(), [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
    }
    catch {
        Write-UpdateLog -Level "WARNING" -Message "Could not read the last-success timestamp; treating updates as due. Details: $($_.Exception.Message)"
        return $true
    }

    $ageDays = ([DateTime]::UtcNow - $lastSuccess).TotalDays
    if ($ageDays -lt $updateIntervalDays) {
        Write-UpdateLog -Level "INFO" -Message ("Not due: last successful run was {0:N1} days ago (interval {1} days)." -f $ageDays, $updateIntervalDays)
        return $false
    }

    return $true
}

function Install-PermanentFile {
    param(
        [Parameter(Mandatory)]
        [ValidateSet("Dell", "HP")]
        [string]$Vendor
    )

    if (-not (Test-Path -LiteralPath $permanentFolder)) {
        New-Item -ItemType Directory -Path $permanentFolder -Force | Out-Null
        Write-UpdateLog -Level "INFO" -Message "Created permanent script folder: $permanentFolder"
    }

    # Lock the folder BEFORE anything sensitive is written into it.
    Set-LockedFolderAcl -Path $permanentFolder
    Write-UpdateLog -Level "INFO" -Message "Permissions on $permanentFolder restricted to SYSTEM and Administrators."

    if (-not $script:isDeploymentRun) {
        return
    }

    # Saved copy of this script: identical, except the real password is replaced by the placeholder.
    $replacedLines = 0
    $savedLines = foreach ($line in (Get-Content -LiteralPath $sourceScriptPath -Encoding UTF8 -ErrorAction Stop)) {
        if ($line -match '^\s*\$biosPassword\s*=') {
            $replacedLines++
            '$biosPassword = "<BIOS_PASSWORD>"'
        }
        else {
            $line
        }
    }
    if ($replacedLines -ne 1) {
        throw "Could not create the password-free script copy: expected exactly one `$biosPassword assignment line, found $replacedLines."
    }
    Set-Content -LiteralPath $permanentScript -Value $savedLines -Encoding UTF8 -ErrorAction Stop
    Write-UpdateLog -Level "INFO" -Message "Saved script copy (without the BIOS password) to $permanentScript"

    # Only the installer for this computer's manufacturer is copied.
    $installerName = if ($Vendor -eq "Dell") { $dellInstallerName } else { $hpInstallerName }
    $installerSource = if ($PSScriptRoot) { Join-Path $PSScriptRoot $installerName } else { $null }
    if ($installerSource -and (Test-Path -LiteralPath $installerSource -PathType Leaf)) {
        Copy-Item -LiteralPath $installerSource -Destination $permanentFolder -Force -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Copied package file: $installerName"
    }
    else {
        Write-UpdateLog -Level "WARNING" -Message "Package file $installerName was not found next to the script; it will only work if the vendor tool is already installed."
    }
}

function Register-RecurringTask {
    param(
        [Parameter(Mandatory)]
        [string]$ScriptPath
    )

    if (-not $script:isDeploymentRun -and (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue)) {
        return
    }

    $taskAction = New-ScheduledTaskAction -Execute "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$ScriptPath`""
    $taskTrigger = New-ScheduledTaskTrigger -Daily -At "12:00" -RandomDelay (New-TimeSpan -Hours 2)
    $taskSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -RunOnlyIfNetworkAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 4) -MultipleInstances IgnoreNew
    $taskPrincipal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest

    if (Get-ScheduledTask -TaskName $previousTaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $previousTaskName -Confirm:$false -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Removed previous 7-day scheduled task '$previousTaskName'."
    }

    Register-ScheduledTask -TaskName $taskName -Action $taskAction -Trigger $taskTrigger `
        -Settings $taskSettings -Principal $taskPrincipal -Force -ErrorAction Stop | Out-Null
    Write-UpdateLog -Level "INFO" -Message "Registered SYSTEM task '$taskName': checks daily, runs the updates when the last success is older than $updateIntervalDays days or an earlier run was deferred."
}

# ----------------------------------------------------------------------------------------------
# Vendor helpers
# ----------------------------------------------------------------------------------------------
function Get-InstalledDcuVersion {
    $versionText = (Get-Item -LiteralPath $dcuPath -ErrorAction Stop).VersionInfo.ProductVersion
    $parsedVersion = $null
    if (-not [version]::TryParse($versionText, [ref]$parsedVersion)) {
        throw "Unable to determine the installed Dell Command Update version from '$versionText'."
    }
    return $parsedVersion
}

function Find-Hpia {
    if (-not (Test-Path -LiteralPath $hpiaFolder)) {
        return $null
    }

    $match = Get-ChildItem -LiteralPath $hpiaFolder -Filter "HPImageAssistant.exe" -File -Recurse -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($match) {
        return $match.FullName
    }

    return $null
}

# ----------------------------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------------------------
try {
    if (-not (Test-Path -LiteralPath $logFolder)) {
        New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
    }
    if ((Test-Path -LiteralPath $logPath) -and ((Get-Item -LiteralPath $logPath).Length -gt 5MB)) {
        Move-Item -LiteralPath $logPath -Destination "$logPath.old" -Force
    }

    # Deployment run = not started from the saved copy.
    if ($sourceScriptPath -and (Test-Path -LiteralPath $sourceScriptPath -PathType Leaf)) {
        $script:isDeploymentRun = ((Resolve-Path -LiteralPath $sourceScriptPath).Path -ne $permanentScript)
    }
    $script:passwordProvided = (-not [string]::IsNullOrWhiteSpace($biosPassword)) -and ($biosPassword -ne "<BIOS_PASSWORD>")

    if (-not (Test-UpdateDue)) {
        $script:skipLogCopy = $true
        return
    }

    Write-UpdateLog -Level "INFO" -Message "UpdateFirmware started. Computer: $computerName. Run type: $(if ($script:isDeploymentRun) { 'deployment' } else { 'scheduled/saved copy' })"

    if ($script:isDeploymentRun -and -not $script:passwordProvided) {
        throw "Replace the BIOS password placeholder before deploying this script."
    }

    # Detect the manufacturer first, so unsupported hardware gets no files and no scheduled task.
    $manufacturer = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).Manufacturer
    if ([string]::IsNullOrWhiteSpace($manufacturer)) {
        throw "Unable to determine the computer manufacturer."
    }
    Write-UpdateLog -Level "INFO" -Message "Detected manufacturer: $manufacturer"

    if ($manufacturer -like "*Dell*") {
        $vendor = "Dell"
    }
    elseif ($manufacturer -like "HP*" -or $manufacturer -like "*Hewlett*") {
        $vendor = "HP"
    }
    else {
        throw "Unsupported manufacturer '$manufacturer'."
    }

    Install-PermanentFile -Vendor $vendor
    Initialize-BiosPassword
    Register-RecurringTask -ScriptPath $permanentScript

    $powerReady = Test-BiosUpdatePower

    if ($vendor -eq "Dell") {
        $installDcu = -not (Test-Path -LiteralPath $dcuPath -PathType Leaf)
        if (-not $installDcu) {
            $installedDcuVersion = Get-InstalledDcuVersion
            if ($installedDcuVersion -lt $dcuMinimumVersion) {
                Write-UpdateLog -Level "WARNING" -Message "Installed Dell Command Update version $installedDcuVersion is older than required $dcuMinimumVersion; attempting upgrade."
                $installDcu = $true
            }
        }

        if ($installDcu) {
            $dellInstaller = Resolve-InstallerPath -FileName $dellInstallerName -Label "Dell Command Update"
            Test-InstallerSignature -Path $dellInstaller -SignerPattern "Dell"
            Invoke-NativeProcess -FilePath $dellInstaller -ArgumentList "/s" -Description "Dell Command Update installation" -TimeoutMinutes 30 | Out-Null
        }

        if (-not (Test-Path -LiteralPath $dcuPath -PathType Leaf)) {
            throw "Dell Command Update was not found after installation: $dcuPath"
        }
        $installedDcuVersion = Get-InstalledDcuVersion
        if ($installedDcuVersion -lt $dcuMinimumVersion) {
            throw "Dell Command Update $dcuMinimumVersion or newer is required for encrypted-password-file support. Detected: $installedDcuVersion"
        }

        # dcu-cli needs the Dell Client Management Service running.
        Set-Service -Name "DellClientManagementService" -StartupType Manual -ErrorAction Stop
        $dellService = Get-Service -Name "DellClientManagementService" -ErrorAction Stop
        if ($dellService.Status -ne "Running") {
            Start-Service -Name "DellClientManagementService" -ErrorAction Stop
            $dellService.WaitForStatus("Running", [TimeSpan]::FromSeconds(60))
        }
        Write-UpdateLog -Level "INFO" -Message "Dell Command Update is installed and its service is running."

        $dellScanLog = Join-Path $logFolder "$computerName-dcu-scan.log"
        $dellScanReport = Join-Path $logFolder "$computerName-dcu-scan.xml"
        $dellScanArguments = "/scan -silent -outputLog=`"$dellScanLog`" -report=`"$dellScanReport`""
        $dellScanExitCode = Invoke-NativeProcess -FilePath $dcuPath -ArgumentList $dellScanArguments -Description "Dell update scan" `
            -AllowedExitCodes (@(0, 1, 500) + $dellTransientCodes) -TimeoutMinutes 30

        $dellSkipApply = $false
        if ($dellScanExitCode -in $dellTransientCodes) {
            Write-UpdateLog -Level "WARNING" -Message "Dell Command Update is busy (scan exit code $dellScanExitCode); updates will be retried on the next scheduled run."
            $script:retryNeeded = $true
            $dellSkipApply = $true
        }
        elseif ($dellScanExitCode -eq 500) {
            Write-UpdateLog -Level "INFO" -Message "Dell scan found no applicable updates; the system is up to date."
            $dellSkipApply = $true
        }
        elseif ($dellScanExitCode -eq 1) {
            $script:vendorRestartRequired = $true
        }

        if ($dellSkipApply) {
            # nothing to apply
        }
        elseif ($powerReady) {
            $dellApplyLog = Join-Path $logFolder "$computerName-dcu-apply.log"
            $applyArguments = "/applyUpdates -silent -reboot=disable -forceUpdate=enable -autoSuspendBitLocker=$dellAutoSuspendBitLocker -outputLog=`"$dellApplyLog`""
            $applyArguments += Get-DellEncryptedPasswordArguments

            $dellApplyExitCode = Invoke-NativeProcess -FilePath $dcuPath -ArgumentList $applyArguments -Description "Dell update application" `
                -AllowedExitCodes (@(0, 1, 5, 500, 2500, 2501, 2502) + $dellTransientCodes) -TimeoutMinutes 120

            switch ($dellApplyExitCode) {
                { $_ -eq 1 } {
                    $script:vendorRestartRequired = $true
                }
                { $_ -eq 5 } {
                    Write-UpdateLog -Level "WARNING" -Message "Dell could not apply updates because a restart from an earlier operation is still pending; will retry after the restart."
                    $script:vendorRestartRequired = $true
                    $script:retryNeeded = $true
                }
                { $_ -eq 500 } {
                    Write-UpdateLog -Level "INFO" -Message "Dell reported no updates to apply."
                }
                { $_ -in $dellTransientCodes } {
                    Write-UpdateLog -Level "WARNING" -Message "Dell Command Update is busy (apply exit code $_); updates will be retried on the next scheduled run."
                    $script:retryNeeded = $true
                }
                { $_ -in 2500, 2501, 2502 } {
                    Remove-DellPasswordCache
                    throw "Dell rejected the cached encrypted BIOS password (exit code $_). The cache was removed and will be regenerated on the next run."
                }
            }
        }
        else {
            Write-UpdateLog -Level "WARNING" -Message "Dell update application was skipped until AC power and battery conditions are satisfied."
            $script:retryNeeded = $true
        }
    }
    else {
        $hpiaPath = Find-Hpia
        if (-not $hpiaPath) {
            $hpInstaller = Resolve-InstallerPath -FileName $hpInstallerName -Label "HP Image Assistant"
            Test-InstallerSignature -Path $hpInstaller -SignerPattern "HP Inc|Hewlett-Packard"

            # Extract into the restricted folder (not C:\SWSetup, which regular users can normally write to).
            New-Item -ItemType Directory -Path $hpiaFolder -Force | Out-Null
            Invoke-NativeProcess -FilePath $hpInstaller -ArgumentList ('/s /e /f "{0}"' -f $hpiaFolder) -Description "HP Image Assistant installation" -TimeoutMinutes 30 | Out-Null

            $hpiaPath = Find-Hpia
            if (-not $hpiaPath) {
                throw "HP Image Assistant was not found after installation under: $hpiaFolder"
            }
        }

        Write-UpdateLog -Level "INFO" -Message "HP Image Assistant is installed: $hpiaPath"

        if ($powerReady) {
            $hpReportFolder = Join-Path $hpWorkFolder "Report"
            $hpDownloadFolder = Join-Path $hpWorkFolder "SoftPaqs"
            New-Item -ItemType Directory -Path $hpReportFolder -Force | Out-Null
            New-Item -ItemType Directory -Path $hpDownloadFolder -Force | Out-Null

            $hpPasswordEnvironmentVariable = "HPIA_BIOS_PASSWORD"
            $hpArguments = "/Operation:Analyze /Category:All /Selection:All /Action:Install /Silent /Noninteractive " +
                "/ReportFolder:`"$hpReportFolder`" /SoftpaqDownloadFolder:`"$hpDownloadFolder`" /BIOSPwdEnv:$hpPasswordEnvironmentVariable"

            $previousHpPassword = [Environment]::GetEnvironmentVariable($hpPasswordEnvironmentVariable, "Process")
            [Environment]::SetEnvironmentVariable($hpPasswordEnvironmentVariable, (Get-BiosPassword), "Process")
            try {
                $hpApplyExitCode = Invoke-NativeProcess -FilePath $hpiaPath -ArgumentList $hpArguments -Description "HP update application" `
                    -AllowedExitCodes @(0, 256, 257, 3010) -TimeoutMinutes 120
            }
            finally {
                [Environment]::SetEnvironmentVariable($hpPasswordEnvironmentVariable, $previousHpPassword, "Process")
            }

            if ($hpApplyExitCode -eq 3010) {
                $script:vendorRestartRequired = $true
            }
            elseif ($hpApplyExitCode -in 256, 257) {
                Write-UpdateLog -Level "INFO" -Message "HP Image Assistant reported no applicable recommendations (exit code $hpApplyExitCode); the system is up to date."
            }
        }
        else {
            Write-UpdateLog -Level "WARNING" -Message "HP update application was skipped until AC power and battery conditions are satisfied."
            $script:retryNeeded = $true
        }
    }

    Test-PendingRestart -VendorRestartRequired $script:vendorRestartRequired | Out-Null

    if ($script:retryNeeded) {
        Write-UpdateLog -Level "WARNING" -Message "Updates were deferred; the next daily scheduled run will try again."
    }
    else {
        Set-Content -LiteralPath $lastSuccessPath -Value ([DateTime]::UtcNow.ToString("o")) -Encoding ASCII -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Run recorded as successful; next updates are due in $updateIntervalDays days."
    }
    Write-UpdateLog -Level "INFO" -Message "UpdateFirmware completed. No automatic restart was initiated."
}
catch {
    $script:exitCode = 1
    Write-UpdateLog -Level "ERROR" -Message "$($_.Exception.Message) (script line $($_.InvocationInfo.ScriptLineNumber))"
}
finally {
    Copy-UpdateLog
    exit $script:exitCode
}
