# Lenovo Test Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Lenovo branch of `UpdateFirmware.ps1` install updates on a real ThinkPad, including a BIOS that normally forces a restart, with Lenovo's own update schedule switched off and no restart ever started.

**Architecture:** Everything stays in the single script as small functions that read script-scope settings. SU Helper does the scan and the normal updates, and the script waits for each session by following the add-in's log. A forced-restart BIOS is then staged by the script itself with Lenovo's `winuptp.exe -s`.

**Tech Stack:** Windows PowerShell 5.1, Pester 5.7.1, PSScriptAnalyzer 1.24, Lenovo Commercial Vantage Enterprise Package, SU Helper.

**Spec:** `docs/superpowers/specs/2026-12-10-lenovo-test-fixes-design.md`

## Global Constraints

- Read `CLAUDE.md`, `docs/architecture.md` and `docs/powershell-style.md` before editing the script, and `docs/pester.md` before editing `tests\`.
- Windows PowerShell 5.1 only. `UpdateFirmware.ps1` stays pure ASCII with CRLF, at most 115 characters a line.
- Never add a restart or shutdown. Never write under `HKLM\SOFTWARE\Policies`. Never read `.admx` files.
- Never run `UpdateFirmware.ps1`. Only the tests run.
- Log only with `Write-UpdateLog`. Run external programs only through `Invoke-NativeProcess`.
- SU Helper update arguments stay `-autoupdate -reboottype 0,3,5 -noreboot`. Reboot types 1 and 4 are never passed.
- Every new function: `[CmdletBinding()]`, `[OutputType()]`, comment-based help, approved verb, singular noun, and `SupportsShouldProcess` if it changes state.
- Test command, from the repo root: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1`. Baseline: 100 passed, 0 failed. It includes the PSScriptAnalyzer check.
- `LOGS-FROM-LENOVO-TEST\` holds real machine data. Never stage it. Always `git add` files by name.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **The user hasn't restarted since the BIOS was staged, and the script runs again.** The BIOS must not be flashed a second time. (Task 5)
2. **The laptop is unplugged while the drivers install.** The BIOS step must be deferred, not started on battery. (Task 5)
3. **The BIOS download fails, for example at the proxy.** The run defers the BIOS and keeps the driver results. (Task 5)
4. **The add-in's log never shows the end line.** The run defers, reads no results and doesn't hang. (Task 3)
5. **`UpdateSchedule.xml` is damaged or locked.** A WARNING is logged, the tasks are still disabled and the run continues. (Task 2)

## Before Task 1

The working tree has uncommitted work from the owner: the new log share path in `UpdateFirmware.ps1`, `CLAUDE.md`, and three files in `docs\`. Commit these as they are in one commit, `chore: update the log share path and split CLAUDE.md`, so the task commits contain only their own changes. Do this only if the owner agreed to it at the handoff.

## Files

| File | Change |
|---|---|
| `UpdateFirmware.ps1` | All script changes |
| `tests/LenovoInstall.Tests.ps1`, `tests/LenovoRemoval.Tests.ps1` | Task 1 |
| `tests/LenovoConfiguration.Tests.ps1` | Task 2 |
| `tests/Main.Tests.ps1` | Tasks 1 and 2 |
| `tests/LenovoUpdate.Tests.ps1` | Tasks 3, 4 and 5 |
| `tests/LenovoSession.Tests.ps1` | New in Task 3 |
| `tests/LenovoBios.Tests.ps1` | New in Task 5 |
| `docs/architecture.md`, `PROBLEMS.txt`, `TODO.md` | Task 6 |

---

### Task 1: Install without the Vantage app

**Files:**
- Modify: `UpdateFirmware.ps1` (header help lines 4-6, settings lines 74-75, `Install-LenovoVantageLite`, its call in the main block, and the help of `Set-LenovoVantageConfiguration` and `Enable-LenovoVantageLogging`)
- Test: `tests/LenovoInstall.Tests.ps1`, `tests/LenovoRemoval.Tests.ps1` (one test name, line 83), `tests/Main.Tests.ps1`

**Interfaces:**
- Produces: `Install-LenovoThinInstaller` (no parameters, `[void]`), which replaces `Install-LenovoVantageLite`. `$lenovoInstallArguments = 'Install -ThinInstaller'`.

- [ ] **Step 1: Change the tests.** Rename the function in `LenovoInstall.Tests.ps1` and `Main.Tests.ps1`, and replace "Lite" in the test names of all three files. In `LenovoInstall.Tests.ps1` rename the install test to `installs with Install -ThinInstaller after checking both signatures` and assert:

```powershell
Should -Invoke -CommandName 'Invoke-NativeProcess' -Times 1 -Exactly -ParameterFilter {
    $ArgumentList -ceq 'Install -ThinInstaller' -and $FilePath -like "*$lenovoInstallerName"
}
```

- [ ] **Step 2: Run the tests.** Expected: the `LenovoInstall` and `Main` tests fail because `Install-LenovoThinInstaller` doesn't exist.
- [ ] **Step 3: Implement.** Rename the function, change the setting and update every comment, help text and log line that says "Lite". The case of `Install -ThinInstaller` matters. The behaviour is otherwise unchanged: skip when SU Helper and the service exist, check both signatures, wait for `Lenovo.Vantage.InstallerHelper`.
- [ ] **Step 4: Run the tests.** Expected: 100 passed. `Select-String -Path UpdateFirmware.ps1, tests\*.ps1 -Pattern 'VantageLite|\bLite\b'` finds nothing.
- [ ] **Step 5: Commit** `UpdateFirmware.ps1` and the three test files: `fix: install Lenovo tools without the Vantage app`.

---

### Task 2: Keep Lenovo's schedule off

**Files:**
- Modify: `UpdateFirmware.ps1` (settings, `Set-LenovoVantageConfiguration`, main block)
- Test: `tests/LenovoConfiguration.Tests.ps1`, `tests/Main.Tests.ps1`

**Interfaces:**
- Produces:
  - `$lenovoSessionPath = Join-Path -Path $env:ProgramData -ChildPath 'Lenovo\Vantage\AddinData\LenovoSystemUpdateAddin\session'`
  - `$lenovoUpdateSchedulePath = Join-Path -Path $lenovoSessionPath -ChildPath 'UpdateSchedule.xml'`
  - `Set-LenovoVantageConfiguration` (no parameters, `[void]`). It never throws.

- [ ] **Step 1: Write the failing tests.** In `BeforeEach`, point `$lenovoUpdateSchedulePath` at a file in the test folder. Create it as UTF-16 with this content:

```xml
<?xml version="1.0" encoding="utf-16"?>
<SetScheduleRequest>
  <ScheduleList>
    <Item name="Frequency" value="Weekly" />
    <Item name="SchedulerAbility" value="ON" />
    <Item name="BIOSAndFirmwareAutoUpdates" value="ON" />
  </ScheduleList>
