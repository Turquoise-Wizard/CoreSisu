# How UpdateFirmware.ps1 works

Moved from CLAUDE.md, which keeps only the rules every task needs. The full text of each rule is here.

## What this is

A single PowerShell script, `UpdateFirmware.ps1`. It installs the vendor update tool on Dell, HP or Lenovo machines and silently applies BIOS, firmware and driver updates **without ever restarting the computer**. It is meant to be deployed through SCCM, a share or USB. After that it maintains itself through a daily scheduled task that runs as SYSTEM.

Other files in the repo:
- `Dell_Command_Update_5.7.2.EXE`: the Dell Command | Update installer (about 100 MB). The script refers to it by name in `$dellInstallerName`.
- `HP_Image-Assistant_5.3.4.exe`: the HP Image Assistant installer (`$hpInstallerName`).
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
- `Invoke-LenovoUpdate` runs SU Helper with `-autoupdate -reboottype 0,3,5 -noreboot`. Packages that need a restart are installed, but the restart is never done. If `$lenovoSuspendBitLockerForBios` is true, a `-scanonly` run first finds out whether a BIOS package is pending, and BitLocker is then suspended for one restart (`Suspend-BitLocker -RebootCount 1`) before the install. If this run suspended BitLocker, the `finally` block calls `Resume-BitLocker` only when the outcome shows that no BIOS update was staged: the update was declined, SU Helper was busy or reported a parameter error (exit 1), or every pending BIOS row is still in the history and changed to a failed status. SU Helper's exit code 0 only means the update session was triggered, so the session may still be running when the history is read. That is why an unchanged BIOS row also counts as unknown. In every other case (a staged BIOS, an unchanged BIOS row, exit 3, a timeout, an unreadable history, a missing row or an unrecognized status) BitLocker stays suspended with a WARNING and resumes itself after the next restart. Staying suspended is the safer mistake: a staged BIOS flashed with BitLocker on can ask for the recovery key. If it is false, BIOS packages are left out. A BIOS package whose reboot type is `RebootForced` is skipped by SU Helper, so after the other updates `Install-LenovoBiosUpdate` stages it with Lenovo's own `winuptp.exe -s` (never `-r`): it reads the package descriptor, downloads the installer from `download.lenovo.com`, checks the SHA-256 and the signatures, suspends BitLocker for one restart and records `LenovoBiosStaged.json`. The update completes when the user restarts, not shuts down. Exit codes 0, 14 and 3010 mean staged, 1 and 2 are staged but unconfirmed, 13 defers and 3 to 11 fail and resume BitLocker. `WINUPTP.log` is copied to the log folder. Lenovo's own logs are copied in every case, named `<PC>-Lenovo-<component>-<file>.log`.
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
