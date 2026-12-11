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
  - `AppPackage\`: the msixbundle. It is not confirmed that `Install -ThinInstaller` extracts the Vantage service setup from it (B23 in `PROBLEMS.txt`), so it stays until the ThinkPad test shows that it is not needed.
  - `LVSAddins\`: the add-ins. The owner removed the ones that aren't needed; `LenovoSystemUpdateAddin` and `VantageCoreAddin` are required.
  - `VantageDisableAutomaticSystemUpdates.reg`: a group-policy file. It is **not** used, because this project never writes group policies.
  - The msixbundle is about 525 MB, which is over GitHub's 100 MB file limit without Git LFS.
- `tests\`: Pester tests, one file for each area (for example `LenovoSession`, `LenovoBios`, `LenovoUpdate` and `NativeProcess`). They load the script through its AST and never run the main block. `TestHelper.ps1` points `$logPath` to the test drive, so no test writes to the real log in `C:\Temp`. Run them with `tests\Invoke-Test.ps1`. Test data for Lenovo files must have the structure of a real file (the real root element, its siblings and the element order). The unit tests did not catch that `Get-LenovoPendingUpdate` read the wrong root element (it read 0 packages from the real `UpdateTaskList.xml`), because the fixture had the same wrong root.
- `README.md`: what the script does and how to deploy it.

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
2. **Scheduled run** (the saved copy). `Test-UpdateDue` returns early, without copying the log, unless `LastSuccess.txt` is at least 14 days old (`$updateIntervalDays`) or `-Force` is passed. A deferred run does not write `LastSuccess.txt`, so the next daily trigger tries again.

The main flow at the bottom of the script:

- shorten the log if it is over 5 MB (`Limit-UpdateLog`).
- on a deployment run without a real password, throw before anything else happens (a deployment run is always due, so this check comes first for every vendor).
- detect the manufacturer (`Get-UpdateVendor`): `*Dell*` means Dell; `HP*` or `*Hewlett*` means HP; `*Lenovo*` means Lenovo, but only when the model is a ThinkPad, ThinkCentre or ThinkStation (any other Lenovo is rejected as unsupported); anything else throws.
- on Lenovo, run `Remove-LenovoVantageApp` and `Set-LenovoVantageConfiguration` every day, before the due check (see the Lenovo branch). If it removed anything, the log is still copied to the share.
- log the start of the run, the vendor and the time of the last restart. When the previous run stops in the middle of the log, that time shows whether a restart cut it off.
- run `Install-PermanentFile`, then `Initialize-BiosPassword`, then `Register-RecurringTask`.
- run the power gate `Test-BiosUpdatePower`: AC power plus at least 50% battery. A desktop without a battery passes. A portable chassis whose battery cannot be read is deferred.
- apply the vendor updates (the three branches are described below).
- run `Test-PendingRestart`. It writes or validates `FirmwareRestartPending.json` against the last boot time and checks the Windows reboot-pending registry keys.
- write `LastSuccess.txt` if nothing was deferred.
- in `finally`, copy the log to the network share and run `exit $script:exitCode` (0 on success, 1 on error).

**Dell branch:**
- installs or upgrades Dell Command | Update to at least 5.7.2, which is needed for encrypted-password-file support, then starts `DellClientManagementService`.
- runs `dcu-cli /scan -silent`, then `/applyUpdates -silent -reboot=disable`. There is no `-outputLog` and no `-report`, so the log shows the result of the whole step but not each package.
- the encrypted password file and key are created once under `DellPwd\`. The key is stored DPAPI-protected and reused on later runs.
- exit codes handled:
  - `1`: restart needed.
  - `5`: a restart is already pending; retry later.
  - `500`: no updates.
  - `6/3003/3004/3005`: DCU is busy, so the run is deferred (`$dellTransientCodes`).
  - `2500-2502`: the password was rejected; the cache is cleared and the script throws.

**HP branch:**
- extracts HPIA into `HPIA\` under the locked folder, not `C:\SWSetup`.
- runs `/Operation:Analyze /Action:Install /Silent`, with the report in `HPIA-Work\Report` and the SoftPaqs in `HPIA-Work\SoftPaqs`. The report stays there and is not copied to the share.
- exit codes handled: `3010` means restart needed; `256/257` mean no recommendations.

**Lenovo branch:**
- Every day, before `Test-UpdateDue`, the main block runs `Remove-LenovoVantageApp` and `Set-LenovoVantageConfiguration`.
  - `Remove-LenovoVantageApp` removes the other Lenovo apps (the Vantage and Companion Appx packages, Lenovo System Update, Lenovo Now, Lenovo Service Bridge).
    - It also runs `Uninstall -Vantage` when it removed an app, or when the Vantage service is there without SU Helper. Lenovo's uninstaller returns within seconds while its helper process `Lenovo.Vantage.InstallerHelper` goes on. The script waits for that process and then until the service is gone (at most 10 minutes, then a WARNING). Without this wait, `Install-LenovoThinInstaller` found the old service, installed nothing, and the scan failed with exit code 3 (second test, 2026-12-11).
  - `Set-LenovoVantageConfiguration` switches off Lenovo's own update schedule. It sets `SchedulerAbility` to `OFF` in `UpdateSchedule.xml` and disables the three add-in tasks under `\Lenovo\Vantage\Schedule\` (`LenovoSystemUpdateAddin_WeeklyTask`, `_TVSUUpdateTask` and `_TVSUUpdateTask_Once`). The add-in creates the tasks late and re-enables one of them each time it starts, so the script repeats this every day, right before the update session and after it (in the `finally` block of `Invoke-LenovoUpdate`). The call before the session matters when a restart cuts off the run. It is best effort and logs only what it changes.
- `Write-LenovoVantageStatus` runs last in `Invoke-LenovoUpdate` and logs one line with the final state: the schedule, the add-in tasks that are still enabled and any Vantage app. It is a WARNING when something is still on.
- `Enable-LenovoVantageLogging` runs before the install, so the service starts with logging on. It sets `LenovoVantageShell` and `AllLogs` to `Trace` under `HKLM:\SOFTWARE\WOW6432Node\Lenovo\VantageService\FileLogger`. The logs go to `%ProgramData%\Lenovo\Vantage\Logs\<component>\`. The script reads them there and never copies them. It is best effort: a failure is a WARNING.
- `Install-LenovoThinInstaller` runs `VantageInstaller.exe Install -ThinInstaller` (`$lenovoInstallArguments`) from the `LenovoCommercialVantage\` folder. That installs the Vantage service, the add-ins and SU Helper, without the Vantage app.
  - It does nothing if SU Helper and the `LenovoVantageService` service are already there.
  - The installer refuses to install over a standard Vantage. `Remove-LenovoVantageApp` runs `Uninstall -Vantage` first in that case.
  - An install failure is not caught, so it ends the run with exit code 1.
- `Invoke-LenovoUpdate` runs SU Helper twice: `-autoupdate -scanonly`, then `-autoupdate -reboottype 0,3,5 -noreboot`. Reboot types 1 and 4 are never passed, so SU Helper never restarts the computer.
  - **Session wait.** SU Helper returns within seconds and the add-in goes on working. After each call, `Wait-LenovoUpdateSession` polls the add-in's log (`LenovoSystemUpdateAddin` under the Lenovo log folder) until the end line `SystemUpdate_DoAutoUpdate auto update end!` appears. The limits are 5 minutes for the start line, 30 minutes for a scan and 120 minutes for an update. While a session runs, the log gets a line every 5 minutes (`$lenovoSessionReportMinutes`), because a silent log looks like a stopped script. On a timeout the run is deferred (`$script:retryNeeded`) and no results are read. This log is not a documented Lenovo interface.
  - **Packages.** After the scan, `Get-LenovoPendingUpdate` reads `UpdateTaskList.xml` (package type and reboot type) from `/UpateTaskListInfo/CheckForUpdatesResult/UpdateList/UpdateInformation`. The root element is spelled `UpateTaskListInfo` (without the first "d") by Lenovo, and `CheckForUpdatesResult` is its child, next to `CachedInstallPercent`. Another root element throws, so that a changed format cannot look like "nothing pending". A root without `CheckForUpdatesResult` logs a WARNING and returns nothing. The number of packages read is logged. The results are read from the `root\Lenovo` WMI history (`Get-LenovoUpdateHistory`) after the scan (the diff baseline) and after the update. A failed row makes the function throw `Lenovo update failed for: ...`. The main block catches that only to run `Test-PendingRestart`, then rethrows.
  - **Status values.** Seen so far are `Applicable`, `AlreadyInstalled` and `NotApplicable` after a scan, and `InstallSuccess`, `InstallFailed` and `NotInstalled` after an update. There may be more (B19 in `PROBLEMS.txt`), so the script matches several likely patterns.
  - **Packages left uninstalled.** A row that did not change during the update session is logged as a WARNING. If the package's reboot type is one that SU Helper was told to install (`$lenovoInstallableRestartTypes`: `NoRebootRequired`, `RebootRequested`, `RebootDelayed`) and it is still not installed, `$script:retryNeeded` is set so that the next daily run tries again. There is no retry for a `RebootForced` package (skipped by design), for another known type, for a BIOS package while `$lenovoSuspendBitLockerForBios` is false (left out on purpose), or for a package without a reboot type (reason unknown). A package that is not in this scan's list needs nothing: Lenovo does not always correct the old status of a package that it installed later. All of these share one INFO line. An update history with no rows after the session also sets `$script:retryNeeded`.
  - **Restart rule.** Lenovo's status does not say whether a restart is needed. A changed row needs a restart when its status says so (`Reboot|Restart`), or when it is installed, the package's reboot type in `UpdateTaskList.xml` is known and it is not `NoRebootRequired`. Without a known reboot type no restart is assumed. Then `$script:vendorRestartRequired` is set.
  - **BitLocker.** If `$lenovoSuspendBitLockerForBios` is true and a BIOS row is pending, `Suspend-BitLocker -RebootCount 1` runs before the update. If it is false, BIOS packages are left out. The `finally` block resumes BitLocker only when it is certain that no BIOS was staged: the update was declined, SU Helper was busy or gave exit 1, or every pending BIOS row now shows a failure. In every other case BitLocker stays suspended with a WARNING until the next restart. Once the BIOS step (`Install-LenovoBiosUpdate`) has run, BitLocker stays suspended whatever the SU Helper rows say. That is the safer mistake, because a staged BIOS flashed with BitLocker on can ask for the recovery key.
- **BIOS step.** SU Helper skips a BIOS package whose reboot type is `RebootForced` (Lenovo's own command for it is `winuptp.exe -r`, which restarts). After the other updates, `Install-LenovoBiosUpdate` stages such a package with `winuptp.exe -s`. The script never uses `-r`.
  - **Descriptor.** `Get-LenovoBiosPackage` reads the package descriptor right after the scan (as untrusted XML, and only from a path under the Lenovo session folder). It must be then: the update session deletes the files of every package that SU Helper skips, so in the second test the descriptor was gone and no BIOS was staged. A descriptor that cannot be read or is not accepted does not stop the other updates, but the run ends with exit code 1.
  - **Staging.** `Install-LenovoBiosUpdate` downloads the installer from `download.lenovo.com`, checks its SHA-256 and its Lenovo signature, extracts it in `LenovoBios\Extracted\` under the locked folder, suspends BitLocker for one restart, writes the marker file and then runs `winuptp.exe -s`. A missing signature on `winuptp.exe` itself is only a WARNING, because the file comes from the signed installer.
  - **Download.** Each attempt waits at most 120 seconds for an answer. When the first attempt fails, the script tries once more through the proxy that Lenovo's add-in uses (`Get-LenovoProxyUri` reads it from the add-in's log). The add-in looks up the proxy of the signed-in user, and the SYSTEM account may have none. If that fails too, the step is deferred to the next day and the other updates keep their results.
  - The power gate is checked again right before the step, because the driver session can take up to two hours.
  - **When it does not stage.** An `Installed`, `AlreadyInstalled` or `NotApplicable` history row for the package stops staging, because `UpdateTaskList.xml` can be left over from an earlier scan. A package whose descriptor does not use `winuptp.exe` is skipped with a WARNING.
  - **Marker file.** `LenovoBiosStaged.json` records the package and the time. It is written before `winuptp.exe` starts, so that a timeout, an unknown exit code or a crash also stops a second flash. If it cannot be written, `winuptp.exe` does not run, BitLocker is resumed and the step throws. A marker newer than the last boot blocks staging of any package (the log says which one is waiting), sets the restart flag and suspends BitLocker again, in case it was turned back on. A marker that cannot be read counts with the time the file was last written. A marker from before the last boot is removed: for the same package with a WARNING (it did not take effect), for another package with an INFO line. Then the package is staged. Exit codes `13` and `3` to `11` mean that nothing was staged, so the marker is deleted again.
  - **The user must choose Restart.** The update completes at the next restart. Shut down does not apply it. The log says so.
  - The last 30 lines of `WINUPTP.log`, which `winuptp.exe` writes next to itself, go into the script's log.

  | `winuptp.exe -s` exit code | Meaning | What the script does |
  |---|---|---|
  | `0`, `14`, `3010` | Staged | Writes the marker, sets `$script:vendorRestartRequired`. BitLocker stays suspended. |
  | `1`, `2` | Possibly staged. Lenovo's sources disagree about `1`. | Same, but logs a WARNING. |
  | `13` | A restart is needed first | Deletes the marker, defers to the next day, sets the restart flag, resumes BitLocker. |
  | `3` to `11` | Rejected | Deletes the marker, resumes BitLocker and throws. The restart flag is not set. |
  | any other code, or a timeout | Unknown | Keeps the marker, sets the restart flag and throws. BitLocker stays suspended. |
- exit codes handled for SU Helper: `0` is accepted; `2` means SU Helper is busy, so the run is deferred (`$lenovoBusyExitCode`); `1` (parameter error, `$lenovoParameterErrorExitCode`) and `3` throw.
- **Tested twice on a real ThinkPad L490 (2026-12-10 and 2026-12-11), not passed yet.** In the second test the script removed the Vantage app, kept Lenovo's schedule off and installed drivers, but it staged no BIOS. The fixes after that test were checked only with mocks and with the real BIOS installer and its descriptor. Task 7 of the plan `docs/superpowers/plans/2026-12-10-lenovo-test-fixes.md` must pass before the main branch is deployed to Lenovo machines. `PROBLEMS.txt` lists what must be confirmed.
- BIOS password: Lenovo's tools take no BIOS password. At default BIOS settings none is needed. The script still requires and stores the password for every vendor, but Lenovo never receives it.

## Conventions

- All output goes through `Write-UpdateLog -Level INFO|WARNING|ERROR`. Nothing is written to the console. The local log is `C:\Temp\<COMPUTERNAME>-UpdateFirmware.log`. Above 5 MB, `Limit-UpdateLog` keeps only its newest 5000 lines, in the same file.
- **One log file.** The script creates no other file in `C:\Temp`, and `Copy-UpdateLog` copies no other file to the share (owner's decision, 2026-12-11). Never point a vendor tool's log or report at `C:\Temp`. When its content matters, write the lines into the script's log, as the BIOS step does with `WINUPTP.log`.
- Run external tools only through `Invoke-NativeProcess`. It handles the timeout and kills the process tree, keeps the exit code readable, and throws on any exit code not in `-AllowedExitCodes`. When you add a new success code, add it to that list and handle it after the call.
- `$ErrorActionPreference = "Stop"` applies to the whole script. Expected failures use `-ErrorAction SilentlyContinue` or try/catch. Anything unexpected reaches the top-level `catch` and ends with exit code 1.
- A deferral ("try again tomorrow") sets `$script:retryNeeded = $true`. It does not throw. A restart need sets `$script:vendorRestartRequired`.
- Installers must pass an Authenticode check (`Test-InstallerSignature`: signer must match `Dell`, or `HP Inc|Hewlett-Packard`; the Lenovo installer and SU Helper setup must match `Lenovo`) while `$enforceInstallerSignature` is true.
- `$networkLogFolderPath` is an internal UNC path for one organization. If the share is unreachable, the script logs a warning and continues.
- To update a vendor tool version, change `$dellInstallerName`/`$hpInstallerName` and `$dcuMinimumVersion` if needed, and replace the installer file in the repo. For Lenovo, replace the contents of the `LenovoCommercialVantage\` folder.
- Build native command lines with single-quoted `-f` format strings, for example `'/s /e /f "{0}"' -f $hpiaFolderPath`. Don't use backtick-escaped quotes.