</SetScheduleRequest>
```

| Test | Asserts |
|---|---|
| `turns the schedule off in UpdateSchedule.xml and changes nothing else` | `SchedulerAbility` is `OFF`, the other two values are unchanged, the first two bytes are still `FF FE` |
| `leaves a schedule that is already off alone` | `LastWriteTimeUtc` is unchanged and nothing is logged about it |
| `logs nothing when the file and the tasks do not exist` | no throw, `Test-Path $logPath` is `$false` |
| `logs a WARNING and still disables the tasks when the file is damaged` | file content `not xml`; no throw, log matches `WARNING.*UpdateSchedule`, `Disable-ScheduledTask` runs 3 times |
| `continues when one task cannot be disabled` | `Disable-ScheduledTask` throws for `LenovoSystemUpdateAddin_WeeklyTask` only; no throw, a WARNING, the other two are disabled |

In `Main.Tests.ps1`:
- Add `switches Lenovo's schedule off every day, before the due check`: the first `Set-LenovoVantageConfiguration` offset in `$mainTry.Body` is greater than that of `Remove-LenovoVantageApp` and less than that of `Test-UpdateDue`.
- Remove `Set-LenovoVantageConfiguration` from the order test and from the `treats <_> as best effort` cases. The function itself is now best effort.

