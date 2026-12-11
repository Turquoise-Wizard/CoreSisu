BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelper.ps1')

    $parseErrors = $null
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseFile(
        $scriptUnderTestPath, [ref]$null, [ref]$parseErrors)
    $mainTry = @($scriptAst.EndBlock.Statements |
            Where-Object { $_ -is [System.Management.Automation.Language.TryStatementAst] })[0]

    function Get-CommandAst {
        param($Ast, [string]$Name)
        @($Ast.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.CommandAst] -and
                    $node.GetCommandName() -eq $Name
                }, $true))
    }

    function Get-FirstOffset {
        param($Ast, [string]$Name)
        $found = Get-CommandAst -Ast $Ast -Name $Name
        if ($found.Count -eq 0) {
            return -1
        }
        $found[0].Extent.StartOffset
    }

    # Returns the if/elseif clause body whose condition text contains the given text.
    function Get-BranchBody {
        param($Ast, [string]$ConditionText, [int]$AfterOffset)
        $ifAsts = @($Ast.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.IfStatementAst]
                }, $true))
        foreach ($ifAst in $ifAsts) {
            foreach ($clause in $ifAst.Clauses) {
                if ($clause.Item1.Extent.StartOffset -gt $AfterOffset -and
                    $clause.Item1.Extent.Text -like "*$ConditionText*") {
                    return $clause.Item2
                }
            }
        }
        return $null
    }

    # Only branches after the recurring task registration are vendor update branches.
    $branchStart = (Get-CommandAst -Ast $mainTry.Body -Name 'Register-RecurringTask')[0].Extent.StartOffset
    $lenovoBody = Get-BranchBody -Ast $mainTry.Body -ConditionText "'Lenovo'" -AfterOffset $branchStart
}

