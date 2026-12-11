# Handoff: Lenovo support for UpdateFirmware-Claude.ps1

Date: 2026-12-09. Branch: `lenovo-support`. HEAD: see `git log` (script fixes at `1ff0e4e`, notes after it). The working tree is clean.

## What is being built

`UpdateFirmware-Claude.ps1` silently applies BIOS, firmware and driver updates on Dell and HP machines and never restarts the machine. Read `CLAUDE.md` first: it has the hard constraints and the style guide. This branch adds Lenovo business models (ThinkPad, ThinkCentre, ThinkStation) through the **Lenovo Commercial Vantage Enterprise Package in ThinInstaller mode**:

1. Remove the consumer Lenovo Vantage apps and update tools every day.
2. Install Commercial Vantage without the UI (`Install -ThinInstaller`).
3. Disable Lenovo's own auto-update scheduled tasks.
4. Run `suhelper.exe -autoupdate -reboottype 0,3,5 -noreboot`.
5. Read the results from WMI.

The BIOS password is shared with Dell and HP. Lenovo's tools can't take one, and at default BIOS settings it isn't needed.

- Design (binding): `docs/superpowers/specs/2026-12-09-lenovo-support-design.md`
- Plan, 9 tasks: `docs/superpowers/plans/2026-12-09-lenovo-support.md`

## Owner rules you must follow

- **Never read or use `CommercialVantage.admx`/`.adml`, and never write under `HKLM:\SOFTWARE\Policies\`.** No group policies, not even as a fallback. The owner was emphatic about this. It is also stored in memory (`no-group-policies.md`).
- Only Commercial Vantage is used. All other Lenovo apps are removed, because users don't use them.
- Only business models are supported. The removal step may run every day. Lenovo is not managed through Group Policy or Intune.
- `BPW.bin` was removed from git history on 2026-12-11. The commit IDs in this file are from before that.
- Don't push, merge or open a PR without asking. `origin/lenovo-support` exists, and local is ahead of it.
- Every commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- The owner works in the VS Code extension. `/plugin` commands don't work there, so they must run in the terminal CLI.

## Progress

The work runs under the superpowers **subagent-driven-development** skill. For each task:
1. A sonnet implementer writes the code.
2. A reviewer checks spec compliance and quality.
3. Any Critical or Important finding goes through a fix loop, with up to 5 rounds.

| Task | State | Commits |
|---|---|---|
| 1 Pester harness and script-wide checks | done | `6c72d66..c44bdd4` |
| 2 Vendor detection (`Get-UpdateVendor`) | done, 1 fix round | `c44bdd4..988ce7b` |
| 3 Deploy the package folder (`Resolve-LenovoPackagePath`) | done | `988ce7b..ee83d60` |
| 4 Daily removal (`Remove-LenovoVantageApp`) | done, 1 fix round (removal no longer blocks updates) | `ee83d60..4d769cf` |
| 5 `Install-LenovoThinInstaller` | done | `4d769cf..ac2f3d8` |
| 6 `Set-LenovoVantageConfiguration` | done | |
| 7 `Get-LenovoUpdateHistory` and `Invoke-LenovoUpdate` | done | |
| 8 Wire the main flow, update CLAUDE.md, Main.Tests | done | |
| Final whole-branch review and fix wave | done | up to `1ff0e4e` |
| 9 On-device acceptance | pending, manual, for the owner (no Lenovo available) | |

Remaining: Task 9 (owner, on a real ThinkPad), then `superpowers:finishing-a-development-branch`. Ask the owner before any merge or push.

## How to resume

1. Read the ledger: `.superpowers/sdd/2026-12-09-lenovo-support/progress.md`. It is git-ignored and holds the rulings and every deferred finding. Briefs, reports and review diffs are in the same folder.
2. Tests (Windows PowerShell 5.1, Pester 5.7.1, PSScriptAnalyzer 1.24.0): `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1`. 94 of 94 currently pass.

### Rulings in force (from the ledger)

1. `Get-UpdateVendor` does not log. The main flow logs `Detected vendor:` after the due check, so not-due days stay silent.
2. Task 9 is manual and goes to the owner at the end.
3. If the package can't be found during the `Uninstall -Vantage` step, the script logs a WARNING and continues.
- Removal runs **before** `Test-UpdateDue`. It must never throw: each removal has its own try/catch with a WARNING, and MSI accepts 0, 1605, 1641 and 3010.

### Interfaces for Tasks 6-8

These script settings already exist. Don't redefine them:
- `$suHelperPath`
- `$lenovoServiceName` (`VantageService`)
- `$lenovoPackageFolderName`
- `$lenovoInstallerName`
- `$lenovoSuHelperSetupRelativePath`
- `$lenovoAppxNames`
- `$lenovoUpdateToolNames`

These functions exist:
- `Get-UpdateVendor`
- `Resolve-LenovoPackagePath`
- `Remove-LenovoVantageApp -> [bool]`
- `Install-LenovoThinInstaller -> [void]`

`$sourceFolderPath` replaces `$PSScriptRoot` inside functions.

## Open problems

See `PROBLEMS.txt`:
- A: what isn't working yet.
- B: what must be checked on a real Lenovo.
- C: deferred minor findings.

Also see `TODO.md`.
