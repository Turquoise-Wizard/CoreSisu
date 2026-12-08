# Lenovo Support Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Lenovo branch to `UpdateFirmware-Claude.ps1`. On ThinkPad, ThinkCentre and ThinkStation machines it removes every Lenovo Vantage-family app, installs the headless Commercial Vantage components (ThinInstaller mode), and applies Lenovo updates silently through SU Helper, never restarting.

**Architecture:** Everything stays in the single script, because the deployment saves one password-free copy of it. New behavior goes into small script-scope functions that read script-scope settings, following the existing Dell/HP pattern. The main `try` block only wires them together. Vendor detection and the daily Lenovo app removal move ahead of the 30-day due check. Functions are unit-tested with Pester 5 by loading the script's function definitions and settings, without running its main block.

**Tech Stack:** Windows PowerShell 5.1, Pester 5.7.1 (installed for 5.1), PSScriptAnalyzer 1.24, Lenovo Commercial Vantage Enterprise Package (VantageInstaller 1.1.117.154, SU Helper 1.0.0.41).

**Spec:** `docs/superpowers/specs/2026-12-09-lenovo-support-design.md`

## Global Constraints

- Run and test under Windows PowerShell 5.1 (`C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe`). No PowerShell 7-only syntax.
- `UpdateFirmware-Claude.ps1` stays pure ASCII with CRLF line endings, every line at most 115 characters, and `Invoke-ScriptAnalyzer` reports nothing.
- Exactly one line matches `^\s*\$biosPassword\s*=`.
- Follow the CLAUDE.md style guide and its listed exceptions:
  - each function has `[CmdletBinding()]`, `[OutputType()]`, comment-based help, and validation on every parameter.
  - state-changing functions have `SupportsShouldProcess`.
  - parameters are named on calls that pass two or more arguments.
  - strings use single quotes unless they need expansion.
  - no backtick line continuation.
  - `$_` is copied to `$errorRecord` at the start of each `catch`.
- Never restart or shut down the machine, and never start anything that does.
- All output goes through `Write-UpdateLog`. External programs run only through `Invoke-NativeProcess`.
- Lenovo detection: manufacturer `-like '*Lenovo*'` and `Win32_ComputerSystemProduct.Version -match '^Think(Pad|Centre|Station)\b'`. Every other Lenovo is unsupported.
- SU Helper update command: `-autoupdate -reboottype 0,3,5 -noreboot`. Its exit codes:
  - `0`: accepted.
  - `2`: busy, which is a deferral.
  - `1` and `3`: throw.
- **Never touch group policies.** Do not read, copy or use `CommercialVantage.admx`/`.adml`, and do not write anything under `HKLM:\SOFTWARE\Policies\`. `tests/Script.Tests.ps1` enforces this.
- Dell and HP behavior must not change.

## Review Focus

1. **A Lenovo whose model string is empty or unusual** (`Version` blank, or `LENOVO` with a model like `20XW`). Expect it to be rejected as unsupported with a clear log line, never treated as Lenovo or crashing. Pinned in Task 2.
2. **A not-due day where nothing needed removing.** Expect no log lines and no log copy, the same as today's silent early exit. Pinned in Task 4.
3. **The deployment run on a machine that already has the standard Commercial Vantage suite.** Expect `Uninstall -Vantage` to run from the source folder, because the permanent copy does not exist yet, before the ThinInstaller install. Pinned in Task 4.
4. **A Lenovo package that fails while others succeed.** Expect the failure logged per package, the run thrown and not recorded as success, and the restart marker still written for the ones that need a restart. Pinned in Task 7.
5. **BitLocker on with an applicable BIOS update, and `$lenovoSuspendBitLockerForBios = $false`.** Expect BIOS packages excluded through `-packagetype` and BitLocker untouched. Pinned in Task 7.

---

### Task 1: Test harness and script-wide checks

**Files:**
- Create: `tests/TestHelper.ps1`
- Create: `tests/Invoke-Test.ps1`
- Create: `tests/Script.Tests.ps1`

**Interfaces:**
- Produces:
  - `Get-UpdateFirmwareDefinition -ScriptPath <string> -> [scriptblock]`: a scriptblock with every top-level `FunctionDefinitionAst` and every top-level `AssignmentStatementAst` of the script, in source order. Tests dot-source it in `BeforeAll`, then override paths to `TestDrive:` and `TestRegistry:`.
  - `$scriptUnderTestPath`: set in `TestHelper.ps1` to `..\UpdateFirmware-Claude.ps1`.
  - The runner command, used by every later task: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1`.

