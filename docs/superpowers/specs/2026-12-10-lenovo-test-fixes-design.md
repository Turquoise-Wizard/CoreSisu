# Lenovo fixes after the ThinkPad test: design

Date: 2026-12-10. Approved by the owner in conversation. Amends `2026-12-09-lenovo-support-design.md`; where the two differ, this one wins.

## Why

The first run on a real ThinkPad L490 (2026-12-10) installed nothing. It also installed the Vantage app and left Lenovo's own weekly update schedule running. The owner decided:

- Lenovo's own update schedule must be off.
- BIOS updates must be included on Lenovo.

The existing rules still apply: never restart the computer, never write group policies.

## What the test showed

| Finding | Evidence |
|---|---|
| `Install -Lite` installs the Vantage app. | Owner's note B13. Lenovo's guide gives `Install -ThinInstaller` as the mode without the app. |
| Lenovo's tasks don't exist when the script disables them. | Script looked at 16:37:56. The add-in created them at 16:38:01. |
| The add-in re-enables `_TVSUUpdateTask_Once` each time it starts. | All three add-in logs. |
| SU Helper returns at once. The session continues in the add-in. | The scan ran for 74 s, the update call came within 1 s and got exit code 2 (busy). |
| The add-in logs `SystemUpdate_DoAutoUpdate auto update start!` and `... auto update end!` for each session. The WMI history is written just before the end line. | Add-in log of the scan. |
| After a scan, `UpdateTaskList.xml` lists the applicable packages with type and reboot type. | 15 packages. BIOS `r0zuj32w` is `Bios` / `RebootForced`. |
| Real status values after a scan are `Applicable`, `AlreadyInstalled`, `NotApplicable`. | `update_history.txt`. |
| SU Helper's `-noreboot` only covers reboot type 5. The BIOS is type 1 and its command is `winuptp.exe -r`. | [SU Helper docs](https://docs.lenovocdrt.com/guides/lcv/suhelper/), package descriptor. |
| Lenovo documents an unattended BIOS update: run `WINUPTP -s`, then restart or fully shut down yourself. | [README for R0ZUJ32W](https://download.lenovo.com/pccbbs/mobiles/r0zuj32w.html). |

## Design

1. **Install mode.** Use `Install -ThinInstaller`. A computer that has the app from the earlier test is cleaned up by the existing `Remove-LenovoVantageApp`.
2. **Schedule off.** Set `SchedulerAbility` to `OFF` in Lenovo's `UpdateSchedule.xml` and disable the three `LenovoSystemUpdateAddin` tasks. Do this on every daily run, before the 14-day check, and again after each update session. It is best effort and logs only what it changes.
3. **Wait for sessions.** After SU Helper accepts a scan or an update, wait for the add-in's end line before going on. If it doesn't come in time, defer to the next day and don't read results.
4. **BIOS.**
   - SU Helper keeps installing everything that doesn't force a restart (`-reboottype 0,3,5 -noreboot`), including a BIOS of those types.
   - A forced-restart BIOS is staged by the script, last: read Lenovo's package descriptor, download the package from `download.lenovo.com`, check its SHA-256 and Lenovo signature, extract it in the restricted folder, suspend BitLocker for one restart, run `winuptp.exe -s`.
   - The update completes when the user next restarts.
5. **Results.** Recognise the real status values. Lenovo's statuses don't say whether a restart is needed, so take that from the package's reboot type.

## Approaches considered for BIOS

| Approach | Trade-off |
|---|---|
| **SU Helper, plus `WINUPTP -s` for forced-restart BIOS (chosen)** | Meets both rules. More code, and it relies on Lenovo's documented unattended method. |
| SU Helper only | Simplest, but the BIOS never updates on models like the L490. |
| Let SU Helper install forced-restart packages | Restarts users' computers. Breaks a hard rule. |

## Behaviour that matters

- **Already staged.** If the BIOS was staged and the computer hasn't restarted since, it is not flashed again.
- **Power.** AC and battery are checked again right before the BIOS step, because the driver session can take up to two hours.
- **Download failure.** The BIOS step is deferred to the next day. The other updates keep their results.
- **BitLocker.** Resume it only when it is certain that no BIOS was staged. Otherwise it stays suspended until the next restart, as today.
- **WINUPTP exit codes.** Lenovo's sources disagree about `1`: the README calls it an error, the package descriptor counts it as success. Treat `1` and `2` as "possibly staged": log a WARNING, report a restart as needed and keep BitLocker suspended.

## Not included

- Forced-restart firmware other than BIOS (Intel ME, some docks). It is skipped and logged.
- A BIOS package that doesn't use `winuptp.exe`, which may include ThinkCentre and ThinkStation. It is skipped with a WARNING.
- The log share path and its permissions. The owner handles those.

## Must be confirmed on the ThinkPad

1. `winuptp.exe -s` doesn't restart the computer, and which exit code it returns.
2. The schedule stays off after the next add-in start and after a user signs in.
3. The end line is also written for an update session, not only for a scan.
4. Which status values appear after an install.
5. The SYSTEM account can download from `download.lenovo.com` through the proxy.

## Calls made while writing this

These weren't discussed, so correct them if they're wrong:

- The session wait uses the add-in's log, because it is the only end signal seen in the test. It is not a documented interface.
- The wait limits are 30 minutes for a scan and 120 for an update.
- `$lenovoSuspendBitLockerForBios` keeps its meaning. `$false` leaves all BIOS packages out.
- `_TVSUUpdateTask` (monthly) stays in the list. It wasn't on the test laptop, but the add-in's files can create it.
