#Requires -RunAsAdministrator
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$computerName = $env:COMPUTERNAME
$logFolder = "C:\Temp"
$logPath = Join-Path $logFolder "$computerName-UpdateFirmware.log"
$networkLogFolder = "\\hus.fi\hussccmfs\Siirto\WilleS\PS\UpdateFirmware"
$permanentFolder = "C:\ProgramData\Manufacturer-Updates"
$restartMarkerPath = Join-Path $permanentFolder "FirmwareRestartPending.json"
$biosPassword = "<BIOS_PASSWORD>"
$sourceScriptPath = $PSCommandPath
$dellInstallerSrc = Join-Path $PSScriptRoot "DCU_M9H5F_WIN64_5.7.2_A00.exe"
$hpInstallerSrc = Join-Path $PSScriptRoot "hp-hpia-5.3.4.exe"
$dcuPath = Join-Path $env:SystemDrive "Program Files\Dell\CommandUpdate\dcu-cli.exe"
$dcuMinimumVersion = [version]"5.7.2"
$hpiaPath = Join-Path $env:SystemDrive "SWSetup\HPIA\HPImageAssistant.exe"
$taskName = "ManufacturerFirmwareUpdates-30Day"
$previousTaskName = "ManufacturerFirmwareUpdates-Weekly"
$script:exitCode = 0
$script:vendorRestartRequired = $false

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
    try {
        if (-not (Test-Path -LiteralPath $networkLogFolder)) {
            Write-UpdateLog -Level "WARNING" -Message "Network log folder is unavailable: $networkLogFolder"
            return
        }

        Write-UpdateLog -Level "INFO" -Message "Copying log to $networkLogFolder"
        Copy-Item -LiteralPath $logPath -Destination $networkLogFolder -Force -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Log copy completed; this confirmation is recorded locally."
    }
    catch {
        Write-UpdateLog -Level "WARNING" -Message "Log copy failed: $($_.Exception.Message)"
    }
}

function Invoke-NativeProcess {
    param(
        [Parameter(Mandatory)]
        [string]$FilePath,

        [Parameter(Mandatory)]
        [string]$ArgumentList,

        [Parameter(Mandatory)]
        [string]$Description,

        [int[]]$AllowedExitCodes = @(0)
    )

    Write-UpdateLog -Level "INFO" -Message "Starting: $Description"
    $process = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -Wait -PassThru -NoNewWindow -ErrorAction Stop
    if ($process.ExitCode -in $AllowedExitCodes) {
        Write-UpdateLog -Level "INFO" -Message "$Description completed with exit code $($process.ExitCode)"
        return $process.ExitCode
    }

    throw "$Description failed with exit code $($process.ExitCode): $FilePath"
}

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
            $restartRequestedAt = [DateTime]::Parse($markerData.RequestedAt).ToUniversalTime()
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
        }
    }
    else {
        Write-UpdateLog -Level "INFO" -Message "No pending restart detected."
    }

    return $pending
}

function Install-PermanentFile {
    if (-not (Test-Path -LiteralPath $permanentFolder)) {
        New-Item -ItemType Directory -Path $permanentFolder -Force | Out-Null
        Write-UpdateLog -Level "INFO" -Message "Created permanent script folder: $permanentFolder"
    }

    $sourceScript = $sourceScriptPath
    $permanentScript = Join-Path $permanentFolder "UpdateFirmware.ps1"
    if ($sourceScript -and (Test-Path -LiteralPath $sourceScript -PathType Leaf) -and
        ((Resolve-Path -LiteralPath $sourceScript).Path -ne $permanentScript)) {
        Copy-Item -LiteralPath $sourceScript -Destination $permanentScript -Force -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Copied update script to $permanentScript"

        foreach ($sourceFile in @($dellInstallerSrc, $hpInstallerSrc)) {
            if (Test-Path -LiteralPath $sourceFile -PathType Leaf) {
                Copy-Item -LiteralPath $sourceFile -Destination $permanentFolder -Force -ErrorAction Stop
                Write-UpdateLog -Level "INFO" -Message "Copied package file: $(Split-Path -Leaf $sourceFile)"
            }
        }
    }

    return $permanentScript
}

