#Requires -RunAsAdministrator
#Installs Dell Command Update / HP Image Assistant from local copies (same folder as this script) if missing,
#then silently applies updates. Run as admin or SYSTEM.

#Local installers - keep these in the same folder as this script
$dellInstallerSrc = Join-Path $PSScriptRoot "DCU_M9H5F_WIN64_5.7.2_A00.exe"
$hpInstallerSrc = Join-Path $PSScriptRoot "hp-hpia-5.3.4.exe"
$dcuPath = Join-Path $env:SystemDrive "Program Files\Dell\CommandUpdate\dcu-cli.exe"
$hpiaPath = Join-Path $env:SystemDrive "SWSetup\HPIA\HPImageAssistant.exe"

if ([string]::IsNullOrWhiteSpace($HpBiosPwdFile)) {
    $localHpBiosPwdFile = Join-Path $PSScriptRoot "BPW.bin"
    $installedHpBiosPwdFile = Join-Path $env:SystemDrive "SWSetup\HPIA\BPW.bin"
    if (Test-Path -LiteralPath $localHpBiosPwdFile -PathType Leaf) {
        $HpBiosPwdFile = $localHpBiosPwdFile
    }
    elseif (Test-Path -LiteralPath $installedHpBiosPwdFile -PathType Leaf) {
        $HpBiosPwdFile = $installedHpBiosPwdFile
    }
}

function Invoke-NativeProcess {
    param(
        [Parameter(Mandatory)]
        [string]$FilePath,

        [Parameter(Mandatory)]
        [string]$ArgumentList,

        [Parameter(Mandatory)]
        [string]$Description
    )

    $process = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -Wait -PassThru -NoNewWindow -ErrorAction Stop
    if ($process.ExitCode -ne 0) {
        throw "$Description failed with exit code $($process.ExitCode): $FilePath"
    }
}

function ConvertFrom-SecureStringText {
    param(
        [Parameter(Mandatory)]
        [SecureString]$Value
    )

    $pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
    try {
        return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

try {
    $manufacturer = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).Manufacturer
    if ([string]::IsNullOrWhiteSpace($manufacturer)) {
        throw "Unable to determine the computer manufacturer."
    }

    if ($manufacturer -like "*Dell*") {
        if (-not (Test-Path -LiteralPath $dcuPath -PathType Leaf)) {
            if (-not (Test-Path -LiteralPath $dellInstallerSrc -PathType Leaf)) {
                throw "Dell installer not found: $dellInstallerSrc"
            }

            Invoke-NativeProcess -FilePath $dellInstallerSrc -ArgumentList "/s" -Description "Dell Command Update installation"
        }

        if (-not (Test-Path -LiteralPath $dcuPath -PathType Leaf)) {
            throw "Dell Command Update was not found after the installation attempt: $dcuPath"
        }

        Set-Service -Name "DellClientManagementService" -StartupType Manual -ErrorAction Stop
        Invoke-NativeProcess -FilePath $dcuPath -ArgumentList "/scan -silent" -Description "Dell update scan"

        $applyArguments = "/applyUpdates -silent -reboot=disable -forceUpdate=enable"
        $hasEncryptedPassword = $null -ne $DellEncryptedPassword
        $hasEncryptionKey = $null -ne $DellEncryptionKey
        if ($hasEncryptedPassword -xor $hasEncryptionKey) {
            throw "Both DellEncryptedPassword and DellEncryptionKey must be supplied for BIOS updates."
        }
        if ($hasEncryptedPassword) {
            $encryptedPasswordText = ConvertFrom-SecureStringText -Value $DellEncryptedPassword
            $encryptionKeyText = ConvertFrom-SecureStringText -Value $DellEncryptionKey
            $applyArguments += " -encryptedPassword=`"$encryptedPasswordText`" -encryptionKey=`"$encryptionKeyText`""
        }

        Invoke-NativeProcess -FilePath $dcuPath -ArgumentList $applyArguments -Description "Dell update application"
    }
    elseif ($manufacturer -like "HP*" -or $manufacturer -like "*Hewlett*") {
        if (-not (Test-Path -LiteralPath $hpiaPath -PathType Leaf)) {
            if (-not (Test-Path -LiteralPath $hpInstallerSrc -PathType Leaf)) {
                throw "HP installer not found: $hpInstallerSrc"
            }

            Invoke-NativeProcess -FilePath $hpInstallerSrc -ArgumentList "/s /e" -Description "HP Image Assistant installation"
        }

        if (-not (Test-Path -LiteralPath $hpiaPath -PathType Leaf)) {
            throw "HP Image Assistant was not found after the installation attempt: $hpiaPath"
        }

        $hpArguments = "/Operation:Analyze /Category:All /Selection:All /Action:Install /Silent /Noninteractive"
        if (-not [string]::IsNullOrWhiteSpace($HpBiosPwdFile)) {
            if (-not (Test-Path -LiteralPath $HpBiosPwdFile -PathType Leaf)) {
                throw "HP BIOS password file not found: $HpBiosPwdFile"
            }
            $hpArguments += " /BIOSPwdFile=`"$HpBiosPwdFile`""
        }

        Invoke-NativeProcess -FilePath $hpiaPath -ArgumentList $hpArguments -Description "HP update application"
    }
    else {
        throw "Unsupported manufacturer '$manufacturer'. This script supports Dell and HP/Hewlett-Packard systems."
    }
}
catch {
    Write-Error $_
    exit 1
}