Describe 'Main block wiring' {
    It 'has a main try block' {
        $mainTry | Should -Not -BeNullOrEmpty
    }

    Context 'One log file' {
        It 'shortens the log before anything else can write to it' {
            $limitOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Limit-UpdateLog'
            $vendorOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Get-UpdateVendor'
            $limitOffset | Should -BeGreaterThan -1
            $limitOffset | Should -BeLessThan $vendorOffset
        }

        It 'gives the log folder to no function and to no vendor tool' {
            $firstFunction = @($scriptAst.EndBlock.Statements |
                    Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })[0]
            $createFolder = $mainTry.Body.Statements[0]
            $folderUses = @($scriptAst.FindAll({
                        param($node)
                        $node -is [System.Management.Automation.Language.VariableExpressionAst] -and
                        $node.VariablePath.UserPath -eq 'logFolderPath'
                    }, $true))
            $otherUses = @($folderUses | Where-Object {
                    $offset = $_.Extent.StartOffset
                    $isSetting = $offset -lt $firstFunction.Extent.StartOffset
                    $isCreation = $offset -ge $createFolder.Extent.StartOffset -and
                        $offset -lt $createFolder.Extent.EndOffset
                    -not ($isSetting -or $isCreation)
                })
            $otherUses | ForEach-Object { "line $($_.Extent.StartLineNumber)" } | Should -BeNullOrEmpty
        }
    }

    Context 'Order before the due check' {
        It 'detects the vendor before the due check' {
            $vendorOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Get-UpdateVendor'
            $dueOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Test-UpdateDue'
            $vendorOffset | Should -BeGreaterThan -1
            $vendorOffset | Should -BeLessThan $dueOffset
        }

        It 'checks the deployment password before detecting the vendor' {
            $passwordThrow = @($mainTry.Body.FindAll({
                        param($node)
                        $node -is [System.Management.Automation.Language.ThrowStatementAst] -and
                        $node.Extent.Text -like '*Replace the BIOS password placeholder*'
                    }, $true))
            $passwordThrow.Count | Should -Be 1
            $vendorOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Get-UpdateVendor'
            $passwordThrow[0].Extent.StartOffset | Should -BeLessThan $vendorOffset
            $mainTry.Body.Extent.Text.IndexOf('$script:passwordProvided = (') |
                Should -BeLessThan $passwordThrow[0].Extent.StartOffset
        }

        It 'removes Lenovo apps between vendor detection and the due check' {
            $vendorOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Get-UpdateVendor'
            $removeOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Remove-LenovoVantageApp'
            $dueOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Test-UpdateDue'
            $removeOffset | Should -BeGreaterThan $vendorOffset
            $removeOffset | Should -BeLessThan $dueOffset
        }

        It "switches Lenovo's schedule off every day, before the due check" {
            $removeOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Remove-LenovoVantageApp'
            $configOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Set-LenovoVantageConfiguration'
            $dueOffset = Get-FirstOffset -Ast $mainTry.Body -Name 'Test-UpdateDue'
            $configOffset | Should -BeGreaterThan $removeOffset
            $configOffset | Should -BeLessThan $dueOffset
        }
    }

    It 'logs the last restart of the computer, which explains a run that was cut off' {
        $mainTry.Body.Extent.Text | Should -Match "'Last restart of the computer: \{0:yyyy-MM-dd HH:mm:ss\}' -f"
    }

    Context 'Vendor branches' {
        It 'keeps the Dell branch' {
            Get-BranchBody -Ast $mainTry.Body -ConditionText "'Dell'" -AfterOffset $branchStart |
                Should -Not -BeNullOrEmpty
        }

        It 'keeps the HP branch' {
            Get-BranchBody -Ast $mainTry.Body -ConditionText "'HP'" -AfterOffset $branchStart |
                Should -Not -BeNullOrEmpty
        }

        It 'has a Lenovo branch' {
            $lenovoBody | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Lenovo branch' {
        It 'calls the logging, install and update functions in order' {
            $loggingOffset = Get-FirstOffset -Ast $lenovoBody -Name 'Enable-LenovoVantageLogging'
            $installOffset = Get-FirstOffset -Ast $lenovoBody -Name 'Install-LenovoThinInstaller'
            $updateOffset = Get-FirstOffset -Ast $lenovoBody -Name 'Invoke-LenovoUpdate'
            $loggingOffset | Should -BeGreaterThan -1
            $installOffset | Should -BeGreaterThan $loggingOffset
            $updateOffset | Should -BeGreaterThan $installOffset
        }

        It 'does not wrap the ThinInstaller install in a try statement' {
            $installCall = (Get-CommandAst -Ast $lenovoBody -Name 'Install-LenovoThinInstaller')[0]
            $parent = $installCall.Parent
            $insideTry = $false
            while ($parent -and $parent -ne $lenovoBody) {
                if ($parent -is [System.Management.Automation.Language.TryStatementAst]) {
                    $insideTry = $true
                }
                $parent = $parent.Parent
            }
            $insideTry | Should -BeFalse
        }

        It 'treats <_> as best effort' -ForEach 'Enable-LenovoVantageLogging' {
            $functionName = $_
            $configCall = (Get-CommandAst -Ast $lenovoBody -Name $functionName)[0]
            $tryAst = $configCall.Parent
            while ($tryAst -and $tryAst -isnot [System.Management.Automation.Language.TryStatementAst]) {
                $tryAst = $tryAst.Parent
            }
            $tryAst | Should -Not -BeNullOrEmpty
            $tryAst.Body.Extent.Text | Should -Match $functionName
            $tryAst.CatchClauses.Count | Should -Be 1
            $catchAst = $tryAst.CatchClauses[0].Body
            $throwAsts = $catchAst.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.ThrowStatementAst]
                }, $true)
            @($throwAsts).Count | Should -Be 0
            $catchAst.Extent.Text | Should -Match '\$errorRecord = \$_'
            $catchAst.Extent.Text | Should -Match 'WARNING'
            $catchAst.Extent.Text | Should -Match '\$errorRecord\.Exception\.Message'
            $catchAst.Extent.Text | Should -Not -Match 'retryNeeded'
        }

        It 'saves the restart marker and rethrows when Invoke-LenovoUpdate fails' {
            $updateCall = (Get-CommandAst -Ast $lenovoBody -Name 'Invoke-LenovoUpdate')[0]
            $tryAst = $updateCall.Parent
            while ($tryAst -and $tryAst -isnot [System.Management.Automation.Language.TryStatementAst]) {
                $tryAst = $tryAst.Parent
            }
            $tryAst | Should -Not -BeNullOrEmpty
            $tryAst.CatchClauses.Count | Should -Be 1
            $catchAst = $tryAst.CatchClauses[0].Body
            $restartOffset = Get-FirstOffset -Ast $catchAst -Name 'Test-PendingRestart'
            $restartOffset | Should -BeGreaterThan -1
            $throwAsts = @($catchAst.FindAll({
                        param($node)
                        $node -is [System.Management.Automation.Language.ThrowStatementAst]
                    }, $true))
            $throwAsts.Count | Should -Be 1
            $throwAsts[0].Extent.StartOffset | Should -BeGreaterThan $restartOffset
            $catchAst.Extent.Text | Should -Match 'throw \$errorRecord'
        }

        It 'never lets a Test-PendingRestart failure replace the original Lenovo error' {
            $updateCall = (Get-CommandAst -Ast $lenovoBody -Name 'Invoke-LenovoUpdate')[0]
            $tryAst = $updateCall.Parent
            while ($tryAst -and $tryAst -isnot [System.Management.Automation.Language.TryStatementAst]) {
                $tryAst = $tryAst.Parent
            }
            $catchAst = $tryAst.CatchClauses[0].Body
            $restartCall = (Get-CommandAst -Ast $catchAst -Name 'Test-PendingRestart')[0]
            $innerTry = $restartCall.Parent
            while ($innerTry -and $innerTry -isnot [System.Management.Automation.Language.TryStatementAst]) {
                $innerTry = $innerTry.Parent
            }
            $innerTry | Should -Not -BeNullOrEmpty
            $innerTry.Extent.StartOffset | Should -BeGreaterThan $catchAst.Extent.StartOffset
            $innerTry.CatchClauses.Count | Should -Be 1
            $innerTry.CatchClauses[0].Body.Extent.Text | Should -Match 'WARNING'
            @($innerTry.CatchClauses[0].Body.FindAll({
                        param($node)
                        $node -is [System.Management.Automation.Language.ThrowStatementAst]
                    }, $true)).Count | Should -Be 0
        }

        It 'only updates when power is ready and otherwise defers' {
            $lenovoBody.Extent.Text | Should -Match '\$powerReady'
            $lenovoBody.Extent.Text |
                Should -Match 'Lenovo update application was skipped until AC power and battery'
            $lenovoBody.Extent.Text | Should -Match '\$script:retryNeeded = \$true'
        }
    }

    It 'still runs Test-PendingRestart after the vendor branches' {
        $lastBranchOffset = $lenovoBody.Extent.EndOffset
        $restartCalls = Get-CommandAst -Ast $mainTry.Body -Name 'Test-PendingRestart'
        @($restartCalls | Where-Object { $_.Extent.StartOffset -gt $lastBranchOffset }).Count |
            Should -BeGreaterThan 0
    }
}
