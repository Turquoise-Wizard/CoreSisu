# CLAUDE.md

`UpdateFirmware.ps1` installs the Dell, HP or Lenovo update tool and silently applies BIOS, firmware and driver updates, never restarting the computer. It is deployed once (SCCM, share or USB). A SYSTEM scheduled task then starts it daily, but it applies updates only when the last successful run is at least 14 days old, so a skipped or deferred run is retried the next day.

## Hard constraints

- Windows PowerShell 5.1 only: no `? :`, `??`, `&&`, `||` or `-Parallel`.
- `UpdateFirmware.ps1` stays pure ASCII with CRLF line endings.
- The `$biosPassword = '<BIOS_PASSWORD>'` line stays one line and is the only line that matches `^\s*\$biosPassword\s*=`. Never commit a real password.
- Never add an automatic restart.
- The plaintext BIOS password goes on a command line only once, to create the Dell password file. HP gets it through `/BIOSPwdEnv`.
- Never write group policies (`HKLM\SOFTWARE\Policies`).
- Never run the script: it needs admin rights and changes the machine.

## Conventions

- Log only with `Write-UpdateLog -Level INFO|WARNING|ERROR`. Nothing goes to the console.
- Run external tools only through `Invoke-NativeProcess`. Add each new success code to `-AllowedExitCodes`.
- `$ErrorActionPreference = 'Stop'` applies to the whole script. A deferral sets `$script:retryNeeded = $true` and does not throw. A restart need sets `$script:vendorRestartRequired`.
- Build native command lines with single-quoted `-f` format strings, not backtick-escaped quotes.
- Style: `[CmdletBinding()]` and comment-based help on every function, approved verbs, singular nouns, no aliases, single quotes unless expanding, splatting instead of backtick continuation, no `;` chaining, at most 115 characters a line.

## Before finishing a change

- `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Test.ps1` passes.
- `Invoke-ScriptAnalyzer` reports no findings, and the script parses in Windows PowerShell 5.1.

## Read when needed

- `docs/architecture.md`: repo files, run modes, main flow, the Dell, HP and Lenovo branches and their exit codes. Read it before changing the flow or a vendor branch.
- `docs/powershell-style.md`: the full style guide and this script's exceptions to it. Read it before adding or restructuring a function.
- `docs/pester.md`: Pester rules. Read it before changing `tests\`.
