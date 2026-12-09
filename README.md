<div align="center">

<img src="assets/Banner.png" alt="CoreSisu" width="1340" />

**Lightweight package that goes in, updates, gets out.**

**Automated zero-touch BIOS/UEFI, firmware and driver updater for Dell, HP, and Lenovo machines.**

[![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Linux-0078D6?style=for-the-badge&logo=windows)](#prerequisites)
[![Vendors](https://img.shields.io/badge/Vendors-Dell%20%7C%20HP%20%7C%20Lenovo-ff4b4b?style=for-the-badge)](#supported-vendors)
[![Shell](https://img.shields.io/badge/PowerShell-5.1%2B%20%2F%207-5391FE?style=for-the-badge&logo=powershell)](#usage)
[![License: MIT](https://img.shields.io/badge/License-MIT-00ff9d.svg?style=for-the-badge)](LICENSE)
  
[Features](#-features) • [Supported Vendors](#-supported-vendors) • [Quick Start](#-quick-start) • [CLI Flags](#-cli-flags) • [Safety Checks](#-safety-checks)

</div>

--- 

## ⚡ Why CoreSisu?

**CoreSisu** combines hardware management with Finnish *sisu* automatically detecting the host manufacturer via SMBIOS/WMI, bootstrapping the official vendor CLI engine silently, and pushing through critical BIOS, UEFI, Thunderbolt, firmware and driver updates in one resilient pass.

Deploy from anywhere, kick back and watch the logs roll in.

## 🚀 Features

- [x]  **Auto-Vendor Detection:** Queries system BIOS/baseboard info to route execution to Dell, HP, or Lenovo pipelines automatically.
- [x]  **Silent & Zero-Touch:** Built for RMM tools (Intune, SCCM, NinjaOne, Ansible) with full headless execution.
- [x]  **Pre-Flight Safety Guards:** Automatically aborts if AC power is disconnected, battery is below 30%, or BitLocker suspension fails.
- [x]  **BitLocker Aware:** Safely suspends BitLocker protection for 1 reboot cycle prior to flashing UEFI/BIOS, preventing recovery key lockouts.
- [x]  **Structured Logging:** Outputs clean JSON and plain-text transcripts for easy auditing and compliance reporting.

## 🏭 Supported Vendors

| Vendor | Underlying Engine | Supported Updates |
| :--- | :--- | :--- |
| **Dell** | Dell Command \| Update (`dcu-cli.exe`) | BIOS, Firmware, Drivers, Docks, Thunderbolt |
| **HP** | HP Image Assistant (`HPImageAssistant.exe`) / CMSL | BIOS, Firmware, Drivers, Critical Drivers, Firmware |
| **Lenovo** | Lenovo Commercial Vantage / `LSUClient` | BIOS, Firmware, Drivers, Embedded Controller, Intel ME |

> **Note:** On Linux systems, CoreSisu wraps `fwupd` (`fwupdmgr`) to pull verified LVFS capsules across all three vendors.

## 🛠 Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/Turquoise-Wizard/Update-Firmware.git
```
### 2. Run an interactive scan (Dry Run)
Check which BIOS and firmware updates are available without installing them:

```powershell
.\Invoke-CoreSisu.ps1 -ScanOnly
```
### 3. Deploy updates silently
Apply all critical BIOS and firmware updates and defer reboot to the user:

```powershell
.\Invoke-CoreSisu.ps1 -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass
```

## 🎛 CLI Flags

| Flag | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `-ScanOnly` | `switch` | `false` | Audits current BIOS and firmware versions against vendor catalogs without installing anything. |
| `-Silent` | `switch` | `false` | Suppresses interactive prompts and vendor UI windows for headless/RMM runs. |
| `-IncludeDrivers` | `switch` | `false` | Expands updates beyond BIOS/UEFI to include chipset, Wi-Fi, and dock drivers. |
| `-SusBitLocker` | `switch` | `false` | Suspends BitLocker for one reboot cycle when a BIOS update is queued. |
| `-RebootBehavior` | `string` | `Defer` | Controls reboot handling after updates: `Force`, `Defer`, or `None`. |
| `-LogPath` | `string` | `C:\ProgramData\CoreSisu\Logs` | Directory where `.log` and `.json` execution reports are saved. |

## 🛡 Safety Checks

Flashing firmware carries inherent risk. Before executing any write operation, **CoreSisu** enforces pre-flight checks to prevent bricked devices or recovery lockouts:

1. **Admin / Root Verification** — Exits immediately with code `1001` if not running with elevated privileges.
2. **Waits for other installs** - Delays scan/install/restart if there's another updates or restarts pending and continues later, all logged.
3. **AC Power Check** — Confirms the system is connected to charger/power (`BatteryStatus == 2`).
4. **Battery Threshold** — Requires at least `30%` battery charge even while plugged into AC power.
5. **Doesn't force restarts** - Installs updates and lets end user decide when to restart.
6. **Checksum & Source Validation** — Uses only vendor-signed catalogs and HTTPS endpoints.

## 🤝 Contributing

Contributions and pull requests are welcome! Whether you are adding support for additional OEMs (such as ASUS, Fujitsu, or Microsoft Surface), improving vendor CLI handling, or refining Linux `fwupd` parsing:

1. **Open an issue first** to share your idea or reproduction details and align on the approach.
2. **Fork & branch** from `main` with a clear, descriptive branch name.
3. **Test & submit a PR** including clear usage notes and safety considerations.
