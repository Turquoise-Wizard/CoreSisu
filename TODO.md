# TODO

- [ ] **Change the update interval from 30 days to 14 days.** Set `$updateIntervalDays = 14` in `UpdateFirmware-Claude.ps1`. Also update:
  - the help text and comments that say "30 days".
  - CLAUDE.md, which describes the 30-day check.
  - the scheduled task name `ManufacturerFirmwareUpdates-30Day`. If it is renamed, add the old name to the cleanup the way `$previousTaskName` handles the old weekly task, so machines don't end up with two tasks.