- [ ] **Step 1: Write `tests/Script.Tests.ps1`** with these tests, all against `$scriptUnderTestPath`:
  - `It 'is pure ASCII'`: no byte above 0x7F.
  - `It 'uses CRLF line endings only'`: no `\n` without a preceding `\r`.
  - `It 'has no line longer than 115 characters'`.
  - `It 'has exactly one biosPassword assignment line'`: the count of `^\s*\$biosPassword\s*=` matches is `1`.
  - `It 'parses without errors'`: the parser's error list is empty.
  - `It 'has no PSScriptAnalyzer findings'`: `Invoke-ScriptAnalyzer -Severity 'Warning','Error','Information'` count is `0`. Skip with `-Skip:(-not (Get-Module -ListAvailable 'PSScriptAnalyzer'))`.
  - `It 'loads definitions without running the main block'`: dot-sourcing `Get-UpdateFirmwareDefinition` defines `Write-UpdateLog` and does not create `C:\Temp\<COMPUTERNAME>-UpdateFirmware.log` entries. Compare the file's length before and after.

- [ ] **Step 2: Implement `tests/TestHelper.ps1`** (`Get-UpdateFirmwareDefinition`, `$scriptUnderTestPath`). Write `tests/Invoke-Test.ps1` as well:
  - `Import-Module 'Pester' -MinimumVersion '5.0'`.
  - configuration with `Run.Path = $PSScriptRoot` and `Run.PassThru = $true`.
  - throw on `FailedCount`, `FailedBlocksCount`, `FailedContainersCount`, or `PassedCount + FailedCount -eq 0`, as the style guide's Pester section requires.

- [ ] **Step 3: Run** `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1`. Expected: all tests pass. The script already meets these checks after the restyle.

- [ ] **Step 4: Commit**

```bash
git add tests/
git commit -m "test: add Pester harness and script-wide constraint checks"
```

### Task 2: Vendor detection with Lenovo business models

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (new function in the "Vendor helpers" section; main block lines that set `$vendor`)
- Test: `tests/Vendor.Tests.ps1`

**Interfaces:**
- Produces: `Get-UpdateVendor -> [string]`, one of `'Dell'`, `'HP'`, `'Lenovo'`. It throws `"Unsupported manufacturer '<manufacturer>'."` or `"Unsupported Lenovo model '<version>'; only ThinkPad, ThinkCentre and ThinkStation are supported."`. It logs `Detected manufacturer: <m>` and, for Lenovo, `Detected Lenovo model: <version>`.

- [ ] **Step 1: Write `tests/Vendor.Tests.ps1`.** Mock `Get-CimInstance` per `ClassName` (`Win32_ComputerSystem` gives `Manufacturer`, `Win32_ComputerSystemProduct` gives `Version`) and test these cases:
  - `'Dell Inc.'` returns `'Dell'`.
  - `'HP'` and `'Hewlett-Packard'` return `'HP'`.
  - `'LENOVO'` with `'ThinkPad T14 Gen 3'`, `'ThinkCentre M70q'` and `'ThinkStation P360'` returns `'Lenovo'`.
  - `'LENOVO'` with `'IdeaPad 5 14ALC05'`, `'Legion 5'`, `''` and `'20XW'` throws `*Unsupported Lenovo model*`.
  - `'Acer'` throws `*Unsupported manufacturer*`.
  - A blank manufacturer throws `*Unable to determine the computer manufacturer*`.

- [ ] **Step 2: Run** the test runner. Expected: FAIL, because `Get-UpdateVendor` is not defined.

- [ ] **Step 3: Implement `Get-UpdateVendor`.** Replace the main block's inline manufacturer `if/elseif/else` with `$vendor = Get-UpdateVendor`, leaving it in the same place for now. Task 4 moves it.

- [ ] **Step 4: Run** the test runner. Expected: all pass, including `Script.Tests.ps1`.

- [ ] **Step 5: Commit**: `git commit -m "feat: detect Lenovo ThinkPad/ThinkCentre/ThinkStation as a vendor"`.

