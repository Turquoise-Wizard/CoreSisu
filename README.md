<div align="center">

<img src="assets/Banner.png" alt="CoreSisu" width="1340" />

**Lightweight package that goes in, updates, gets out.**

**Automated BIOS/UEFI, firmware and driver updates for Dell, HP and Lenovo computers, without forced restarts.**

![Platform](https://img.shields.io/badge/Platform-Windows-0078D6?style=for-the-badge&logo=windows)
[![Vendors](https://img.shields.io/badge/Vendors-Dell%20%7C%20HP%20%7C%20Lenovo-ff4b4b?style=for-the-badge)](#-supported-vendors)
![Shell](https://img.shields.io/badge/Windows%20PowerShell-5.1-5391FE?style=for-the-badge&logo=powershell)

[How it works](#-how-it-works) • [Supported vendors](#-supported-vendors) • [Quick start](#-quick-start) • [Safety checks](#-safety-checks) • [Logs](#-logs) • [Development](#-development)

</div>

---

> [!WARNING]
> **Not ready for Lenovo computers yet.** Lenovo support is still being tested, and no BIOS update has been installed on the test ThinkPad yet. Don't deploy this to Lenovo computers for now.

## ⚡ Why CoreSisu?

**CoreSisu** combines hardware maintenance with Finnish *sisu*. One script, `UpdateFirmware.ps1`, detects the manufacturer, installs the manufacturer's own update tool and applies the updates silently. You deploy it once, and it then keeps the computer up to date by itself.

## 🚀 How it works

1. **You deploy it once** from Intune/SCCM, a network share or a USB drive.
2. **It sets itself up.** It saves a copy of itself without the BIOS password in `C:\ProgramData\Manufacturer-Updates`, which only SYSTEM and Administrators can open. The password is stored encrypted and can only be decrypted on that computer.
3. **It updates right away**, as part of the deployment run.
4. **It checks every day.** A scheduled task named `ManufacturerFirmwareUpdates` starts between 12:00 and 14:00. It installs updates only when the last successful run is at least 14 days old.
5. **It tries again the next day** if it had to wait, for example because the charger wasn't connected.

The script never restarts the computer. It logs that a restart is needed, and the user decides when.

## 🏭 Supported vendors

| Vendor | Update tool | Status |
| :--- | :--- | :--- |
| **Dell** | Dell Command \| Update 5.7.2 | Supported |
| **HP** | HP Image Assistant 5.3.4 | Supported |
| **Lenovo** (ThinkPad, ThinkCentre, ThinkStation) | Lenovo Commercial Vantage service with SU Helper | In testing, don't deploy |

Other manufacturers and other Lenovo models are rejected with an error in the log.

On Lenovo computers the script also removes the Lenovo Vantage app, Lenovo System Update, Lenovo Now and Lenovo Service Bridge, and switches off Lenovo's own update schedule.

## 🛠 Quick start

> [!CAUTION]
> There is no scan-only or test mode. Running the script installs updates, including BIOS updates.

### Requirements

- Windows with Windows PowerShell 5.1
- Administrator rights
- The computer's BIOS password
- [Git LFS](https://git-lfs.com), to download the full Lenovo package when you clone the repository

### 1. Get the files

```powershell
git lfs install
git clone https://github.com/Turquoise-Wizard/Update-Firmware.git
```

### 2. Prepare a deployment folder

Copy these to a folder **outside the repository**:

- `UpdateFirmware.ps1`
- `Dell_Command_Update_5.7.2.EXE` for Dell
- `HP_Image-Assistant_5.3.4.exe` for HP
- the `LenovoCommercialVantage` folder for Lenovo

In the copied script:

- Put the real password on the `$biosPassword = '<BIOS_PASSWORD>'` line. Keep it on one line, and write a `'` inside the password as `''`.
- Change `$networkLogFolderPath` to your own log share.

**Never commit a script that contains the real password.** Limit who can read the deployment folder, because the password is in plain text there.

### 3. Run it as administrator

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\UpdateFirmware.ps1
```

Nothing is shown on the screen. Follow the progress in the [log](#-logs). The exit code is `0` when the run succeeded or was postponed, and `1` when it failed.

### Run it again without waiting 14 days

`-Force` is the script's only option. It skips the 14-day check on the saved copy:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File 'C:\ProgramData\Manufacturer-Updates\UpdateFirmware.ps1' -Force
```

## 🛡 Safety checks

- **No forced restarts.** The manufacturers' tools are also told not to restart the computer.
- **Power.** Updates start only when the charger is connected and the battery is at least 50% full. Desktops without a battery pass this check.
- **BitLocker.** Protection is suspended until the next restart when a BIOS update needs it, so that Windows doesn't ask for the recovery key.
- **Signatures.** The installers must have a valid digital signature from Dell, HP or Lenovo.
- **Busy tools.** If the Dell or Lenovo tool is already running another update, the script tries again the next day.

## 📄 Logs

There is one log file: `C:\Temp\<COMPUTERNAME>-UpdateFirmware.log`. After each update run, the script copies it to the share set in `$networkLogFolderPath`. When the file grows over 5 MB, only the newest 5000 lines are kept.

**Wait until the run has ended before you restart the computer.** The log then says `UpdateFirmware completed` or shows an `[ERROR]` line. On Lenovo computers the script can wait up to two hours for Lenovo's tool, and the log says every 5 minutes that it is still working.

Scheduled runs use the SYSTEM account, so **the computer accounts need write access to the share**, for example through the *Domain Computers* group. If the share can't be reached, the script logs a warning and continues.

## 🧪 Development

The tests use simulated tools, so they don't install anything. They need Pester 5 and PSScriptAnalyzer:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1
```

- [docs/architecture.md](docs/architecture.md): how the script works in detail, with the exit codes of each tool
- [docs/powershell-style.md](docs/powershell-style.md): code style
- [PROBLEMS.txt](PROBLEMS.txt): known problems and open questions
