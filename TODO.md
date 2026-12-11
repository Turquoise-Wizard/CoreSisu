# TODO

## Lenovo support (branch `lenovo-support`)

The plan is `docs/superpowers/plans/2026-12-09-lenovo-support.md`. Tasks 1-8 and the final whole-branch review are done. Task 9 is pending (owner).

- [x] Task 1: Pester test harness and script-wide checks.
- [x] Task 2: Detect ThinkPad, ThinkCentre and ThinkStation as Lenovo.
- [x] Task 3: Deploy the `LenovoCommercialVantage\` package folder.
- [x] Task 4: Remove the Lenovo Vantage apps and update tools every day, ahead of the due check.
- [x] Task 5: `Install-LenovoThinInstaller` (Commercial Vantage in ThinInstaller mode).
- [x] Task 6: `Set-LenovoVantageConfiguration`. Disable Lenovo's own update scheduled tasks and turn on file logging. **No group policies, no .admx.**
- [x] Task 7: `Get-LenovoUpdateHistory` and `Invoke-LenovoUpdate` (run SU Helper and evaluate the results).
- [x] Task 8: Wire the Lenovo branch into the main flow, update CLAUDE.md, add Main.Tests.
- [x] Final whole-branch review (fix wave applied). It must go through the deferred minor findings in `PROBLEMS.txt`.
- [x] Finish the branch. Merged to `main`.
- [ ] Task 9 (owner, manual): on-device acceptance on a real ThinkPad before wide deployment. Plan Task 9 has the steps, and `PROBLEMS.txt` has the extra items to check.

## Other

- [x] **Change the update interval from 30 days to 14 days.** `$updateIntervalDays = 14` in `UpdateFirmware.ps1`.
  - [x] The help text and comments say 14 days. Nothing says "30 days" any more.
  - [x] CLAUDE.md describes the 14-day check.
  - [x] The scheduled task is now `ManufacturerFirmwareUpdates`. The `-30Day` name was never deployed, so it needs no cleanup. Only the old `-Weekly` task is removed (`$previousTaskName`).
- [ ] **Lenovo test fixes** (plan `docs/superpowers/plans/2026-12-10-lenovo-test-fixes.md`, merged to `main`). This replaces the earlier item that switched Lenovo to the Vantage app install mode, which installed the app.
  - [x] Tasks 1-6: `Install -ThinInstaller`, Lenovo's schedule switched off, the session wait, the real status values, BIOS staging with `winuptp.exe -s`, and these notes. Tested only with mocks.
  - [x] Second test on the ThinkPad, 2026-12-11. The Vantage app was removed, Lenovo's schedule stayed off and drivers were installed. No BIOS was staged.
  - [x] Fixes after that test, on `main`: the BIOS descriptor is read in time, the script waits until Vantage is really removed, there is only one log file, and packages that are already installed give no warnings.
  - [ ] Task 7 (owner, manual): the third test on the ThinkPad. The updates now run as SYSTEM in it. The whole remaining work is in `docs/superpowers/plans/2026-12-11-lenovo-rollout.md`. It must pass before main is deployed to Lenovo computers. The items to confirm are B7, B11, B16 and B20 in `PROBLEMS.txt`.
- [ ] **Two runs can overlap** (D3 in `PROBLEMS.txt`). Ask the owner whether to add a lock.
- [x] **Remove `BPW.bin`.** The owner deleted it from the working tree.
  - [x] Removed from git history on 2026-12-11 with a history rewrite and a force push, at the owner's request. Commit IDs from before that date no longer match.