### Task 3: Deploy the Lenovo package folder

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (Settings section; `Install-PermanentFile`; `Resolve-InstallerPath`)
- Test: `tests/Deployment.Tests.ps1`

**Interfaces:**
- Produces these settings:
  - `$sourceFolderPath = $PSScriptRoot`. Replace every use of `$PSScriptRoot` inside functions with it, so tests can point it at `TestDrive:`.
  - `$lenovoPackageFolderName = 'LenovoCommercialVantage'`.
  - `$lenovoInstallerName = 'Lenovo Commercial Vantage.exe'`.
  - `$lenovoSuHelperSetupRelativePath = 'SystemUpdate\SuHelperSetup.exe'`.
- Produces `Resolve-LenovoPackagePath -> [string]`. It returns `<permanent>\LenovoCommercialVantage` if its installer exists, else `<source>\LenovoCommercialVantage` if its installer exists, else it throws `"Lenovo package folder (LenovoCommercialVantage) not found in <permanent> or next to the script."`.
- `Install-PermanentFile -Vendor` accepts `'Lenovo'`.

- [ ] **Step 1: Write `tests/Deployment.Tests.ps1`** (mock `Set-LockedFolderAcl`; set `$permanentFolderPath`, `$sourceFolderPath` and `$sourceScriptPath` under `TestDrive:`; `$script:isDeploymentRun = $true`):
  - `It 'copies the whole Lenovo package folder recursively'`. The source has `Lenovo Commercial Vantage.exe`, `SystemUpdate\SuHelperSetup.exe` and `LVSAddins\Addins\LenovoSystemUpdateAddin\x.txt`. After `Install-PermanentFile -Vendor 'Lenovo'`, all three exist under `<permanent>\LenovoCommercialVantage\`.
  - `It 'warns and continues when the Lenovo package folder is missing'`. There is no source folder, and the log contains `WARNING` and `LenovoCommercialVantage`.
  - `It 'still copies only the vendor installer for Dell'`. This is a regression test: `DCU_*.exe` is copied and the Lenovo folder is not.
  - `Resolve-LenovoPackagePath` prefers the permanent folder, falls back to the source folder, and throws when neither has the installer.

- [ ] **Step 2: Run** the tests. Expected: FAIL.

- [ ] **Step 3: Implement** the settings, the `Install-PermanentFile` Lenovo case (`Copy-Item -Recurse` of the folder) and `Resolve-LenovoPackagePath`.

- [ ] **Step 4: Run** the tests. Expected: all pass.

- [ ] **Step 5: Commit**: `git commit -m "feat: deploy the Lenovo Commercial Vantage package folder"`.

### Task 4: Daily Lenovo app removal ahead of the due check

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (Settings; new function; main block order)
- Test: `tests/LenovoRemoval.Tests.ps1`

**Interfaces:**
- Consumes: `Get-UpdateVendor`, `Resolve-LenovoPackagePath`, `Invoke-NativeProcess`.
- Produces these settings:
  - `$lenovoAppxNames = @('E046963F.LenovoCompanion', 'E046963F.LenovoCompanionBeta', 'E046963F.LenovoSettingsforEnterprise')` (package Names, without the publisher suffix).
  - `$lenovoUpdateToolNames = @('Lenovo System Update', 'Lenovo Now', 'Lenovo Service Bridge')` (uninstall `DisplayName` prefixes).
  - `$suHelperPath = Join-Path -Path $env:ProgramFiles -ChildPath 'Lenovo\SUHelper\suhelper.exe'`.
  - `$lenovoServiceName = 'VantageService'`.
- Produces `Remove-LenovoVantageApp -> [bool]`, with `SupportsShouldProcess`. It returns `$true` if it removed anything.
- Main block order becomes:
  1. log rotation, run type and password checks
  2. `$vendor = Get-UpdateVendor`
  3. if Lenovo: `$lenovoRemoved = Remove-LenovoVantageApp`
  4. `Test-UpdateDue`
  5. the rest as today

  When the run is not due, set `$script:skipLogCopy = -not $lenovoRemoved`. Initialize `$lenovoRemoved = $false` so Dell and HP stay silent as today.

**Behavior of `Remove-LenovoVantageApp`:**
1. Remove installed Appx packages: `Get-AppxPackage -AllUsers -Name <name>`, then `Remove-AppxPackage -AllUsers`.
2. Remove provisioned Appx packages: `Get-AppxProvisionedPackage -Online` where `DisplayName -in $lenovoAppxNames`, then `Remove-AppxProvisionedPackage -Online`.
3. Remove the update tools. Find each in `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*` and the `WOW6432Node` equivalent, where `DisplayName -like '<name>*'`, and uninstall it:
   - `MsiExec` entries: `msiexec.exe /x <ProductCode> /qn /norestart`.
   - other entries: `"<exe from UninstallString>" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`.
4. Run `"<Resolve-LenovoPackagePath>\Lenovo Commercial Vantage.exe" Uninstall -Vantage` only when the `VantageService` service exists, and either an Appx package was removed in step 1 or `$suHelperPath` is missing.

Each removal is logged at `INFO`. Nothing is logged when nothing is found.

- [ ] **Step 1: Write `tests/LenovoRemoval.Tests.ps1`.** Mock `Get-AppxPackage`, `Remove-AppxPackage`, `Get-AppxProvisionedPackage`, `Remove-AppxProvisionedPackage`, `Get-ItemProperty` for the uninstall keys, `Get-Service`, `Test-Path` for `$suHelperPath`, and `Invoke-NativeProcess`.
  - `It 'returns $false and logs nothing when nothing Lenovo is installed'`. The log file does not exist afterwards.
  - `It 'removes Lenovo Vantage for all users and its provisioned package'`. It asserts `Should -Invoke Remove-AppxPackage -Times 1` and `Remove-AppxProvisionedPackage -Times 1`, and returns `$true`.
  - `It 'uninstalls Lenovo System Update silently'`. The Inno entry gives `ArgumentList` `'/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'`, and the MSI entry gives `'/x {GUID} /qn /norestart'`.
  - `It 'runs Uninstall -Vantage from the source folder on a deployment run'`. The permanent folder is empty, and `Invoke-NativeProcess` is called with `-ArgumentList 'Uninstall -Vantage'` and `-FilePath` under `$sourceFolderPath`.
  - `It 'does not run Uninstall -Vantage when only the ThinInstaller install is present'`. VantageService exists, SU Helper exists, and there is no Appx package, so it is invoked 0 times.
  - `It 'does not touch other Lenovo software'`. An uninstall entry `Lenovo Hotkeys` is not uninstalled.

- [ ] **Step 2: Run** the tests. Expected: FAIL.

- [ ] **Step 3: Implement** `Remove-LenovoVantageApp` and the main-block reorder described above.

- [ ] **Step 4: Run** the full suite. Expected: all pass. Check `Vendor.Tests.ps1` and `Deployment.Tests.ps1` still pass.

- [ ] **Step 5: Commit**: `git commit -m "feat: remove Lenovo Vantage apps and update tools daily on Lenovo"`.

### Task 5: Install the ThinInstaller components

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (new function)
- Test: `tests/LenovoInstall.Tests.ps1`

**Interfaces:**
- Consumes: `Resolve-LenovoPackagePath`, `Test-InstallerSignature`, `Invoke-NativeProcess`, `$suHelperPath`, `$lenovoServiceName`.
- Produces `Install-LenovoThinInstaller -> [void]`, with `SupportsShouldProcess`. It does nothing if `$suHelperPath` exists and the `VantageService` service exists. Otherwise:
  1. Verify both signatures (`'Lenovo'`).
  2. Run `Invoke-NativeProcess -FilePath <installer> -ArgumentList 'Install -ThinInstaller' -Description 'Lenovo Commercial Vantage ThinInstaller installation' -TimeoutMinutes 30`.
  3. Wait for any `Lenovo.Vantage.InstallerHelper` process to exit, at most 30 minutes. If it doesn't, throw.
  4. Throw `"SU Helper was not found after installation: <path>"` if it is missing.
  5. Start `VantageService` if it is not running (`WaitForStatus` 60 s).

- [ ] **Step 1: Write `tests/LenovoInstall.Tests.ps1`**:
  - `It 'skips the install when SU Helper and the service are present'`: `Invoke-NativeProcess` is invoked 0 times.
  - `It 'installs with Install -ThinInstaller after checking both signatures'`: `Test-InstallerSignature` is invoked 2 times with `-SignerPattern 'Lenovo'`, and `Invoke-NativeProcess` with `-ArgumentList 'Install -ThinInstaller'`.
  - `It 'throws when SU Helper is still missing after the install'`.
  - `It 'throws when a signature check fails and does not run the installer'`.

- [ ] **Step 2: Run** the tests. Expected: FAIL.

- [ ] **Step 3: Implement** `Install-LenovoThinInstaller`.

- [ ] **Step 4: Run** the tests. Expected: all pass.

- [ ] **Step 5: Commit**: `git commit -m "feat: install Lenovo Commercial Vantage in ThinInstaller mode"`.

### Task 6: Disable Lenovo's own auto-update and turn on file logging

No group policies: nothing under `HKLM:\SOFTWARE\Policies\` and no `.admx`. See Global Constraints.

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (Settings; new function)
- Modify: `tests/Script.Tests.ps1` (add the no-policy guard test)
- Test: `tests/LenovoConfiguration.Tests.ps1`

**Interfaces:**
- Produces these settings:
  - `$lenovoScheduledTaskPath = '\Lenovo\ImController\Plugins\'`.
  - `$lenovoScheduledTaskNames = @('LenovoSystemUpdatePlugin_WeeklyTask', 'LenovoSystemUpdatePlugin_TVSUUpdateTask_Once')`.
  - `$lenovoFileLoggerPath = 'HKLM:\SOFTWARE\WOW6432Node\Lenovo\VantageService\FileLogger'`. This is Lenovo service configuration, not a policy.
