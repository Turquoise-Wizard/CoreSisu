# Lenovo support for UpdateFirmware-Claude.ps1: design

Date: 2026-12-09

## Intent

`UpdateFirmware-Claude.ps1` keeps Dell and HP machines' BIOS, firmware and drivers current. It does this silently, without restarting, through a 30-day SYSTEM scheduled task. Lenovo machines are currently rejected as "Unsupported manufacturer", and the README already promises Lenovo. This change adds Lenovo with the same guarantees as Dell and HP:

- updates are downloaded and installed silently.
- the user sees no window, toast or prompt.
- nothing restarts the machine. A needed restart is logged and waits for the user.

The owner wants **Lenovo Commercial Vantage** (Lenovo's official enterprise tool) to be the only Lenovo software on these machines. The users do not use any Lenovo apps.

## Goals

- Detect Lenovo machines and handle them in a third vendor branch, alongside the Dell and HP branches.
- On every Lenovo run, remove all Lenovo Vantage-family apps, then make sure the headless Commercial Vantage components are installed: Vantage Service, SU Helper and the System Update add-in.
- Install all applicable Lenovo updates (drivers, firmware, BIOS, software) through SU Helper. Install no package that forces a restart or a power-off.
- Feed Lenovo results into the existing logging, restart-marker, deferral and last-success logic, so Lenovo behaves like Dell and HP for scheduling and reporting.

## Non-goals

- Do not install the Commercial Vantage app with a user interface. The package no longer contains it.
- Do not change BIOS settings. In particular, do not toggle "Flash BIOS Updating by End-Users" or "Require SVP when Flashing".
- Do not support an internal Lenovo update repository. Updates come from Lenovo's servers, as with Dell and HP.
- Do not remove Lenovo software outside the Vantage family. Examples are hotkey or pen drivers and utilities that provide hardware functions.

## Anti-goals (failure even if it "works")

- Any automatic restart or shutdown, including Lenovo's delayed restart five minutes after an install.
- Any user-visible Lenovo UI: the Vantage app opening, toasts, or `SUMessageBox.exe` restart dialogs.
- Breaking the Dell or HP branches, or the password-free saved copy (see CLAUDE.md hard constraints).
- Recording a run as successful when SU Helper only accepted the command and nothing was verified as installed.

## Constraints

- Every hard constraint in CLAUDE.md applies:
  - Windows PowerShell 5.1.
  - ASCII with CRLF line endings.
  - the single `$biosPassword` line.
  - no automatic restart.
  - external tools run through `Invoke-NativeProcess`.
  - output through `Write-UpdateLog`.
  - the full style guide, with the exceptions CLAUDE.md lists.
- Runs as SYSTEM, non-interactive, from the scheduled task. Also runs once in the deployment run, started from SCCM, a share or USB.
- Network access to Lenovo: `download.lenovo.com`, `filedownload.lenovo.com`, `filedownload.csw.lenovo.com` and `supportapi.lenovo.com` over HTTPS.
- The deployment source has a `LenovoCommercialVantage\` folder next to the script. It is the trimmed Commercial Vantage Enterprise Package (95.8 MB):
  - `Lenovo Commercial Vantage.exe`: the installer (VantageInstaller 1.1.117.154). It also embeds the Vantage Service setup. It is Authenticode-signed `CN=Lenovo`.
  - `Lenovo.CertificateValidation.Native.dll`.
  - `config.json`. It still references the removed `AppPackage\` files and other add-ins.
  - `SystemUpdate\SuHelperSetup.exe` (1.0.0.41, signed `CN=Lenovo`).
  - `LVSAddins\Addins\LenovoSystemUpdateAddin\` and `LVSAddins\Addins\VantageCoreAddin\`.
  - `LVSAddins\SystemData\`.
- BIOS password: Lenovo's tools (Commercial Vantage, SU Helper, System Update) have no way to receive a BIOS supervisor password. At default BIOS settings it is not needed:
  - ThinkPad "Flash BIOS Updating by End-Users" defaults to On.
  - ThinkStation "Require SVP when Flashing" defaults to No.
  - Lenovo documents no such setting for ThinkCentre.
  
  The shared BIOS password is still stored as for every vendor (`Initialize-BiosPassword` runs unchanged), but the Lenovo branch does not use it. If a machine has had its flashing setting changed to require the password, BIOS packages will fail and the failure is logged.

## Approaches considered

1. **LSUClient (community PowerShell module).** Rejected by the owner. It has no BIOS password support, so it would need a forked copy or BIOS flashing done by hand.
2. **Commercial Vantage, keep the user's existing Lenovo app and add SU Helper on top.** Not chosen. Users would keep apps they don't use, and installs would vary between machines.
3. **Commercial Vantage, remove every Vantage-family app, then install the headless ThinInstaller components (chosen).** The owner's users do not use Lenovo apps, and Commercial Vantage should be the only Lenovo software. Every machine ends up with the same, invisible setup. ThinInstaller mode refuses to install over a standard Vantage install, which also makes removal necessary.

## Design (decided)

### Detection

The owner confirmed the Lenovo fleet is business models only. `Win32_ComputerSystem.Manufacturer -like '*Lenovo*'` selects `$vendor = 'Lenovo'` only when the model is a ThinkPad, ThinkCentre or ThinkStation. Lenovo puts the family name in `Win32_ComputerSystemProduct.Version`, for example `ThinkPad T14 Gen 3`. Any other Lenovo model, such as IdeaPad, Legion or Yoga, is rejected as unsupported, exactly like an unknown manufacturer: no files, no task. *(Claude's call: ThinkBook and ThinkEdge are not included until the owner asks; adding them is one pattern change.)* `Install-PermanentFile` `ValidateSet` gains `'Lenovo'`.

### Deployment

On the deployment run, copy the whole `LenovoCommercialVantage\` folder, recursively, into `C:\ProgramData\Manufacturer-Updates\LenovoCommercialVantage\`. The folder is already locked to SYSTEM and Administrators. Dell and HP copy one installer file. A missing source folder is a warning, as for Dell and HP. Before running them, check the signatures of `Lenovo Commercial Vantage.exe` and `SuHelperSetup.exe` with `Test-InstallerSignature -SignerPattern 'Lenovo'`.

### Removing other Lenovo apps (every Lenovo run, before install)

Remove these if present:

- The Store/Appx packages `E046963F.LenovoCompanion_k1h2ywk1493x8` (Lenovo Vantage), `E046963F.LenovoCompanionBeta_k1h2ywk1493x8`, and `E046963F.LenovoSettingsforEnterprise_k1h2ywk1493x8` (the Commercial Vantage app). Remove each for all users, and remove its provisioned package so new user profiles don't get it.
- Any standard (non-ThinInstaller) Vantage suite install, via `"Lenovo Commercial Vantage.exe" Uninstall -Vantage`. This also removes the legacy ImController. How to tell a standard install from the script's own ThinInstaller install is item 9 of the verify list. Until it is known, run the uninstall only when one of the Appx packages above was present, or when SU Helper is missing. This avoids reinstalling every run.
- *(Claude's call)* Other Lenovo update tools that can install updates and restart on their own: Lenovo System Update (TVSU), Lenovo Now and Lenovo Service Bridge. Uninstall them silently if their uninstall entry exists. This follows the owner's "only Commercial Vantage should be used". Lenovo software that provides hardware functions (hotkeys, pen, audio and camera utilities) stays.

The owner decided this runs **every day**, not only when updates are due, because Windows can reinstall Lenovo Vantage on its own as a "hardware support app". The main flow therefore changes for Lenovo:

1. Detect the vendor before `Test-UpdateDue`.
2. Run the app removal.
3. Then apply the due check as today.

On a not-due day, the run stays silent if nothing was removed: no log lines and no log copy, as today. If something was removed, the run logs it and copies the log. *(Claude's call: this keeps the daily no-op runs out of the network share.)* Detecting the manufacturer and model before the due check also runs on Dell and HP. That is harmless, but those branches must otherwise behave exactly as today.

### Install (when SU Helper or the service is missing)

1. If a standard Vantage suite was found, it has been removed (above).
2. Run `"Lenovo Commercial Vantage.exe" Install -ThinInstaller` from the copied folder. The case of `Install` and `-ThinInstaller` matters. It installs the Vantage Service, SU Helper and the System Update add-in.
3. Confirm `C:\Program Files\Lenovo\SUHelper\suhelper.exe` exists and the `VantageService` service is running. Otherwise throw.

### Silence (every Lenovo run, before updating)

**The owner forbids touching group policies.** The script must not read or use `CommercialVantage.admx`, and must not write anything under `HKLM:\SOFTWARE\Policies\` (including `...\Lenovo\Commercial Vantage`). Silence comes from these instead:

- **No app.** ThinInstaller mode installs no Commercial Vantage app, so the app's UI and its toasts have nothing to run in.
- **Lenovo's own weekly auto-update is off** *(Claude's call)*. The script disables Lenovo's scheduled tasks `LenovoSystemUpdatePlugin_WeeklyTask` and `LenovoSystemUpdatePlugin_TVSUUpdateTask_Once` (Task Scheduler folder `\Lenovo\ImController\Plugins\`) with `Disable-ScheduledTask`, so only the script installs updates. This is Task Scheduler, not group policy.
- **`-noreboot`** on every SU Helper call.

Item 2 of the verify list confirms on a real Lenovo that no toast, `SUMessageBox.exe` window or restart appears.

### Update (only when `Test-BiosUpdatePower` passes, like Dell/HP)

Run `suhelper.exe -autoupdate -reboottype 0,3,5 -noreboot` through `Invoke-NativeProcess`, with a 120-minute timeout.

- `-reboottype 0,3,5` installs only packages with these reboot types: no reboot (0), reboot required (3) and delayed reboot (5). It skips type 1 (forces a reboot itself) and type 4 (power off).
- `-noreboot` stops the delayed-reboot type from restarting.
- Exit codes (these only report the call):
  - `0`: accepted.
  - `2`: System Update add-in busy. This is a deferral (`$script:retryNeeded`), like DCU's busy codes.
  - `1` (parameter error) and `3` (unexpected error): throw.

If power is not OK, skip updating and set `$script:retryNeeded`, as Dell and HP do.

### Results

Read Lenovo's update history from WMI namespace `root\Lenovo`, class `Lenovo_Updates`. The Lenovo pages name it `Lenovo_Updates` and the deployment doc names it `LenovoUpdates`. Use whichever exists.

- Log each package with Title, Version, Severity and Status.
- If any package installed in this run needs a restart (reboot type 3 or 5, or the status says so), set `$script:vendorRestartRequired`. `Test-PendingRestart` then records the marker and logs as it does today.
- If any package failed, log a WARNING per package.

**What counts as a successful Lenovo run** *(Claude's call)*: a run is recorded as successful (writes `LastSuccess.txt`) when all three hold:

- SU Helper returned `0`.
- the run has finished. Item 3 of the verify list covers waiting for completion.
- no package in the history for this run shows a failed status.

So "accepted, nothing new in the history" counts as success: the machine is up to date. A failed package throws, as an unexpected Dell or HP exit code does, so the run is not recorded and is retried the next day. Packages skipped on purpose (reboot types 1 and 4) do not block success, because retrying will never install them. Log them as a WARNING when they show up in a scan.

### BitLocker *(Claude's call)*

Treat Lenovo the same as Dell, where the owner chose `$dellAutoSuspendBitLocker = 'enable'`. That choice means BIOS updates install on BitLocker machines, and BitLocker stays suspended until the user restarts. Add `$lenovoSuspendBitLockerForBios = $true`. When it is true and the update scan finds an applicable BIOS package, run `Suspend-BitLocker -MountPoint $env:SystemDrive -RebootCount 1` before SU Helper runs. When it is false, exclude BIOS packages instead. `Write-BitLockerStatus` already logs the state after a pending firmware restart. Item 7 of the verify list checks whether Lenovo BIOS packages suspend BitLocker themselves, in which case the script's suspend is harmless.

Copy SU Helper's and the System Update add-in's logs (`%ProgramData%\Lenovo\Vantage\Logs\`) to `C:\Temp\<COMPUTERNAME>-...`, so `Copy-UpdateLog` ships them to the share. Enable file logging under `HKLM\SOFTWARE\WOW6432Node\Lenovo\VantageService\FileLogger`.

### Docs

Update CLAUDE.md: the Lenovo branch, its exit codes, the package folder, and the BIOS password caveat. Update README.md only if its text needs it.

## Must be verified on a real Lenovo (first test step of the plan)

These are unknowns Lenovo's documentation does not settle. The plan must test them on a Lenovo before wide deployment and adjust the design if they fail.

1. Does the trimmed package install in `-ThinInstaller` mode while `config.json` still references the removed files? If not, edit `config.json` or restore the files from the zip.
2. Does `-reboottype` combine with `-noreboot` in one call? Do they prevent every restart, and `SUMessageBox.exe` and toasts?
3. Does `suhelper.exe -autoupdate` wait until installs finish, or return immediately? If it returns immediately, the script must poll for completion: for example, wait until the add-in is no longer busy or the WMI history stops changing, with a timeout.
4. Which WMI class name exists, and which property shows that an install needs a restart?
5. Does `Uninstall -Vantage` remove a standard install cleanly and silently, and does it leave anything the ThinInstaller install then trips on?
6. Do the two Lenovo scheduled tasks exist under `\Lenovo\ImController\Plugins\` after a ThinInstaller install, with those names? Does disabling them stop Lenovo's own weekly updates?
7. Do Lenovo BIOS packages suspend BitLocker themselves, and does the machine boot without asking for the recovery key after a BIOS update?
8. Does `suhelper.exe -autoupdate` still run while Lenovo's scheduled update tasks are disabled?
9. What signal tells a standard Vantage install from a ThinInstaller install (registry key, service path, add-in list)? Does `Uninstall -Vantage` remove a ThinInstaller install too?

## Left to the builder

- Function names and decomposition. Follow the style guide; for example, `Uninstall-LenovoVantageApp`, `Install-LenovoThinInstaller`, `Invoke-LenovoUpdate`.
- Whether a failed Lenovo package defers the run (no `LastSuccess.txt`) or only logs a warning. Default: treat it like a Dell/HP failure exit and throw.
- Exact timeouts for install and uninstall.
- How the Lenovo log files are named under `C:\Temp`, as long as they match `<COMPUTERNAME>-*`.
