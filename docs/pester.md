# Pester rules for the tests folder

### Skipping Tests

`Set-ItResult -Skipped` (and `-Inconclusive`) ends the `It` block immediately - it throws an
internal error record that Pester catches and records as the test result. Code after the call
does not run, so a trailing `return` is unreachable dead code; do not add one. Reviewers,
including automated ones, recurrently suggest the redundant `return`.

```powershell
# Good - Set-ItResult ends the test; nothing after it runs
It 'Validates the required version' {
    if (-not $dependency.ContainsKey('RequiredVersion')) {
        Set-ItResult -Skipped -Because 'No RequiredVersion to validate'
    }
    Test-VersionConstraint -Version $dependency.RequiredVersion | Should -BeTrue
}

# Bad - the return can never execute; Set-ItResult already threw
It 'Validates the required version' {
    if (-not $dependency.ContainsKey('RequiredVersion')) {
        Set-ItResult -Skipped -Because 'No RequiredVersion to validate'
        return
    }
    Test-VersionConstraint -Version $dependency.RequiredVersion | Should -BeTrue
}
```

Prefer `-Skip:$condition` on `It`, `Context`, or `Describe` when the condition is known at
discovery time; reserve `Set-ItResult -Skipped` for conditions only known at runtime inside
the test body.

```powershell
# Good - a discovery-time condition uses the -Skip parameter
It 'Runs only on Windows' -Skip:(-not $IsWindows) {
    Get-Service | Should -Not -BeNullOrEmpty
}
```

`-Skip:` is evaluated during discovery, so its expression can only read state that exists at
discovery time: automatic variables, script-scope values, and `-ForEach` data bound by an
enclosing block. A `-Skip:` expression that reads a variable assigned in `BeforeAll` sees
`$null`, because `BeforeAll` does not run until execution. The test then skips
unconditionally, and a skipped test reads as a passing build.

```powershell
# Bad - $expectedTracks is assigned in BeforeAll, so -Skip: sees $null and always skips
BeforeAll {
    $expectedTracks = Get-ExpectedTrackCount
}

It 'Reports the expected track count' -Skip:($null -eq $expectedTracks) {
    (Get-Album -Name 'Example').Tracks.Count | Should -Be $expectedTracks
}
```

`$_` inside a `-Skip:` expression is bound by an *enclosing* `Context` or `Describe`
`-ForEach`, never by the `It`'s own `-ForEach`. PowerShell evaluates the `-Skip:` argument
before `It` receives its `-ForEach` collection, so on an `It`-level `-ForEach` the `$_` in
the skip condition is always `$null` and the condition skips every generated case, including
the ones that should have run. Put the `-ForEach` on an enclosing `Context` when the skip
condition needs to read the current item.

Measured on Pester 6.1.0 with two cases, one of which should run: the `It`-level form skipped
both, and moving `-ForEach` to the enclosing `Context` correctly ran one and skipped the other.

```powershell
# Good - -ForEach on the enclosing Context, so $_ is bound when -Skip: is evaluated
BeforeDiscovery {
    $albums = @(
        @{ Name = 'First'; ExpectedTracks = 9 }
        @{ Name = 'Second'; ExpectedTracks = $null }
    )
}

Describe 'Get-Album' {
    Context 'Album <_.Name>' -ForEach $albums {
        It 'Reports the expected track count' -Skip:($null -eq $_.ExpectedTracks) {
            (Get-Album -Name $_.Name).Tracks.Count | Should -Be $_.ExpectedTracks
        }
    }
}

# Bad - $_ is not bound yet on the It block's own -ForEach, so every case skips
Describe 'Get-Album' {
    It 'Reports the expected track count' -ForEach $albums -Skip:($null -eq $_.ExpectedTracks) {
        (Get-Album -Name $_.Name).Tracks.Count | Should -Be $_.ExpectedTracks
    }
}
```

Compare against `$null` explicitly in skip conditions instead of relying on truthiness.
`-not 0` is `$true`, so a legitimately configured `0` silently skips the test that was meant
to verify it.

```powershell
# Good - only a missing value skips
Context 'Case <_.Name>' -ForEach $cases {
    It 'Honors the retry limit' -Skip:($null -eq $_.RetryLimit) {
        (Get-RetryPolicy).Limit | Should -Be $_.RetryLimit
    }
}

# Bad - a configured RetryLimit of 0 skips too
Context 'Case <_.Name>' -ForEach $cases {
    It 'Honors the retry limit' -Skip:(-not $_.RetryLimit) {
        (Get-RetryPolicy).Limit | Should -Be $_.RetryLimit
    }
}
```