- [ ] **Step 2: Run the tests.** Expected: the new tests fail.
- [ ] **Step 3: Implement.**
  - Load and save the file with `[System.Xml.XmlDocument]`, which keeps the encoding. Save only if the value changes.
  - Use one `try/catch` with a WARNING for the file and one for each task. Keep the three task names. Drop the "was not found" log line, because this now runs daily.
  - In the main block, call it right after `Remove-LenovoVantageApp` inside `if ($vendor -eq 'Lenovo')`. Delete the old call and its `try/catch` after the install.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Commit** `UpdateFirmware.ps1` and the two test files: `fix: keep Lenovo's own update schedule off`.

---

### Task 3: Wait for Lenovo's sessions to finish

**Files:**
- Create: `tests/LenovoSession.Tests.ps1`
- Modify: `UpdateFirmware.ps1` (settings, two new functions before `Invoke-LenovoUpdate`, `Invoke-LenovoUpdate`)
- Test: `tests/LenovoUpdate.Tests.ps1`

**Interfaces:**
- Consumes: `$lenovoLogSourcePath`, `Set-LenovoVantageConfiguration` (Task 2).
- Produces:
  - `Get-LenovoSessionLogOffset` returns `[hashtable]`: full path to length in bytes, for each `LenovoSystemUpdateAddin\*.log` under `$lenovoLogSourcePath`. Empty when there are none.
  - `Wait-LenovoUpdateSession -LogOffset <hashtable> -TimeoutMinutes <int>` returns `[bool]`: `$true` when the session that started after the offsets has ended.
  - Settings: `$lenovoSessionStartText = 'SystemUpdate_DoAutoUpdate auto update start!'`, `$lenovoSessionEndText = 'SystemUpdate_DoAutoUpdate auto update end!'`, `$lenovoSessionPollSeconds = 10`, `$lenovoSessionStartMinutes = 5`, `$lenovoScanMinutes = 30`, `$lenovoUpdateMinutes = 120`.

- [ ] **Step 1: Write the failing tests** in `LenovoSession.Tests.ps1`. Mock `Start-Sleep`. A mock body can append to the log, which simulates progress. Use this real line as the model:

```text
2026-12-10 16.39.16.503:[tid:9] Info [<<SystemUpdate_DoAutoUpdate>b__0>d.MoveNext]: SystemUpdate_DoAutoUpdate auto update end!
```

| Test | Asserts |
|---|---|
| `returns true when start and end appear in a new log file` | `$true` |
| `ignores an earlier session in the same file` | the file already has start and end before the offset, nothing new: `$false` |
| `waits until the end line appears` | start is there, the end is appended on the third sleep: `$true`, `Start-Sleep` ran 3 times |
| `gives up after 5 minutes when no session starts` | `$false`, `Start-Sleep` ran exactly 30 times with `-TimeoutMinutes 120` |
| `gives up at the timeout when the session never ends` | start only, `-TimeoutMinutes 10`: `$false`, 60 sleeps |
| `reads a log that another process has open for writing` | hold the file open with `[System.IO.FileShare]::ReadWrite`: `$true` |
| `reads a file again from the start when it is shorter than its offset` | `$true` |
| `returns an empty offset table when the log folder does not exist` | `Count` is 0, no throw |

- [ ] **Step 2: Change `LenovoUpdate.Tests.ps1`.** In `BeforeEach`, mock `Get-LenovoSessionLogOffset` (`@{}`), `Wait-LenovoUpdateSession` (`$true`) and `Set-LenovoVantageConfiguration`. Add:

| Test | Asserts |
|---|---|
| `waits for the scan before it starts the update` | record the order of calls: `scan`, `wait`, `update`, `wait` |
| `defers without updating when the scan does not finish` | the first wait returns `$false`: `$script:retryNeeded` is `$true`, no native call without `scanonly`, no `Suspend-BitLocker` |
| `defers without reading results when the update does not finish` | the second wait returns `$false`: `$script:retryNeeded` is `$true`, no history read after it, `Resume-BitLocker` runs 0 times with a BIOS pending |
| `switches the schedule off again after the session, also when the update fails` | `-ForEach` success and a failed row: `Set-LenovoVantageConfiguration` runs once |
| `scans even when BIOS updates are switched off` | `$lenovoSuspendBitLockerForBios = $false`: the scan runs, `-packagetype 0,1,2,4` is still used |

The scan now always runs, so in the two tests that set `$lenovoSuspendBitLockerForBios = $false` and expect busy, the history is read twice before the update. Update the mock's call counter (`$afterCall` is always 3) and the expected `historyCalls` (2).

- [ ] **Step 3: Run the tests.** Expected: the new tests fail.
- [ ] **Step 4: Implement.**
  - `Wait-LenovoUpdateSession` counts polls instead of reading the clock: check, then `Start-Sleep -Seconds $lenovoSessionPollSeconds`. It is finished when at least one start line is seen after the offsets and there are as many end lines as start lines. Open files with `FileShare ReadWrite, Delete`, decode as UTF-8, and treat a read error as "nothing new in this poll".
  - `Invoke-LenovoUpdate`: take the offsets right before each SU Helper call and wait after exit code 0. On `$false`, log a WARNING, set `$script:retryNeeded = $true` and return. After an unfinished update, `$noBiosStaged` stays `$false`.
  - In `finally`, call `Set-LenovoVantageConfiguration` before `Copy-LenovoLog`.
- [ ] **Step 5: Run the tests.** Expected: all pass, and the new file runs in seconds.
- [ ] **Step 6: Commit** `UpdateFirmware.ps1` and the two test files: `fix: wait for Lenovo update sessions to finish`.

---

### Task 4: Read Lenovo's real results

**Files:**
- Modify: `UpdateFirmware.ps1` (settings, one new function, `Invoke-LenovoUpdate`)
- Test: `tests/LenovoUpdate.Tests.ps1`

**Interfaces:**
- Consumes: `$lenovoSessionPath` (Task 2), the finished scan (Task 3).
- Produces:
  - `Get-LenovoPendingUpdate` returns one `[PSCustomObject]` for each applicable package, with string properties `PackageID`, `PackageType`, `RebootType`, `Title`, `Version`, `ReadmeUrl`, `DescriptorPath`. Callers wrap it in `@()`.
  - In `Invoke-LenovoUpdate`: `$pendingUpdates`, read once after the scan.
  - Settings: `$lenovoFailedStatusPattern = 'Fail|Timeout|NotExist'`, `$lenovoInstalledStatusPattern = '^(Already)?Installed|^InstallSuccess|^Success'`, `$lenovoNotApplicableStatus = 'NotApplicable'`, `$lenovoForcedRestartType = 'RebootForced'`, `$lenovoNoRestartType = 'NoRebootRequired'`.

Element names in `$lenovoSessionPath\UpdateTaskList.xml` (UTF-16), under `CheckForUpdatesResult/UpdateList/UpdateInformation`: `PackageID`, `PackageType` (`Driver`, `FirmWare`, `Bios`), `PackageRebootType` (`RebootRequested`, `RebootDelayed`, `RebootForced`, `NoRebootRequired`), `PackageDesc`, `PackageVersion`, `ReadmeUrl`, `PackageDescPath`.

- [ ] **Step 1: Write the failing tests.** Mock `Get-LenovoPendingUpdate` in the existing `BeforeEach` (returns `$script:pendingUpdates`, default `@()`).

`Describe 'Get-LenovoPendingUpdate'`:

| Test | Asserts |
|---|---|
| `returns the applicable packages from UpdateTaskList.xml` | a UTF-16 file with a driver and the BIOS `r0zuj32w` / `Bios` / `RebootForced` / `1.38`: all seven properties |
| `returns nothing when the file does not exist` | count 0, no throw. Lenovo can delete the list when nothing is left. |
| `throws when the file is damaged` | throws |

`Describe 'Invoke-LenovoUpdate'`:

| Test | Asserts |
|---|---|
| `does not warn about <_>` with `AlreadyInstalled`, `NotApplicable` | unchanged row: the log has no `was not installed` |
| `reports a restart when an installed package needs one` | pending `RebootRequested`, row `Applicable` to `InstallSuccess`: `$script:vendorRestartRequired` is `$true` |
| `reports no restart when an installed package needs none` | same with `NoRebootRequired`: `$false` |
| `treats <_> as failed` with `InstallFailed`, `DownloadFailed`, `InstallTimeout`, `InstallerFileNotExist` | changed row: throws `*failed for: a*` |
| `says why a forced-restart package was skipped` | pending `FirmWare` / `RebootForced`, unchanged `Applicable`: log matches `WARNING.*was not installed.*forces a restart` |
| `does not suspend BitLocker for SU Helper when the pending BIOS forces a restart` | pending `Bios` / `RebootForced`: `Suspend-BitLocker` runs 0 times |
| `does not suspend BitLocker for a BIOS that is <_>` with `AlreadyInstalled`, `NotApplicable` | 0 times |

- [ ] **Step 2: Run the tests.** Expected: the new tests fail.
- [ ] **Step 3: Implement.**
  - A BIOS row counts as pending for SU Helper when its title matches `$lenovoBiosTitlePattern`, its status is neither installed nor `NotApplicable`, and its `PackageID` is not a forced-restart package in `$pendingUpdates`. A BIOS row that is missing from the list therefore still suspends BitLocker, which is the safe side.
  - The restart flag is set when a changed row has an installed status and its pending package's `RebootType` is known and isn't `NoRebootRequired`. Keep the existing check on the status text.
- [ ] **Step 4: Run the tests.** Expected: all pass, including the existing BitLocker tests unchanged.
- [ ] **Step 5: Commit** `UpdateFirmware.ps1` and `tests/LenovoUpdate.Tests.ps1`: `fix: recognise Lenovo's real update results`.

---

### Task 5: Stage a forced-restart BIOS

**Files:**
- Create: `tests/LenovoBios.Tests.ps1`
- Modify: `UpdateFirmware.ps1` (settings, two new functions before `Invoke-LenovoUpdate`, `Invoke-LenovoUpdate`)
- Test: `tests/LenovoUpdate.Tests.ps1`

**Interfaces:**
- Consumes: the `Get-LenovoPendingUpdate` objects and settings (Task 4), `Test-InstallerSignature -Path -SignerPattern`, `Test-BiosUpdatePower`, `Invoke-NativeProcess`.
- Produces:
  - `Suspend-SystemDriveBitLocker` (no parameters) returns `[bool]`: `$true` only if this call suspended BitLocker. Move the existing code out of `Invoke-LenovoUpdate` with its log lines unchanged.
  - `Install-LenovoBiosUpdate -Package <PSCustomObject>` (`[void]`, `SupportsShouldProcess`).
  - Settings: `$lenovoBiosFolderPath` = `$permanentFolderPath\LenovoBios`, `$lenovoBiosMarkerPath` = `$permanentFolderPath\LenovoBiosStaged.json`, `$lenovoDownloadRoot = 'https://download.lenovo.com/'`, `$lenovoBiosStagedExitCodes = @(0, 14, 3010)`, `$lenovoBiosUnconfirmedExitCodes = @(1, 2)`, `$lenovoBiosRestartFirstExitCode = 13`, `$lenovoBiosRejectedExitCodes = @(3, 4, 5, 6, 7, 8, 9, 10, 11)`.