function Register-RecurringTask {
    param(
        [Parameter(Mandatory)]
        [string]$ScriptPath
    )

    $taskAction = New-ScheduledTaskAction -Execute "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
    $taskTrigger = New-ScheduledTaskTrigger -Daily -DaysInterval 30 -At (Get-Date).AddDays(30)
    $taskSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $taskPrincipal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest

    if (Get-ScheduledTask -TaskName $previousTaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $previousTaskName -Confirm:$false -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Removed previous 7-day scheduled task '$previousTaskName'."
    }

    Register-ScheduledTask -TaskName $taskName -Action $taskAction -Trigger $taskTrigger `
        -Settings $taskSettings -Principal $taskPrincipal -Force -ErrorAction Stop | Out-Null
    Write-UpdateLog -Level "INFO" -Message "Registered SYSTEM task '$taskName' to first run in 30 days and repeat every 30 days."
}

try {
    if (-not (Test-Path -LiteralPath $logFolder)) {
        New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
    }

    Write-UpdateLog -Level "INFO" -Message "UpdateFirmware started. Computer: $computerName"
    if ([string]::IsNullOrWhiteSpace($biosPassword) -or $biosPassword -eq "<BIOS_PASSWORD>") {
        throw "Replace the BIOS password placeholder before deploying this script."
    }

    $permanentScript = Install-PermanentFile
    Register-RecurringTask -ScriptPath $permanentScript

    $manufacturer = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).Manufacturer
    if ([string]::IsNullOrWhiteSpace($manufacturer)) {
        throw "Unable to determine the computer manufacturer."
    }
    Write-UpdateLog -Level "INFO" -Message "Detected manufacturer: $manufacturer"

    $powerReady = Test-BiosUpdatePower

    if ($manufacturer -like "*Dell*") {
        $installDcu = -not (Test-Path -LiteralPath $dcuPath -PathType Leaf)
        if (-not $installDcu) {
            $installedDcuVersionText = (Get-Item -LiteralPath $dcuPath -ErrorAction Stop).VersionInfo.ProductVersion
            $installedDcuVersion = $null
            if (-not [version]::TryParse($installedDcuVersionText, [ref]$installedDcuVersion)) {
                throw "Unable to determine the installed Dell Command Update version from '$installedDcuVersionText'."
            }
            if ($installedDcuVersion -lt $dcuMinimumVersion) {
                Write-UpdateLog -Level "WARNING" -Message "Installed Dell Command Update version $installedDcuVersion is older than required $dcuMinimumVersion; attempting upgrade."
                $installDcu = $true
            }
        }

        if ($installDcu) {
            $dellPackage = Join-Path $permanentFolder "DCU_M9H5F_WIN64_5.7.2_A00.exe"
            if ($PSScriptRoot -ne $permanentFolder -and (Test-Path -LiteralPath $dellPackage -PathType Leaf)) {
                $dellInstaller = $dellPackage
            }
            elseif (Test-Path -LiteralPath $dellInstallerSrc -PathType Leaf) {
                $dellInstaller = $dellInstallerSrc
            }
            else {
                throw "Dell installer not found."
            }

            Invoke-NativeProcess -FilePath $dellInstaller -ArgumentList "/s" -Description "Dell Command Update installation"
        }

        if (-not (Test-Path -LiteralPath $dcuPath -PathType Leaf)) {
            throw "Dell Command Update was not found after installation: $dcuPath"
        }
        $installedDcuVersionText = (Get-Item -LiteralPath $dcuPath -ErrorAction Stop).VersionInfo.ProductVersion
        $installedDcuVersion = $null
        if (-not [version]::TryParse($installedDcuVersionText, [ref]$installedDcuVersion) -or $installedDcuVersion -lt $dcuMinimumVersion) {
            throw "Dell Command Update $dcuMinimumVersion or newer is required for encrypted-password-file support. Detected: $installedDcuVersionText"
        }

        Set-Service -Name "DellClientManagementService" -StartupType Manual -ErrorAction Stop
        Write-UpdateLog -Level "INFO" -Message "Dell Command Update is installed."
        $dellScanExitCode = Invoke-NativeProcess -FilePath $dcuPath -ArgumentList "/scan -silent" -Description "Dell update scan" -AllowedExitCodes @(0, 1)
        if ($dellScanExitCode -eq 1) {
            $script:vendorRestartRequired = $true
        }

        if ($powerReady) {
            $applyArguments = "/applyUpdates -silent -reboot=disable -forceUpdate=enable"

            $dellPasswordDirectory = Join-Path $logFolder ("DCU-" + $computerName + "-" + [Guid]::NewGuid().ToString("N"))
            $dellEncryptedPasswordFile = Join-Path $dellPasswordDirectory "encryptedPassword.txt"
            $dellEncryptionKey = "Aa1" + [Guid]::NewGuid().ToString("N")
            New-Item -ItemType Directory -Path $dellPasswordDirectory -Force | Out-Null
            try {
                $generatePasswordArguments = "/generateEncryptedPassword -encryptionKey=`"$dellEncryptionKey`" -password=`"$biosPassword`" -outputPath=`"$dellPasswordDirectory`""
                Invoke-NativeProcess -FilePath $dcuPath -ArgumentList $generatePasswordArguments -Description "Dell encrypted BIOS password generation"
                if (-not (Test-Path -LiteralPath $dellEncryptedPasswordFile -PathType Leaf)) {
                    throw "Dell did not create the expected encrypted password file: $dellEncryptedPasswordFile"
                }

                $applyArguments += " -encryptedPasswordFile=`"$dellEncryptedPasswordFile`" -encryptionKey=`"$dellEncryptionKey`""
                $dellApplyExitCode = Invoke-NativeProcess -FilePath $dcuPath -ArgumentList $applyArguments -Description "Dell update application" -AllowedExitCodes @(0, 1)
                if ($dellApplyExitCode -eq 1) {
                    $script:vendorRestartRequired = $true
                }
            }
            finally {
                if (Test-Path -LiteralPath $dellPasswordDirectory) {
                    Remove-Item -LiteralPath $dellPasswordDirectory -Recurse -Force -ErrorAction Stop
                    Write-UpdateLog -Level "INFO" -Message "Removed temporary Dell encrypted-password file and folder."
                }
            }
        }
        else {
            Write-UpdateLog -Level "WARNING" -Message "Dell update application was skipped until AC power and battery conditions are satisfied."
        }
    }
    elseif ($manufacturer -like "HP*" -or $manufacturer -like "*Hewlett*") {
        if (-not (Test-Path -LiteralPath $hpiaPath -PathType Leaf)) {
            $hpPackage = Join-Path $permanentFolder "hp-hpia-5.3.4.exe"
            if ($PSScriptRoot -ne $permanentFolder -and (Test-Path -LiteralPath $hpPackage -PathType Leaf)) {
                $hpInstaller = $hpPackage
            }
            elseif (Test-Path -LiteralPath $hpInstallerSrc -PathType Leaf) {
                $hpInstaller = $hpInstallerSrc
            }
            else {
                throw "HP Image Assistant installer not found."
            }

            Invoke-NativeProcess -FilePath $hpInstaller -ArgumentList "/s /e" -Description "HP Image Assistant installation"
        }

        if (-not (Test-Path -LiteralPath $hpiaPath -PathType Leaf)) {
            throw "HP Image Assistant was not found after installation: $hpiaPath"
        }

        Write-UpdateLog -Level "INFO" -Message "HP Image Assistant is installed."

        if ($powerReady) {
            $hpArguments = "/Operation:Analyze /Category:All /Selection:All /Action:Install /Silent /Noninteractive"
            if (-not [string]::IsNullOrWhiteSpace($biosPassword)) {
                $hpPasswordEnvironmentVariable = "HPIA_BIOS_PASSWORD"
                $previousHpPassword = [Environment]::GetEnvironmentVariable($hpPasswordEnvironmentVariable, "Process")
                [Environment]::SetEnvironmentVariable($hpPasswordEnvironmentVariable, $biosPassword, "Process")
                $hpArguments += " /BIOSPwdEnv:$hpPasswordEnvironmentVariable"
            }

            try {
                $hpApplyExitCode = Invoke-NativeProcess -FilePath $hpiaPath -ArgumentList $hpArguments -Description "HP update application" -AllowedExitCodes @(0, 3010)
                if ($hpApplyExitCode -eq 3010) {
                    $script:vendorRestartRequired = $true
                }
            }
            finally {
                if (-not [string]::IsNullOrWhiteSpace($biosPassword)) {
                    [Environment]::SetEnvironmentVariable($hpPasswordEnvironmentVariable, $previousHpPassword, "Process")
                }
            }
        }
        else {
            Write-UpdateLog -Level "WARNING" -Message "HP update application was skipped until AC power and battery conditions are satisfied."
        }
    }
    else {
        throw "Unsupported manufacturer '$manufacturer'."
    }

    Test-PendingRestart -VendorRestartRequired $script:vendorRestartRequired | Out-Null
    Write-UpdateLog -Level "INFO" -Message "UpdateFirmware completed. No automatic restart was initiated."
}
catch {
    $script:exitCode = 1
    Write-UpdateLog -Level "ERROR" -Message $_.Exception.Message
}
finally {
    Copy-UpdateLog
    exit $script:exitCode
}