### Pester Version Pinning

This rule is specific to Pester. Pin other dependencies normally.

Never pin Pester itself to an exact version in a dependency manifest such as `*.depend.psd1`;
use `Version = 'latest'`. Pester 6 runs discovery for each test file separately, and resolving
`Describe` triggers PowerShell module autoloading. Autoloading always selects the highest
installed version, overriding whatever version was explicitly imported beforehand. A pin below
the version already baked into the CI runner image therefore can never be honored, and the run
fails during discovery:

```text
Could not load file or assembly 'Pester, Version=6.0.1.0'. Assembly with same name is already loaded
```

This was observed twice on hosted runners: one module repository pinned `6.0.1` against an
image carrying `6.1.0` and all 19 of its test files failed to run, and another repository's CI
was red for eight days for the same reason.

The rule governs the Pester version the suite itself runs on. A deliberate side-by-side compatibility
matrix is the exception: a repository that verifies its code against more than one Pester major
installs those extra versions on purpose, from a manifest that is installed but never imported,
and selects one explicitly inside a separate process. Autoloading never competes with that pin,
because a version is already imported by the time discovery runs. Keep the exact pins in an
install-only manifest, and keep `latest` for the version the suite itself runs on.

```powershell
# Good - always resolve whatever Pester the runner already has
@{
    Pester = @{
        Version = 'latest'
    }
}

# Bad - a pin below the runner's installed version can never win against autoloading
@{
    Pester = @{
        Version = '6.0.1'
    }
}
```

`Version = 'latest'` does cost reproducibility, and a new Pester release can land in a build
that was green yesterday. That trade-off is real, but for Pester there is no alternative that
works: an exact pin below the installed version cannot be honored however it is expressed.
`Import-Module -RequiredVersion` does not rescue it either, because autoloading re-resolves
`Describe` for every test file during discovery and picks the highest installed version
regardless of what was imported first. The only way to make a lower pin stick is to remove the
higher version from the machine before discovery starts, which a dependency manifest cannot
express. The real choice is between a build that resolves the newest Pester and a build that
does not run at all.

### Data-Driven Tests with -ForEach

An empty or `$null` `-ForEach` collection throws in Pester 6; Pester 5 silently generated no
tests instead. The throw happens during discovery, so it kills the whole container, and a
container that dies during discovery does not increment `FailedCount`. The build stays green
while every test in that file silently disappears.

Add `-AllowNullOrEmptyForEach` only to collections that can legitimately be empty. Leave it off
wherever an empty collection means something upstream is broken - there the throw is the signal
that is wanted.

```powershell
# Good - an optional set of extra cases may legitimately be empty
Describe 'Optional case' -ForEach $optionalCase -AllowNullOrEmptyForEach {
    It 'Runs when the case exists' {
        $_ | Should -Not -BeNullOrEmpty
    }
}

# Bad - hides a glob that matched no public functions at all
Describe 'Public function' -ForEach $publicFunction -AllowNullOrEmptyForEach {
    It 'Has comment-based help' {
        Get-Help -Name $_.Name | Should -Not -BeNullOrEmpty
    }
}
```

### Gating the Build on Pester Results

Set `Run.PassThru = $true` before gating on anything. With `-Configuration` and no `PassThru`,
`Invoke-Pester` returns nothing at all, so `$testResult` is `$null`, every gate below reads
`$null` as `0`, and the build passes unconditionally - the exact failure this section exists to
prevent.

Gate the build on `$testResult.FailedContainersCount`, not on filtering `Containers` by
`Passed`. A container that died during discovery still reports `Passed = $true`, so the obvious
filter matches nothing and silently reproduces the very failure it was written to catch.

Gate on `FailedBlocksCount` as well. `FailedCount` counts failed tests, and a `BeforeAll` or
`AfterAll` that throws is not a test. An `AfterAll` failure is the clearest case: its tests have
already passed, so the run reports `FailedCount = 0` and `FailedContainersCount = 0` while
`FailedBlocksCount = 1`. Without that gate a broken teardown ships green.