- Produces `Set-LenovoVantageConfiguration -> [void]`, with `SupportsShouldProcess`:
  - For each name, `Get-ScheduledTask -TaskPath $lenovoScheduledTaskPath -TaskName <name> -ErrorAction 'SilentlyContinue'`. If the task is not already `Disabled`, run `Disable-ScheduledTask` and log `INFO`. A missing task is logged `INFO` and not treated as an error.
  - Write the strings `LenovoVantageShell = 'Trace'` and `AllLogs = 'Trace'` under `$lenovoFileLoggerPath`, creating the key if needed.

- [ ] **Step 1: Add to `tests/Script.Tests.ps1`:** `It 'never writes group policies'`. The script text has no match for `(?i)\\Policies\\` and no match for `(?i)\.adm[xl]\b`.

- [ ] **Step 2: Write `tests/LenovoConfiguration.Tests.ps1`.** Mock `Get-ScheduledTask` and `Disable-ScheduledTask`, and point `$lenovoFileLoggerPath` to `TestRegistry:\...`.
  - `It 'disables both Lenovo update tasks when they are enabled'`: `Disable-ScheduledTask -Times 2`.
  - `It 'leaves already disabled tasks alone'`: `Disable-ScheduledTask -Times 0`.
  - `It 'does not fail when the Lenovo tasks do not exist'`.
  - `It 'turns on Vantage file logging'`.
  - `It 'is idempotent'`. Running it twice gives the same state and no error.