**Order inside `Install-LenovoBiosUpdate`.** Each step ends the function if it applies:

1. Marker for the same `PackageID`, `StagedAt` later than the last boot: log INFO "already staged", set `$script:vendorRestartRequired = $true`, return. Marker older than the last boot: log a WARNING that the BIOS did not take effect, delete the marker, go on.
2. Read the descriptor at `DescriptorPath`. The `Package` element's `id` must equal `PackageID`. `Files/Installer/File/Name` must match `^[A-Za-z0-9_]+\.exe$`. `ReadmeUrl` must start with `$lenovoDownloadRoot`. Otherwise throw. If `Install/Cmdline` doesn't contain `winuptp.exe`, log a WARNING and return.
3. `Test-BiosUpdatePower` is `$false`: log a WARNING, set `$script:retryNeeded = $true`, return.
4. Recreate `$lenovoBiosFolderPath`. Download the installer from the `ReadmeUrl` folder plus the file name with `Invoke-WebRequest -UseBasicParsing`, TLS 1.2 and progress off. If it fails: log a WARNING, set `$script:retryNeeded = $true`, return.
5. The SHA-256 must equal `Files/Installer/File/CRC`, otherwise throw. Check the signature with signer `Lenovo`.
6. Extract with `/VERYSILENT /DIR="<folder>\Extracted" /EXTRACT="YES"`. `winuptp.exe` must exist there. Check its signature too.
7. `Suspend-SystemDriveBitLocker`, then run `winuptp.exe` with exactly `-s`, `TimeoutMinutes = 60`. Never pass the descriptor's own arguments, because they contain `-r`.
8. Act on the exit code:

| Exit code | Result |
|---|---|
| 0, 14, 3010 | Write the marker `{ PackageID, StagedAt }` (UTC, `'o'` format), set `$script:vendorRestartRequired = $true`, log that the update completes at the next restart and that the user must choose Restart, not Shut down. |
| 1, 2 | Same, but as a WARNING that the result is unconfirmed and `WINUPTP.log` must be checked. |
| 13 | WARNING, `$script:vendorRestartRequired` and `$script:retryNeeded` are `$true`, resume BitLocker. |
| 3-11 | Resume BitLocker, then throw `Lenovo BIOS update <PackageID> failed with exit code <n>`. |
| anything else, or a timeout | Throw. BitLocker stays suspended with the existing WARNING text. |

9. In `finally`, copy `WINUPTP.log` from the extracted folder to `$logFolderPath\$computerName-WINUPTP.log` if it exists. Best effort.

BitLocker is resumed only if this function suspended it. A failed `Resume-BitLocker` is logged as a WARNING and doesn't replace the original error.

- [ ] **Step 1: Write the failing tests** in `LenovoBios.Tests.ps1`. Mock `Invoke-WebRequest` so that it writes a small file to `$OutFile`, and put that file's real SHA-256 in the test descriptor. Mock `Invoke-NativeProcess` so that the extract call creates `winuptp.exe` and the `-s` call returns `$script:winuptpExitCode`. Mock `Test-InstallerSignature`, `Test-BiosUpdatePower`, `Get-CimInstance` (last boot time) and the three BitLocker commands.