Also assert that tests actually ran, using `PassedCount + FailedCount`. `TotalCount` includes
tests that never ran, and skipped tests report `Executed = $true` and are not counted in
`NotRunCount`, so only passed plus failed distinguishes a suite that ran from one that did not.

```powershell
# Good - catches failed tests, broken setup/teardown, dead containers, and an empty run
$pesterConfiguration = New-PesterConfiguration
$pesterConfiguration.Run.Path = './tests'
$pesterConfiguration.Run.PassThru = $true

$testResult = Invoke-Pester -Configuration $pesterConfiguration
if ($testResult.FailedCount -gt 0) {
    throw "$($testResult.FailedCount) test(s) failed"
}

if ($testResult.FailedBlocksCount -gt 0) {
    throw "$($testResult.FailedBlocksCount) block(s) failed in setup or teardown"
}

if ($testResult.FailedContainersCount -gt 0) {
    throw "$($testResult.FailedContainersCount) container(s) failed during discovery"
}

if (($testResult.PassedCount + $testResult.FailedCount) -eq 0) {
    throw 'No tests executed'
}

# Bad - without Run.PassThru, Invoke-Pester returns $null and every gate below is a no-op
$testResult = Invoke-Pester -Configuration $pesterConfiguration

# Bad - a container that failed discovery still reports Passed = $true, so this matches nothing
$failedContainer = $testResult.Containers | Where-Object { -not $_.Passed }
if ($failedContainer) {
    throw 'Container failure'
}

# Bad - TotalCount includes tests that never ran, so it hides an empty run
if ($testResult.TotalCount -eq 0) {
    throw 'No tests executed'
}
```

`Set-ItResult -Inconclusive` interacts with the last gate. An inconclusive test executes but
lands in `InconclusiveCount` without incrementing `PassedCount` or `FailedCount`, so a suite
whose tests are all inconclusive reports `0 + 0` and trips the "No tests executed" check even
though it ran. Where inconclusive results are an expected outcome, include `InconclusiveCount`
in the sum; where they are not, leave it out so an all-inconclusive suite is caught.

### InModuleScope Placement

Put `InModuleScope` inside the `Context` or `It` that needs it; never wrap it around `Describe`
or `It`. Pester's own documentation advises against that enclosing placement. A top-level
`InModuleScope` is file-scope code, so it runs during discovery rather than execution -- and
because it requires the module to be loaded already, the `Import-Module` that satisfies it has
to sit at file scope too, where it also runs during discovery. Combined with Pester 6
discovering each test file separately, those discovery-time imports accumulate across files
until a later file's discovery hard-errors:

```text
Multiple script or manifest modules named 'ExampleModule' are currently loaded
```

Prefer the documented `InModuleScope -ModuleName <Name> -ScriptBlock { }` form inside the block
that needs module-internal access. `InModuleScope` requires the module to be loaded already -
otherwise the test fails with `No modules named 'X' are currently loaded` - so import it in
`BeforeAll`, which runs during execution rather than discovery.

```powershell
# Good - the module loads during execution, inside the block that needs it
Describe 'Get-Thing' {
    BeforeAll {
        Import-Module 'ExampleModule'
    }

    It 'Calls the private helper' {
        InModuleScope -ModuleName 'ExampleModule' -ScriptBlock {
            Get-Thing -Name 'example' | Should -Not -BeNullOrEmpty
        }
    }
}

# Bad - runs during discovery, and needs a file-scope import that runs during discovery too
InModuleScope 'ExampleModule' {
    Describe 'Get-Thing' {
        It 'Calls the private helper' {
            Get-Thing -Name 'example' | Should -Not -BeNullOrEmpty
        }
    }
}
```

### Matching Test Files Cross-Platform

`Get-ChildItem -Filter` is case-sensitive on Linux and case-insensitive on Windows. A build
script that collects test files with `-Filter` therefore finds them on Windows runners and
silently finds none on Linux ones, which reads as a passing build with zero tests. Match on
`Where-Object` with `-like`, which is case-insensitive on every platform.

```powershell
# Good - matches on Windows and Linux runners alike
$testFiles = Get-ChildItem -Path $testPath -Recurse -File |
    Where-Object { $_.Name -like '*.Tests.ps1' }

# Bad - case-sensitive on Linux, so 'Example.tests.ps1' is never found there
$testFiles = Get-ChildItem -Path $testPath -Recurse -File -Filter '*.Tests.ps1'
```
