BeforeAll {
    $hadRegPath = $null -ne (Get-Variable -Name RegPath -Scope Global -ErrorAction SilentlyContinue)
    $savedRegPath = $global:RegPath
    $global:RegPath = 'HKLM:\DATHeadlessTests'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $corePath = Join-Path $repoRoot 'Driver Automation Tool\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psm1'
    $headlessPath = Join-Path $repoRoot 'Driver Automation Tool\Start-DATHeadlessBuild.ps1'
    $coreAst = [Management.Automation.Language.Parser]::ParseFile($corePath, [ref]$null, [ref]$null)
    foreach ($name in @('Resolve-DATDellBiosLogoAction', 'Export-DATBuildConfig', 'Import-DATBuildConfig')) {
        $node = $coreAst.Find({
            param($item)
            $item -is [Management.Automation.Language.FunctionDefinitionAst] -and $item.Name -eq $name
        }.GetNewClosure(), $true)
        if ($null -eq $node) { throw "Config function not found: $name" }
        . ([scriptblock]::Create($node.Extent.Text))
    }
    function Test-DATReferenceCatalogSource { param($OEM, $Source) return $false }
    $headlessAst = [Management.Automation.Language.Parser]::ParseFile($headlessPath, [ref]$null, [ref]$null)
    $startupNode = $headlessAst.Find({
        param($item)
        $item -is [Management.Automation.Language.IfStatementAst] -and
            $item.Clauses[0].Item1.Extent.Text -like '*Get-Command Show-DATStartupScreen*'
    }, $true)
    if ($null -eq $startupNode) { throw 'Headless startup rendering not found' }
    $startupRendering = [scriptblock]::Create($startupNode.Extent.Text)
    $summaryNode = $headlessAst.Find({
        param($item)
        $item -is [Management.Automation.Language.IfStatementAst] -and
            $item.Clauses[0].Item1.Extent.Text -like '*Get-Command Show-DATBuildSummary*'
    }, $true)
    if ($null -eq $summaryNode) { throw 'Headless summary rendering not found' }
    $summaryRendering = [scriptblock]::Create($summaryNode.Extent.Text)
    Import-Module (Join-Path $repoRoot 'Driver Automation Tool\Modules\DAT.ConsoleUI\DAT.ConsoleUI.psm1') -Force
    $buildTry = $headlessAst.Find({
        param($item)
        $item -is [Management.Automation.Language.TryStatementAst] -and
            @($item.Body.Statements | Where-Object {
                $_ -is [Management.Automation.Language.PipelineAst] -and
                    $_.Extent.Text -eq 'Start-DATModelProcessing @processingParams'
            }).Count -eq 1
    }, $true)
    if ($null -eq $buildTry) { throw 'Headless build lifecycle not found' }
    $buildLifecycle = [scriptblock]::Create($buildTry.Extent.Text)
    function Write-DATLogEntry { param($Value, $Severity, [switch]$UpdateUI) }
    function Start-DATModelProcessing { throw 'Unmocked build' }
    function Get-DATUpgradeRequiredState { throw 'Unmocked upgrade state' }
    function Clear-DATUpgradeRequiredState { throw 'Unmocked upgrade state cleanup' }
    function Set-DATRunState { param($State, $Detail) throw 'Unmocked run state write' }
    function Get-ScheduledTask { [CmdletBinding()] param($TaskPath, $TaskName) throw 'Unmocked task lookup' }
    function Unregister-ScheduledTask { param($TaskPath, $TaskName, [switch]$Confirm) throw 'Unmocked task removal' }
    function Send-DATSummaryReport { param($DriverPackagesCreated, $BiosPackagesCreated, $ModelsProcessed, $Platform, $ExecutionMode) throw 'Unmocked telemetry' }
    function Invoke-DATPackageRetention { param($OEM, $Model, $OS, $Architecture, $PackageType, $RetainCount) throw 'Unmocked retention' }
    function Set-DATRegistryValue { param($Name, $Value, $Type) throw 'Unmocked progress write' }
    function Write-DATOfflineManifestAndScript { param($OfflineRoot, $Packages) throw 'Unmocked offline export' }

    $processingNode = $coreAst.Find({
        param($item)
        $item -is [Management.Automation.Language.FunctionDefinitionAst] -and $item.Name -eq 'Start-DATModelProcessing'
    }, $true)
    $collectorNode = $processingNode.Find({
        param($item)
        $item -is [Management.Automation.Language.IfStatementAst] -and
            $item.Clauses[0].Item1.Extent.Text -eq '$null -ne $ResultCollector'
    }, $true)
    $resultAddNode = $processingNode.Find({
        param($item)
        $item -is [Management.Automation.Language.InvokeMemberExpressionAst] -and
            $item.Expression.Extent.Text -eq '$modelResults' -and $item.Member.Extent.Text -eq 'Add'
    }, $true)
    if ($null -eq $collectorNode -or $null -eq $resultAddNode) { throw 'Per-model result collection not found' }
    $collectorSetup = [scriptblock]::Create($collectorNode.Extent.Text)
    $addModelResult = [scriptblock]::Create($resultAddNode.Extent.Text)
    $bindCollector = [scriptblock]::Create(
        $processingNode.Body.ParamBlock.Extent.Text + "`r`n" + $collectorNode.Extent.Text +
        "`r`n" + '[object]::ReferenceEquals($modelResults, $ResultCollector)'
    )
    $completionNode = $processingNode.Find({
        param($item)
        $item -is [Management.Automation.Language.IfStatementAst] -and
            $item.Clauses[0].Item1.Extent.Text -eq '$completedCount -eq $totalModels'
    }, $true)
    $offlineNode = $processingNode.Find({
        param($item)
        $item -is [Management.Automation.Language.IfStatementAst] -and
            $item.Clauses[0].Item1.Extent.Text -eq '$isOfflineCM' -and
            $item.Extent.Text -like '*Write-DATOfflineManifestAndScript*'
    }, $true)
    if ($null -eq $completionNode -or $null -eq $offlineNode) { throw 'Model completion/export lifecycle not found' }
    $completionTail = [scriptblock]::Create((
        $completionNode.Parent.Statements |
            Where-Object { $_.Extent.StartOffset -ge $offlineNode.Extent.StartOffset -and $_.Extent.EndOffset -le $completionNode.Extent.EndOffset } |
            ForEach-Object { $_.Extent.Text }
    ) -join "`r`n")
}