| Test | Asserts |
|---|---|
| `downloads from Lenovo, checks and stages the BIOS` | URI is `https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.exe`, 2 signature checks, `winuptp.exe` ran once with `$ArgumentList -ceq '-s'`, the marker has `r0zuj32w` |
| `never passes -r to winuptp` | 0 calls where `$FilePath -like '*winuptp.exe'` and `$ArgumentList -match '-r'` |
| `suspends BitLocker for one restart before it stages the BIOS` | call order, `$RebootCount -eq 1` |
| `treats exit code <_> as staged` with 0, 14, 3010 | restart flag `$true`, `Resume-BitLocker` 0 times |
| `treats exit code <_> as unconfirmed` with 1, 2 | no throw, a WARNING, restart flag `$true`, marker written, `Resume-BitLocker` 0 times |
| `defers on exit code 13` | both flags `$true`, `Resume-BitLocker` once, no marker |
| `fails and resumes BitLocker on exit code 8` | throws `*r0zuj32w failed with exit code 8*`, `Resume-BitLocker` once |
| `keeps BitLocker suspended when the outcome is unknown` | the `-s` call throws: rethrown, `Resume-BitLocker` 0 times |
| `does not flash again before the computer has restarted` | marker newer than the last boot: no download, no native call, restart flag `$true`, `$script:retryNeeded` is `$false` |
| `tries again when a staged BIOS did not take effect` | marker older than the last boot: a WARNING and `winuptp.exe` runs |
| `defers when the power is not connected any more` | `Test-BiosUpdatePower` is `$false`: `$script:retryNeeded` is `$true`, no download |
| `defers when the download fails` | `Invoke-WebRequest` throws: no throw, a WARNING, `$script:retryNeeded` is `$true`, no `Suspend-BitLocker` |
| `refuses a download with the wrong hash` | throws, no native call |
| `refuses a package name with a path in it` | file name `..\evil.exe`: throws, no download |
| `refuses a download outside download.lenovo.com` | `ReadmeUrl` is `https://example.com/r0zuj32w.html`: throws, no download |
| `skips a BIOS that does not use winuptp` | `Cmdline` is `Flash.cmd /quiet`: a WARNING, no throw, no download |
| `changes nothing with -WhatIf` | no download, no native call, no `Suspend-BitLocker` |

Add to `LenovoUpdate.Tests.ps1`, with `Install-LenovoBiosUpdate` mocked in `BeforeEach`:

| Test | Asserts |
|---|---|
| `stages a forced-restart BIOS after the other updates` | called once with `$Package.PackageID -eq 'r0zuj32w'`, after the second wait |
| `stages the BIOS even when a driver failed` | called once, and the function still throws `*failed for: bad*` |
| `does not stage a BIOS when <_>` with `SU Helper is busy`, `the update does not finish` | 0 calls |
| `does not stage a BIOS when BIOS updates are switched off` | `$lenovoSuspendBitLockerForBios = $false`: 0 calls |
| `leaves other forced-restart firmware alone` | pending `FirmWare` / `RebootForced`: 0 calls |
| `does not say a staged BIOS was not installed` | the log has no `was not installed` for `r0zuj32w` |

- [ ] **Step 2: Run the tests.** Expected: the new tests fail.
- [ ] **Step 3: Implement.** In `Invoke-LenovoUpdate`, stage the BIOS after the result rows are logged and before the failed rows are thrown.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Check the restart rule.** `Select-String -Path UpdateFirmware.ps1 -Pattern 'Restart-Computer|shutdown|winuptp.*-r\b'` finds nothing.
- [ ] **Step 6: Commit** `UpdateFirmware.ps1` and the two test files: `feat: stage Lenovo BIOS updates that force a restart`.

---

### Task 6: Update the notes

**Files:**
- Modify: `docs/architecture.md` (repo files and the Lenovo branch), `PROBLEMS.txt`, `TODO.md`

- [ ] **Step 1: `docs/architecture.md`.** Describe the ThinInstaller mode, the daily schedule switch-off, the session wait, the BIOS step with its exit-code table, and the reboot-type restart rule. Remove the statements these replace.
- [ ] **Step 2: `PROBLEMS.txt`.**
  - Mark B2, B12 and B15 as answered by the test of 2026-12-10, and B13 as fixed by the ThinInstaller mode.
  - Record for B6 that the scan status values are known and the install values are not.
  - Replace A3, because the script has now been tested once on a real Lenovo.
  - Add the five items under "Must be confirmed on the ThinkPad" in the spec as B16-B20.
- [ ] **Step 3: `TODO.md`.** Replace the "Lenovo Lite" item with this plan and add Task 7 as open.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Commit** the three files: `docs: describe the Lenovo test fixes`.

