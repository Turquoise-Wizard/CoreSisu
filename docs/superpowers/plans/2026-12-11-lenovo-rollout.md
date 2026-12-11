# Plan: Lenovo support and BIOS updates in UpdateFirmware.ps1

Status: 2026-12-11. Based on `main` at commit `21f3d7b`.

## 1. The issue being tackled

- [UpdateFirmware.ps1](../../../UpdateFirmware.ps1) silently installs BIOS, firmware and driver updates on Dell, HP and Lenovo computers. It is deployed once, then a daily SYSTEM task runs it and applies updates every 14 days.
- **Goal:** make it work on Lenovo business models (ThinkPad, ThinkCentre, ThinkStation), including BIOS updates.
- **Problem:** no BIOS update has ever been installed on a real Lenovo through this script. The fix is written but not proven.
- **Why it matters:** BIOS updates are a project requirement. A mistake can restart a user's computer or trigger a BitLocker recovery prompt.
- **Blocked until solved:** deployment to any Lenovo computer.

**Rules that must hold** (full list in [CLAUDE.md](../../../CLAUDE.md)):
- Never restart the computer automatically.
- Never write group policies, and never read `CommercialVantage.admx`.
- Never commit a real BIOS password.
- Only the tests may be run on a development PC, never the script itself.
- Ask the owner before pushing, merging or opening a PR.

## 2. Progress so far

### Proven on the test laptop (ThinkPad L490, 2026-12-11)
- [x] The Vantage app is removed and does not come back.
- [x] Drivers install: 12 pending packages, then 4, then 2.
- [x] Lenovo's own schedule stays off after the script switches it off.
- [x] The script correctly waits for Lenovo's scan and update sessions to end.

### Fixed after that test (244 tests pass, not yet run on a laptop)
- [x] **BIOS:** Lenovo's update session deletes the BIOS description file. The script now reads it right after the scan.
- [x] **BIOS download:** 120-second limit per attempt, plus a second try through the proxy Lenovo uses.
- [x] **Reinstall:** the script waits until Vantage is really removed before it installs again.
- [x] **Schedule:** also switched off right before the update session, in case a restart cuts off the run.
- [x] **Logging:** one log file only, `C:\Temp\<COMPUTERNAME>-UpdateFirmware.log`, copied to the share.
- [x] **Clearer log:** a line every 5 minutes while Lenovo works, the last restart time, and the final schedule and app state.
- [x] **False warnings** about already installed packages are gone.

### Findings and decisions that shape the rest
- The real BIOS package `r0zuj32w` (version 1.38) passes the script's hash and signature checks.
- The BIOS is staged with `winuptp.exe -s` and completes when the user chooses **Restart**, not Shut down. **This command has never run yet.**
- The 12:09 scheduled run was denied access to the log share. It most likely used the computer account.
- The 10:32 run stopped in the log at 10:37:50. The owner's own restart is the likely cause, but this is not proven.

## 3. What's left to do

**Before the next laptop test**
- [ ] 1. Find out who restarted the laptop on 2026-12-11.
- [ ] 2. Give the computer accounts write access to the log share.

**The test that decides the rollout**
- [ ] 3. Run the third ThinkPad test, with the BIOS step running as SYSTEM.
- [ ] 4. Review the results, then fix problems or update the notes.

**Before a wide rollout**
- [ ] 5. Decide whether to add a lock against two runs at once.
- [ ] 6. Test one Dell and one HP computer.
- [ ] 7. Roll out in small steps.

**Low priority**
- [ ] 8. Work through the remaining open items in [PROBLEMS.txt](../../../PROBLEMS.txt).
- [ ] 9. Delete the old backup that still contains `BPW.bin`.

## 4. How to tackle it

### 1. Who restarted the laptop (owner)
- Run this on the laptop:

```powershell
Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1074, 6008; StartTime = [datetime]'2026-12-11 10:30'; EndTime = [datetime]'2026-12-11 12:15' } | Format-List TimeCreated, Message
```

- Event 1074 names the program and the user. Event 6008 means an unexpected shutdown.
- **Risk:** if a Lenovo package started the restart, SU Helper's `-noreboot` is not enough. Stop and solve that first.

### 2. Log share access (owner)
- Grant write access in both the share and folder permissions, for example to *Domain Computers*.
- The path is `$networkLogFolderPath` in the script. Without access, the script only logs a warning and continues.

### 3. Third ThinkPad test (owner)
- Follow **Task 7** in [the test plan](2026-12-10-lenovo-test-fixes.md), which has every step and command.
- In short: run the script with the charger unplugged, so that it only saves the new version. Then plug in the charger and start the task `ManufacturerFirmwareUpdates`, so that the updates run as SYSTEM.

**Passes when:**
- the laptop never restarts by itself
- the log says the BIOS is staged
- the BIOS is 1.38 after the restart
- Windows does not ask for the recovery key, and BitLocker is on again
- the log reaches the share

### 4. Review the results
- **Input:** the log file and the output of the check commands.

| Result | Next step |
|---|---|
| The laptop restarts by itself | Stop the rollout and redesign the BIOS step. |
| `winuptp.exe` returns 1 or 2 | Staging is unconfirmed. Read the `WINUPTP.log` lines and check the BIOS version after the restart. |
| The download fails as SYSTEM | Look at `Get-LenovoProxyUri` and the download in `Install-LenovoBiosUpdate`. |
| The test passes | Remove the Lenovo warning in [README.md](../../../README.md), then update `PROBLEMS.txt`, [TODO.md](../../../TODO.md) and [docs/architecture.md](../../architecture.md). |

- Write a failing test before each code fix.
- Run the full suite before each commit:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1
```

### 5. Lock against two runs (owner decides)
- The daily task and a run started by hand can overlap today (D3 in `PROBLEMS.txt`).
- **Suggested approach:** a system-wide mutex at the start of the main block. A second run logs a line and ends.
- **Risk:** the lock must also be released after a crash, and the second run must not write `LastSuccess.txt`.

### 6. Dell and HP check
- *Assumption:* neither has been tested on a real computer since the logging change. No such test is on record.
- **Check on Dell:** `/scan -silent` works without its old log and report options.
- **Check on HP:** the report stays in `HPIA-Work\Report`.
- **Check on both:** only one log file appears in `C:\Temp`.
- The log now shows only whether the whole step worked, not each package.

### 7. Rollout
- *Assumption:* deployment goes through SCCM, in small groups first.
- Put the real password only in the deployment copy and limit who can read that folder.
- Keep Lenovo out until item 3 passes. ThinkCentre and ThinkStation are untested, and a BIOS package that does not use `winuptp.exe` is skipped with a warning.

### 8. Remaining open items
- **On a real Lenovo:** hotkeys after the Vantage removal (B4), BitLocker resume cases (B11), and Fast Startup shutdown with a staged BIOS (B24).
- **Package size:** check whether the 525 MB app bundle is needed (B23).
- **Code and tests:** the missing tests in C13 and the small findings in section C.

### 9. Old backup (owner)
- Delete `X:\Powershell\Manufacturer-Updates-backup-2026-12-11.bundle` once the repo is confirmed to be fine.