AfterAll {
    if ($hadRegPath) {
        $global:RegPath = $savedRegPath
    } else {
        Remove-Variable -Name RegPath -Scope Global -ErrorAction SilentlyContinue
    }
}

Describe 'Headless per-model outcome collection' {
    It 'passes configuration and boolean values to the startup dashboard' {
        $config = [pscustomobject]@{
            Models = @(
                [pscustomobject]@{ OEM = 'Dell'; Model = 'Latitude 7450'; OS = 'Windows 10' }
                [pscustomobject]@{ OEM = 'Dell'; Model = 'Latitude 7450'; OS = 'Windows 11' }
            )
            Platform = 'Configuration Manager'; ConfigMgr = [pscustomobject]@{ SiteServer = 'site01' }
            OS = @('Windows 10', 'Windows 11'); Architecture = 'x64'; PackageType = 'Drivers'
            CleanTempOnExit = $false; WimEngine = 'wimlib'; CompressionLevel = 'fast'
            DellBiosLogoAction = 'Preserve'; DownloadOnlyExtractContent = $true
            TeamsNotificationsEnabled = $false; MaintenanceWindowEnabled = $true; DisableRestart = $false
        }
        $packagePath = 'C:\Packages'
        $storagePath = 'C:\Temp'
        Mock Get-Module { [pscustomobject]@{ Version = [version]'1.0' } }
        Mock Show-DATStartupScreen {}
        . $startupRendering
        Should -Invoke Show-DATStartupScreen -Times 1 -Exactly -ParameterFilter {
            $Headless -and $Config.SiteServer -eq 'site01' -and $Config.ModelCount -eq 1 -and
                $Config.OS -eq 'Windows 10, Windows 11' -and
                $Config.WIMEngine -eq 'wimlib' -and $Config.DISMCompress -eq 'fast' -and
                $Config.DellLogoAction -eq 'Preserve' -and $Config.DownloadExtract -eq $true -and
                $Config.CleanOnExit -eq $false -and $Config.TeamsEnabled -eq $false -and
                $Config.MaintenanceEnabled -eq $true -and $Config.DisableRestart -eq $false
        }
    }

    It 'does not present a non-ConfigMgr platform as a site server' {
        $config = [pscustomobject]@{
            Models = @([pscustomobject]@{ OEM = 'Dell' })
            Platform = 'Download Only'; OS = 'Windows 11'; Architecture = 'x64'; PackageType = 'Drivers'
        }
        $packagePath = 'C:\Packages'
        $storagePath = 'C:\Temp'
        Mock Get-Module { [pscustomobject]@{ Version = [version]'1.0' } }
        Mock Show-DATStartupScreen {}
        . $startupRendering
        Should -Invoke Show-DATStartupScreen -Times 1 -Exactly -ParameterFilter {
            $null -eq $Config.SiteServer -and $Config.Platform -eq 'Download Only'
        }
    }

    It 'binds an empty caller-owned collector without copying it' {
        $collector = [System.Collections.Generic.List[object]]::new()
        $same = & $bindCollector -ScriptDirectory 'C:\DAT' -RegPath 'HKLM:\DAT' `
            -RunningMode 'Download Only' -SelectedModels @('Example') -ResultCollector $collector
        $same | Should -BeTrue
    }

    It 'adds the engine outcome to the caller-owned collector' {
        $ResultCollector = [System.Collections.Generic.List[object]]::new()
        . $collectorSetup
        $oem = 'Dell'
        $modelName = 'Example'
        $os = 'Windows 11'
        $arch = 'x64'
        $rowDriverVersion = '1.0'
        $catalogBIOSVersion = '2.0'
        $drvStatus = 'Updated'
        $biosStatus = 'Failed'
        $modelWarning = ''
        . $addModelResult
        $ResultCollector.Count | Should -Be 1
        $ResultCollector[0].DriverStatus | Should -Be 'Updated'
        $ResultCollector[0].BIOSStatus | Should -Be 'Failed'
    }

    It 'retains a private result list when no collector is supplied' {
        $ResultCollector = $null
        . $collectorSetup
        ($modelResults -is [System.Collections.Generic.List[object]]) | Should -BeTrue
        $modelResults.Count | Should -Be 0
    }

    It 'renders the current collector results rather than the overall build status' {
        $modelResults = [System.Collections.Generic.List[object]]::new()
        $modelResults.Add([pscustomobject]@{
            OEM='Dell'; Model='Example'; DriverStatus='Updated'; BIOSStatus='Failed'; Warning=''
        })
        $headlessStopwatch = [Diagnostics.Stopwatch]::StartNew()
        $buildExitCode = 0
        Mock Show-DATBuildSummary {}
        . $summaryRendering
        Should -Invoke Show-DATBuildSummary -Times 1 -Exactly -ParameterFilter {
            $Results.Count -eq 1 -and $Results[0].Outcome -eq 'Failed' -and
                $Results[0].DriverStatus -eq 'Updated' -and $Results[0].BIOSStatus -eq 'Failed'
        }
    }

    It 'does not invent outcomes when no model completed' {
        $modelResults = [System.Collections.Generic.List[object]]::new()
        $headlessStopwatch = [Diagnostics.Stopwatch]::StartNew()
        Mock Show-DATBuildSummary {}
        Mock Write-Host {}
        . $summaryRendering
        Should -Invoke Show-DATBuildSummary -Times 0 -Exactly
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like '*No per-model outcomes were recorded*' }
    }

    It 'returns the recorded outcomes and exit code as an object' {
        $modelResults = [System.Collections.Generic.List[object]]::new()
        $modelResults.Add([pscustomobject]@{
            OEM='Dell'; Model='Example'; DriverStatus='Failed'; BIOSStatus=''; Warning=''
        })
        $headlessStopwatch = [Diagnostics.Stopwatch]::StartNew()
        $buildExitCode = 1
        $PassThru = $true
        $AsJson = $false
        $summary = . $summaryRendering
        $summary.Failed | Should -Be 1
        $summary.Results[0].DriverStatus | Should -Be 'Failed'
        $summary.ExitCode | Should -Be 1
        $buildExitCode | Should -Be 1
    }

    It 'returns valid JSON for an interrupted build with no recorded models' {
        $modelResults = [System.Collections.Generic.List[object]]::new()
        $headlessStopwatch = [Diagnostics.Stopwatch]::StartNew()
        $buildExitCode = 2
        $PassThru = $false
        $AsJson = $true
        $json = . $summaryRendering
        $summary = $json | ConvertFrom-Json
        $summary.TotalModels | Should -Be 0
        @($summary.Results).Count | Should -Be 0
        $summary.ExitCode | Should -Be 2
        $buildExitCode | Should -Be 2
    }

    It 'fails a successful build when requested structured output cannot be rendered' {
        $modelResults = [System.Collections.Generic.List[object]]::new()
        $headlessStopwatch = [Diagnostics.Stopwatch]::StartNew()
        $buildExitCode = 0
        $PassThru = $true
        $AsJson = $false
        Mock Show-DATBuildSummary { throw 'Summary unavailable' }
        Mock Write-Warning {}
        . $summaryRendering
        $buildExitCode | Should -Be 1
        Should -Invoke Write-Warning -Times 1 -Exactly
    }
}

Describe 'Scheduled build configuration round trips' {
    BeforeEach {
        Mock Write-DATLogEntry {}
        $configPath = Join-Path $TestDrive 'BuildConfig.json'
        $exportParams = @{
            ConfigPath = $configPath
            Platform = 'Download Only'
            OS = 'Windows 11'
            Architecture = 'x64'
            Models = @([pscustomobject]@{ OEM = 'Dell'; Model = 'Example' })
        }
    }
    It 'preserves DisableRestart=<Disabled> through export and import' -ForEach @(
        @{ Disabled = $true }
        @{ Disabled = $false }
    ) {
        Export-DATBuildConfig @exportParams -DisableRestart $Disabled
        (Import-DATBuildConfig -ConfigPath $configPath).DisableRestart | Should -BeExactly $Disabled
    }
    It 'defaults omitted DisableRestart to false for older configuration files' {
        Export-DATBuildConfig @exportParams
        $raw = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        $raw.PSObject.Properties.Remove('DisableRestart')
        $raw | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $configPath -Encoding UTF8
        (Import-DATBuildConfig -ConfigPath $configPath).DisableRestart | Should -BeExactly $false
    }
    It 'round trips a configuration filename containing wildcard characters literally' {
        $exportParams.ConfigPath = Join-Path $TestDrive '[BuildConfig].json'
        Export-DATBuildConfig @exportParams -DisableRestart $true
        (Import-DATBuildConfig -ConfigPath $exportParams.ConfigPath).Models[0].Model | Should -Be 'Example'
    }
}

Describe 'Headless build outcomes and post-build actions' {
    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $config = [pscustomobject]@{
            Platform = 'Download Only'
            PackageType = 'Drivers'
            Architecture = 'x64'
            OS = 'Windows 11'
            Models = @([pscustomobject]@{ OEM = 'Dell'; Model = 'Example'; OS = 'Windows 11'; Architecture = 'x64' })
            CleanTempOnExit = $false
            PackageRetention = [pscustomobject]@{ Enabled = $true; RetainCount = 0; DeleteSourceFolderOnRemoval = $false }
            ConfigMgr = $null
        }

        $headlessModels = $config.Models
        $ConfigPath = 'C:\mock\BuildConfig.json'
        $storagePath = 'C:\mock\storage'
        $processingParams = @{}
        $buildExitCode = 0
        Mock Write-DATLogEntry {}
        Mock Start-DATModelProcessing {}
        Mock Get-ItemProperty { [pscustomobject]@{ RunningState = 'Completed' } }
        Mock Get-DATUpgradeRequiredState { $null }
        Mock Clear-DATUpgradeRequiredState {}
        Mock Set-DATRunState {}
        Mock Send-DATSummaryReport {}
        Mock Get-ScheduledTask { $null }
        Mock Unregister-ScheduledTask { throw 'No task should be removed' }
        Mock Invoke-DATPackageRetention {}
        Mock Test-Path { $false }
    }
    It 'reports <State> as success' -ForEach @(
        @{ State = 'Completed' }
        @{ State = 'CompletedNoMatch' }
        @{ State = 'CompletedWithWarnings' }
    ) {
        Mock Get-ItemProperty { [pscustomobject]@{ RunningState = $State } }
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 0
        Should -Invoke Set-DATRunState -Times 1 -Exactly -ParameterFilter { $State -eq 'Completed' }
        Should -Invoke Send-DATSummaryReport -Times 1 -Exactly
    }
    It 'reports warning-only completion without removing existing packages' {
        $config.Platform = 'Configuration Manager'
        Mock Get-ItemProperty { [pscustomobject]@{ RunningState = 'CompletedWithWarnings'; RunningMessage = 'Some models were incomplete' } }
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 0
        Should -Invoke Invoke-DATPackageRetention -Times 0 -Exactly
        Should -Invoke Write-DATLogEntry -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 2 -and $Value -like '*Build completed with warnings: Some models were incomplete*'
        }
        Should -Invoke Write-DATLogEntry -Times 1 -Exactly -ParameterFilter {
            $Value -like '*Build completed with warnings at*'
        }
    }
    It 'rejects non-success state <State> before retention or success reporting' -ForEach @(
        @{ State = 'CompletedWithErrors' }
        @{ State = 'Aborted' }
        @{ State = 'Error' }
        @{ State = 'Running' }
        @{ State = '' }
    ) {
        $config.Platform = 'Configuration Manager'
        Mock Get-ItemProperty { [pscustomobject]@{ RunningState = $State } }
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 1
        Should -Invoke Invoke-DATPackageRetention -Times 0 -Exactly
        Should -Invoke Send-DATSummaryReport -Times 0 -Exactly
        Should -Invoke Set-DATRunState -Times 1 -Exactly -ParameterFilter { $State -eq 'Failed' }
    }
    It 'fails closed when the build outcome cannot be read' {
        Mock Get-ItemProperty { throw 'Registry unavailable' }
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 1
        Should -Invoke Send-DATSummaryReport -Times 0 -Exactly
        Should -Invoke Set-DATRunState -Times 1 -Exactly -ParameterFilter { $State -eq 'Failed' }
    }
    It 'still permits configured retention after a successful build' {
        $config.Platform = 'Configuration Manager'
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 0
        Should -Invoke Invoke-DATPackageRetention -Times 1 -Exactly
    }
    It 'logs an ordinary failure and completes cleanup without rethrowing error output' {
        Mock Start-DATModelProcessing { throw 'Build failed deliberately' }
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 1
        Should -Invoke Write-DATLogEntry -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 3 -and $Value -like '*Build failed deliberately*'
        }
        Should -Invoke Set-DATRunState -Times 1 -Exactly -ParameterFilter { $State -eq 'Failed' }
    }
    It 'preserves upgrade-required exit code 2 and clears the upgrade marker' {
        Mock Start-DATModelProcessing { throw 'DATUpgradeRequired: test upgrade' }
        Mock Get-DATUpgradeRequiredState {
            [pscustomobject]@{ Message = 'Upgrade required'; DownloadUrl = 'https://example.invalid/upgrade' }
        }
        . $buildLifecycle 2>$null
        $buildExitCode | Should -Be 2
        Should -Invoke Clear-DATUpgradeRequiredState -Times 1 -Exactly
        Should -Invoke Write-DATLogEntry -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 3 -and $Value -like '*Upgrade required (HTTP 426)*'
        }
        Should -Invoke Set-DATRunState -Times 1 -Exactly -ParameterFilter { $State -eq 'Failed' }
    }
}

Describe 'Model completion publication' {
    BeforeEach {
        $script:finalState = 'Running'
        $isOfflineCM = $true
        $offlineRoot = 'C:\mock\offline'
        $offlinePackages = [Collections.Generic.List[object]]::new()
        $offlinePackages.Add([pscustomobject]@{ Name = 'Example' })
        $GenerateXmlLogicPackage = $false
        $completedCount = 1
        $totalModels = 1
        $effectivePackageType = 'Drivers'
        $biosNoMatchCount = 0
        Mock Get-ItemProperty { [pscustomobject]@{ RunningState = 'Running' } }
        Mock Write-DATOfflineManifestAndScript { 'C:\mock\offline\manifest.json' }
        Mock Write-DATLogEntry { if ($UpdateUI) { $script:finalState = 'Running' } }
        Mock Set-DATRegistryValue { if ($Name -eq 'RunningState') { $script:finalState = $Value } }
    }
    It 'publishes completion only after the offline export block' {
        $completionNode.Extent.StartOffset | Should -BeGreaterThan $offlineNode.Extent.EndOffset
    }
    It 'leaves a completed offline build completed after progress logging' {
        . $completionTail
        $script:finalState | Should -Be 'Completed'
        Should -Invoke Write-DATOfflineManifestAndScript -Times 1 -Exactly
    }
    It 'does not overwrite an abort requested during post-processing' {
        Mock Get-ItemProperty { [pscustomobject]@{ RunningState = 'Aborted' } }
        . $completionTail
        Should -Invoke Set-DATRegistryValue -Times 0 -Exactly -ParameterFilter { $Name -eq 'RunningState' }
    }
}