---

### Task 7: Test on the ThinkPad (owner, manual)

Not for an agent. Main must not be deployed to Lenovo computers before this passes.

Result of 2026-12-11: the Vantage app was removed, Lenovo's schedule stayed off and drivers were installed. **No BIOS was staged**, because Lenovo had deleted the package descriptor before the script read it. That is fixed now.

For the third test, follow the steps below with the current `main`. The order has changed: the updates, including the BIOS, now run as SYSTEM, like in daily use. If the BIOS were installed by hand first, the SYSTEM run would have no BIOS left to download, and the proxy would not be tested.

- [ ] **Step 1: Prepare.** Save all work and have the BitLocker recovery key at hand. Copy the script with the real password and the `LenovoCommercialVantage\` folder to the laptop. Earlier versions left extra files in `C:\Temp`; delete them once:

```powershell
Remove-Item -Path "C:\Temp\$env:COMPUTERNAME-*" -Exclude "$env:COMPUTERNAME-UpdateFirmware.log"
```

- [ ] **Step 2: Save the new version without updating.** Unplug the charger, and any dock or screen that charges the laptop. Run the script from an elevated PowerShell. It saves the new copy and the task, and postpones the updates because there is no AC power. Expected: the log says `Updates were deferred` and then `UpdateFirmware completed`.
- [ ] **Step 3: Run the updates as SYSTEM.** Plug in the charger. The battery must be at least 50% full. Delete `C:\ProgramData\Manufacturer-Updates\LastSuccess.txt` if it exists, so that the run is due. Then start the task `ManufacturerFirmwareUpdates` in Task Scheduler. Stay with the laptop. **It must not restart by itself.** If it does, stop the rollout: `winuptp.exe -s` restarts the computer, and the BIOS step must be redesigned.
- [ ] **Step 4: Check before restarting.** First wait until this second run has ended: after its `Run type: scheduled/saved copy` line, the log says `UpdateFirmware completed` or shows an `[ERROR]` line. This can take over two hours. Don't restart before that.

```powershell
Get-Date
Get-ScheduledTask -TaskPath '\Lenovo\Vantage\Schedule\' | Select-Object -Property TaskName, State
Select-String -Path 'C:\ProgramData\Lenovo\Vantage\AddinData\LenovoSystemUpdateAddin\session\UpdateSchedule.xml' -Pattern 'SchedulerAbility'
Get-AppxPackage -AllUsers -Name 'E046963F.*' | Select-Object -Property Name
Get-CimInstance -Namespace 'root\Lenovo' -ClassName 'Lenovo_Updates' | Select-Object -Property PackageID, Status
Get-BitLockerVolume -MountPoint 'C:' | Select-Object -Property ProtectionStatus
Get-CimInstance -ClassName 'Win32_BIOS' | Select-Object -Property SMBIOSBIOSVersion
```

Expected: the three `LenovoSystemUpdateAddin` tasks are `Disabled` or missing, `SchedulerAbility` is `OFF`, there is no Vantage app, the drivers are installed and BitLocker is `Off` (suspended). The log says that BIOS update `r0zuj32w` is staged or, as a WARNING, that the staging is unconfirmed (`winuptp.exe` returned 1 or 2). The log also shows that the BIOS download worked and, near the end, `Log copy completed`. This proves that the computer account can reach Lenovo and the log share. The BIOS version is still the old one.

- [ ] **Step 5: Restart** with Start > Restart, not Shut down. Expected: the BIOS updates, Windows starts without asking for the recovery key, and the last two commands show `ProtectionStatus` `On` and BIOS version 1.38.
- [ ] **Step 6: Sign in, wait 20 minutes and repeat the two schedule checks** (`Get-ScheduledTask` and `Select-String`). This shows whether the schedule stays off.
- [ ] **Step 7: Collect** `C:\Temp\<PC>-UpdateFirmware.log` and the commands' output, then delete the script copy that contains the password.