- [ ] **Step 3: Run** the tests, expecting FAIL. Then **implement**, then **run** again, expecting PASS.

- [ ] **Step 4: Commit**: `git commit -m "feat: disable Lenovo's own update tasks and enable Vantage logging"`.

### Task 7: Run SU Helper and evaluate results

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (Settings; new functions)
- Test: `tests/LenovoUpdate.Tests.ps1`

**Interfaces:**
- Consumes: `Invoke-NativeProcess`, `Test-BiosUpdatePower` (the caller checks it), `$suHelperPath`.
- Produces these settings:
  - `$lenovoSuspendBitLockerForBios = $true`, with a comment mirroring `$dellAutoSuspendBitLocker`.
  - `$lenovoRebootTypes = '0,3,5'`.
  - `$lenovoNonBiosPackageTypes = '0,1,2,4'`.
  - `$lenovoBusyExitCode = 2`.
  - `$lenovoUpdateClassNames = @('Lenovo_Updates', 'LenovoUpdates')`.
  - `$lenovoLogSourcePath = Join-Path -Path $env:ProgramData -ChildPath 'Lenovo\Vantage\Logs'`.
  - `$lenovoFailedStatusPattern = 'Fail'`.
  - `$lenovoInstalledStatusPattern = 'Installed'`.
  - `$lenovoRestartStatusPattern = 'Reboot|Restart'`.
  - `$lenovoBiosTitlePattern = 'BIOS|UEFI'`.
