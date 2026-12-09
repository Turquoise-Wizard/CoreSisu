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
- [ ] Finish the branch (merge or PR). Ask the owner first.
- [ ] Task 9 (owner, manual): on-device acceptance on a real ThinkPad before wide deployment. Plan Task 9 has the steps, and `PROBLEMS.txt` has the extra items to check.

## Other

- [x] **Change the update interval from 30 days to 14 days.** Done: the task is now `ManufacturerFirmwareUpdates`; no `-30Day` cleanup is needed because that task was never deployed. Set `$updateIntervalDays = 14` in `UpdateFirmware-Claude.ps1`. Also update:
  - the help text and comments that say "30 days".
  - CLAUDE.md, which describes the 30-day check.
  - the scheduled task name `ManufacturerFirmwareUpdates-30Day`. If it is renamed, add the old name to the cleanup the way `$previousTaskName` handles the old weekly task, so machines don't end up with two tasks.
- [ ] Decide what to do about `BPW.bin`. It is committed to the repo, nothing uses it, and it is probably an HP BIOS password file. Consider removing it from the repo and its history.