- Produces `Get-LenovoUpdateHistory -> [PSCustomObject[]]`. It reads from namespace `root\Lenovo` the first class in `$lenovoUpdateClassNames` that exists. It returns objects with `PackageID, Title, Version, Severity, Status` (an empty array if no class or no rows) and logs which class was used.
- Produces `Invoke-LenovoUpdate -> [void]`. It sets `$script:retryNeeded` and `$script:vendorRestartRequired` and throws on failure. Sequence:
  1. Snapshot the history.
  2. If `$lenovoSuspendBitLockerForBios`:
     1. run `-autoupdate -scanonly`.
     2. if any history row whose `Title -match $lenovoBiosTitlePattern` has a `Status -notmatch $lenovoInstalledStatusPattern`, and the system-drive BitLocker `ProtectionStatus` is `On`, run `Suspend-BitLocker -MountPoint $env:SystemDrive -RebootCount 1` and log it.

     Otherwise BIOS is excluded through `-packagetype $lenovoNonBiosPackageTypes`.
  3. Run `-autoupdate -reboottype $lenovoRebootTypes -noreboot`, plus `-packagetype ...` when BIOS is excluded, through `Invoke-NativeProcess -AllowedExitCodes 0, 2 -TimeoutMinutes 120`. On `2`, log a busy WARNING, set `$script:retryNeeded` and return.
  4. Snapshot again. Changed rows (new `PackageID`, or same `PackageID` with a different `Status`) are this run's results. Log each as `Lenovo package <PackageID> '<Title>' <Version> (<Severity>): <Status>`.
  5. If any changed row's `Status -match $lenovoRestartStatusPattern`, set `$script:vendorRestartRequired`. Log each unchanged row whose `Status -notmatch $lenovoInstalledStatusPattern` as a WARNING: `Lenovo package <PackageID> '<Title>' was not installed (needs a forced restart or power-off, skipped by design)`. These never block success.
  6. Copy `*.log` from `$lenovoLogSourcePath`, recursively, to `C:\Temp\<COMPUTERNAME>-Lenovo-<originalname>`.
  7. If any changed row's `Status -match $lenovoFailedStatusPattern`, throw `"Lenovo update failed for: <PackageID list>"`.

- [ ] **Step 1: Write `tests/LenovoUpdate.Tests.ps1`.** Mock `Invoke-NativeProcess`, `Get-CimClass`/`Get-CimInstance` (`root\Lenovo`), `Get-BitLockerVolume` and `Suspend-BitLocker`. Feed a different history before and after the update call with `Mock ... -ParameterFilter` plus a call counter.
  - `It 'calls SU Helper with -autoupdate -reboottype 0,3,5 -noreboot'`: an exact `ArgumentList` match.
  - `It 'treats an unchanged history as up to date'`: no throw, `$script:retryNeeded` `$false`, `$script:vendorRestartRequired` `$false`.
  - `It 'defers when SU Helper reports busy'`: exit `2` sets `$script:retryNeeded` and makes no second snapshot.
  - `It 'sets the restart flag for a package whose status needs a restart'`.
  - `It 'throws listing the failed package and still sets the restart flag for the others'` (Review Focus 4).
  - `It 'suspends BitLocker once when a BIOS package is applicable'`: `Suspend-BitLocker -Times 1` with `RebootCount 1`.
  - `It 'excludes BIOS packages and leaves BitLocker alone when the setting is off'` (Review Focus 5): `ArgumentList` contains `-packagetype 0,1,2,4`, and `Suspend-BitLocker -Times 0`.
  - `It 'uses LenovoUpdates when Lenovo_Updates does not exist'`.
  - `It 'warns about packages left uninstalled without failing the run'`.

- [ ] **Step 2: Run** the tests. Expected: FAIL.

- [ ] **Step 3: Implement** `Get-LenovoUpdateHistory` and `Invoke-LenovoUpdate`.

- [ ] **Step 4: Run** the tests. Expected: all pass.

- [ ] **Step 5: Commit**: `git commit -m "feat: run Lenovo updates through SU Helper and record results"`.

### Task 8: Wire the Lenovo branch and update docs

**Files:**
- Modify: `UpdateFirmware-Claude.ps1` (main block: add the Lenovo branch next to Dell/HP; script help `.SYNOPSIS` and `.DESCRIPTION` mention Lenovo)
- Modify: `CLAUDE.md` (What this is, How the script runs, Lenovo branch with exit codes and settings, BIOS password caveat, the new `tests/` runner command under "Checks before finishing a change")
- Modify: `README.md` (only if the wording needs it)
- Test: `tests/Main.Tests.ps1`

**Interfaces:**
- Consumes: all of the above.
- Main Lenovo branch, after `Register-RecurringTask` and `$powerReady`:
  1. `Install-LenovoThinInstaller`
  2. `Set-LenovoVantageConfiguration`
  3. if `$powerReady`, `Invoke-LenovoUpdate`; otherwise log `'Lenovo update application was skipped until AC power and battery conditions are satisfied.'` and set `$script:retryNeeded`.

- [ ] **Step 1: Write `tests/Main.Tests.ps1`.** Use the AST to assert the main block's call order: `Get-UpdateVendor` comes before `Test-UpdateDue`, and `Remove-LenovoVantageApp` comes between them. The Lenovo branch calls `Install-LenovoThinInstaller`, `Set-LenovoVantageConfiguration` and `Invoke-LenovoUpdate`, in that order.

- [ ] **Step 2: Run** it, expecting FAIL. Then **implement** the wiring, then **run** the full suite, expecting all pass.

- [ ] **Step 3: Update CLAUDE.md and the script help.** Run the full suite again. `Script.Tests.ps1` must still pass (ASCII, 115 columns, PSSA).

- [ ] **Step 4: Commit**: `git commit -m "feat: wire Lenovo branch into main flow; document it"`.

### Task 9: On-device acceptance on a ThinkPad (manual, before wide deployment)

This task settles the spec's "must be verified on a real Lenovo" list. Run the deployment copy as SYSTEM, for example with `psexec -s`, on a test ThinkPad that has the standard Lenovo Vantage installed. If possible, also run it on one ThinkCentre. Record the findings in `docs/superpowers/specs/2026-12-09-lenovo-support-findings.md`.

- [ ] **Step 1: Trimmed package installs** (spec item 1). Check the deployment log for `ThinInstaller installation completed with exit code 0`, and that `suhelper.exe` and `VantageService` exist. If the install fails on a missing file referenced by `config.json`, remove those entries (`bundle`, `license`, `dependencies`) from `config.json`, re-test, and commit the edited file.
- [ ] **Step 2: Removal** (spec items 5 and 9). Check that the standard Vantage and its Appx packages are gone and that the second run does not run `Uninstall -Vantage` again. Record the registry or service signal that tells a standard install from a ThinInstaller install. If `Uninstall -Vantage` removes a ThinInstaller install too, change Task 4's condition to use that signal and add a test.
- [ ] **Step 3: SU Helper behavior** (spec items 2, 3 and 8):
  - **Return timing:** time `suhelper.exe -autoupdate -reboottype 0,3,5 -noreboot` against the add-in log. If it returns before installs finish, add `Wait-LenovoUpdateIdle` (poll `Get-LenovoUpdateHistory` every 60 s until the snapshot is unchanged for 3 polls, at most 120 min) and call it after the update in `Invoke-LenovoUpdate`, with a test.
  - **Lenovo's scheduled tasks** (spec items 6 and 8): confirm both tasks exist under `\Lenovo\ImController\Plugins\` after the install, and are disabled after the run. Confirm SU Helper still runs while they are disabled. If the task names differ, update `$lenovoScheduledTaskNames` and the Task 6 tests. Do not fall back to group policies.
  - **Silence:** confirm no restart, no `SUMessageBox.exe` window and no toast appear, with a user logged on during the run.
- [ ] **Step 4: WMI results** (spec item 4). Record the real class name, property names and `Status` values for installed, failed and needs-restart. Update `$lenovoUpdateClassNames`, `$lenovoFailedStatusPattern`, `$lenovoRestartStatusPattern`, `$lenovoInstalledStatusPattern` and the Task 7 tests to match.
- [ ] **Step 5: BIOS and BitLocker** (spec item 7). With a BIOS update applicable and BitLocker on, check that the log shows the suspend and the pending-restart marker. Restart by hand and confirm the machine boots without asking for the recovery key and that BitLocker is back on.
- [ ] **Step 6: Commit** the findings and any adjustments: `git commit -m "fix: adjust Lenovo branch to on-device findings"`.
