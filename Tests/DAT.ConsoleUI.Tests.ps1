#Requires -Version 5.1

BeforeAll {
    $ModulePath = Join-Path $PSScriptRoot '..\Driver Automation Tool\Modules\DAT.ConsoleUI\DAT.ConsoleUI.psm1'
    Import-Module $ModulePath -Force
    function Remove-AnsiCodes {
        param([string]$Text)
        return ($Text -replace "$([char]27)\[[0-9;]*m", '')
    }
    $SampleConfig = @{
        Version='10.5.9'; RegistryPath='HKLM:\SOFTWARE\DriverAutomationTool'; SiteServer='(not configured)'
        TempStorage=$env:TEMP; PkgStorage=$env:TEMP; Telemetry='Not opted in'; SelectedOEMs='HP, Dell'
        OS='Windows 11'; Architecture='x64'; Platform='WIM Package Only'; PackageType='BIOS'
    }
    $launcherPath = Join-Path $PSScriptRoot '..\Driver Automation Tool\Start-DriverAutomationTool.ps1'
    $launcherAst = [Management.Automation.Language.Parser]::ParseFile($launcherPath, [ref]$null, [ref]$null)
    $mapper = $launcherAst.Find({
        param($item)
        $item -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $item.Name -eq 'ConvertTo-DATLauncherDashboardConfig'
    }, $true)
    if ($null -eq $mapper) { throw 'Launcher dashboard mapper not found' }
    . ([scriptblock]::Create($mapper.Extent.Text))
    $banner = $launcherAst.Find({
        param($item)
        $item -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $item.Name -eq 'Write-DATLaunchBanner'
    }, $true)
    if ($null -eq $banner) { throw 'Launcher banner not found' }
    $launcherDirectory = (Split-Path -Parent $launcherPath).Replace("'", "''")
    . ([scriptblock]::Create($banner.Extent.Text.Replace('$PSScriptRoot', "'$launcherDirectory'")))
}

Describe 'DAT.ConsoleUI compatibility' {
    It 'exports the public console functions' {
        $module = Get-Module DAT.ConsoleUI
        @('Set-DATLogPath','Show-DATStartupScreen','Write-DATStep','Write-DATLog','Write-DATProgress','Show-DATBuildSummary') |
            ForEach-Object { $module.ExportedFunctions.Keys | Should -Contain $_ }
    }
    It 'has no PS7-only syntax and a UTF-8 BOM' {
        $raw = Get-Content -LiteralPath $ModulePath -Raw -Encoding UTF8
        $raw | Should -Not -Match '\[Math\]::Clamp'
        $raw | Should -Not -Match '\?\?'
        $raw | Should -Not -Match '\?\.'
        $tokens=$null;$errors=$null
        [System.Management.Automation.Language.Parser]::ParseFile($ModulePath,[ref]$tokens,[ref]$errors) | Out-Null
        $errors | Should -BeNullOrEmpty
        $bytes=[System.IO.File]::ReadAllBytes($ModulePath)
        $bytes[0,1,2] | Should -Be @(0xEF,0xBB,0xBF)
    }
}

Describe 'Launcher dashboard settings' {
    It 'maps saved values without including credentials or inventing defaults' {
        $saved = [pscustomobject]@{
            TempStoragePath = 'C:\DAT\Temp'; SelectedOEMs = 'Dell,HP'; OS = 'Windows 11'
            IntuneChunkSizeMB = 8; BinaryDiffReplication = 0; CleanTempOnExit = 1
            DellBiosLogoAction = 'Preserve'; DownloadOnlyExtractContent = 0
            TeamsNotificationsEnabled = 1; MaintenanceWindowEnabled = 0
            ProxyPassword = 'do-not-display'; UnrelatedSetting = 'do-not-display'
        }
        $result = ConvertTo-DATLauncherDashboardConfig -SavedConfig $saved -Version '1.0'
        $result.TempStorage | Should -BeExactly 'C:\DAT\Temp'
        $result.SelectedOEMs | Should -BeExactly 'Dell,HP'
        $result.ChunkSize | Should -Be 8
        $result.BinaryDiff | Should -BeFalse
        $result.CleanOnExit | Should -BeTrue
        $result.DellLogoAction | Should -BeExactly 'Preserve'
        $result.DownloadExtract | Should -BeFalse
        $result.TeamsEnabled | Should -BeTrue
        $result.MaintenanceEnabled | Should -BeFalse
        $result.ContainsKey('WIMEngine') | Should -BeFalse
        ($result.Values -join ',') | Should -Not -Match 'do-not-display'
    }

    It 'keeps absent and invalid saved values unavailable' {
        $empty = ConvertTo-DATLauncherDashboardConfig -SavedConfig $null -Version '1.0'
        $empty.ContainsKey('TempStorage') | Should -BeFalse
        $invalid = ConvertTo-DATLauncherDashboardConfig -SavedConfig ([pscustomobject]@{
            BinaryDiffReplication = 3; CleanTempOnExit = $null
        }) -Version '1.0'
        $invalid.ContainsKey('BinaryDiff') | Should -BeFalse
        $invalid.ContainsKey('CleanOnExit') | Should -BeFalse
    }

    It 'passes saved settings to the launcher dashboard without network checks' {
        Mock Test-Path { $true }
        Mock Import-Module {}
        Mock Import-PowerShellDataFile { @{ ModuleVersion = '1.0' } }
        Mock Get-ItemProperty { [pscustomobject]@{ SelectedOEMs='Dell'; TempStoragePath='C:\DAT\Temp' } }
        Mock Show-DATStartupScreen {}
        Mock Write-Host {}
        Write-DATLaunchBanner
        Should -Invoke Show-DATStartupScreen -Times 1 -Exactly -ParameterFilter {
            $SkipNetworkCheck -and $Config.SelectedOEMs -eq 'Dell' -and
                $Config.TempStorage -eq 'C:\DAT\Temp' -and $Config.Version -eq '1.0'
        }
    }
}

Describe 'DAT.ConsoleUI rendering' {
    It 'keeps startup and summary lines inside the 82-column frame' {
        InModuleScope DAT.ConsoleUI { $Script:UseAnsi = $true }
        $startup=@(Show-DATStartupScreen -Config $SampleConfig -Headless 6>&1)
        $summary=@(Show-DATBuildSummary -Results @(
            [pscustomobject]@{Model='HP EliteBook 840 G11';Type='BIOS';Status='Built'},
            [pscustomobject]@{Model='Dell Latitude 7450';Type='Drivers';Status='Failed'}
        ) -TotalDuration ([TimeSpan]::FromSeconds(12)))
        foreach($line in @($startup+$summary)){
            $plain=Remove-AnsiCodes ([string]$line)
            if(-not [string]::IsNullOrEmpty($plain)){ $plain.Length | Should -Be 82 }
        }
    }
    It 'clamps progress and writes CMTrace entries' {
        {Write-DATProgress -Activity 'Underflow' -PercentComplete -15} | Should -Not -Throw
        {Write-DATProgress -Activity 'Overflow' -PercentComplete 145 -Complete} | Should -Not -Throw
        $testLog=Join-Path $TestDrive 'DAT.log'
        Set-DATLogPath -Path $testLog
        Write-DATLog -Message 'Test warning' -Level Warn
        Test-Path -LiteralPath $testLog | Should -BeTrue
        Get-Content -LiteralPath $testLog -Raw | Should -Match 'type="2"'
    }

    It 'aligns both console modes and skips optional network checks' {
        InModuleScope DAT.ConsoleUI {
            Mock Test-DATOEMReachability { @{} }
            $config = @{
                Version = '10.5.9'
                TempStorage = $env:TEMP
                PkgStorage = ('x' * 70)
                ModelCount = 0
                CleanOnExit = $false
                TeamsEnabled = $true
            }

            $linesByMode = @()
            $savedAnsi = $Script:UseAnsi
            $savedTheme = $Script:DATTheme
            try {
                $escape = [char]27
                $Script:DATTheme = @{
                    Border="$escape[36m"; Reset="$escape[0m"; Cyan="$escape[36m"; Bold="$escape[1m"
                    Amber="$escape[33m"; Green="$escape[32m"; Red="$escape[31m"
                    Label="$escape[37m"; Val="$escape[37m"
                }
                foreach ($mode in @($true, $false)) {
                    $Script:UseAnsi = $mode
                    $raw = @(Show-DATStartupScreen -Config $config -Headless 6>&1)
                    if ($mode) { ($raw -join "`n") | Should -Match "$escape\[" }
                    else { ($raw -join "`n") | Should -Not -Match "$escape\[" }
                    $lines = @($raw | ForEach-Object { [string]$_ -replace "$escape\[[0-9;]*m", '' })
                    $linesByMode += ,$lines
                    foreach ($line in $lines) {
                        if ($line) { $line.Length | Should -Be 82 }
                    }
                    @($lines | Where-Object { $_ -match '^  │  [●○◌] ' }).Count | Should -Be 26
                    ($lines -join "`n") | Should -Match '○ CleanOnExit\s+False'
                    ($lines -join "`n") | Should -Match '● TeamsEnabled\s+True'
                    ($lines -join "`n") | Should -Match '● ModelCount\s+0'
                    ($lines -join "`n") | Should -Match '◌ WIMEngine\s+\(unavailable\)'
                    ($lines -join "`n") | Should -Match ('x{50}…')
                }
                ($linesByMode[0] -join "`n") | Should -BeExactly ($linesByMode[1] -join "`n")
                $skipped = @(Show-DATStartupScreen -Config @{ SelectedOEMs='Dell' } -SkipNetworkCheck 6>&1)
                ($skipped -join "`n") | Should -Match 'Network: ○ Not checked'
                ($skipped -join "`n") | Should -Match 'Storage: ⚠ Unavailable'
                $Script:UseAnsi = $false
                $hpLines = @(Show-DATStartupScreen -Config @{ SelectedOEMs='HP' } 6>&1)
                foreach ($line in $hpLines) {
                    $plain = [string]$line
                    if ($plain) { $plain.Length | Should -Be 82 }
                }
                Should -Invoke Test-DATOEMReachability -Times 3 -Exactly
            } finally {
                $Script:UseAnsi = $savedAnsi
                $Script:DATTheme = $savedTheme
            }
        }
    }
    It 'returns a stable summary object and JSON' {
        $results=@(
            [pscustomobject]@{Model='Built model';Type='BIOS';Status='Built'},
            [pscustomobject]@{Model='Skipped model';Type='Drivers';Status='Skipped'},
            [pscustomobject]@{Model='Failed model';Type='BIOS';Status='Failed'}
        )
        $summary=Show-DATBuildSummary -Results $results -TotalDuration ([TimeSpan]::FromSeconds(30)) -PassThru 6>$null
        $summary.Built | Should -Be 1
        $summary.Skipped | Should -Be 1
        $summary.Failed | Should -Be 1
        $json=Show-DATBuildSummary -Results $results -TotalDuration ([TimeSpan]::FromSeconds(30)) -AsJson 6>$null
        $parsed=$json|ConvertFrom-Json
        $parsed.TotalModels | Should -Be 3
    }

    It 'classifies recorded driver and BIOS outcomes without inventing success' -ForEach @(
        @{ Driver = 'Updated'; BIOS = 'Failed'; Warning = ''; Expected = 'Failed' }
        @{ Driver = 'Current'; BIOS = 'N/A'; Warning = ''; Expected = 'Up-to-date' }
        @{ Driver = 'Partial'; BIOS = 'Current'; Warning = ''; Expected = 'Warning' }
        @{ Driver = 'Updated'; BIOS = ''; Warning = 'Approval pending'; Expected = 'Warning' }
        @{ Driver = 'Retained'; BIOS = ''; Warning = ''; Expected = 'Other' }
        @{ Driver = ''; BIOS = 'No update'; Warning = ''; Expected = 'Other' }
        @{ Driver = 'Updated'; BIOS = 'Unknown'; Warning = ''; Expected = 'Other' }
        @{ Driver = ''; BIOS = ''; Warning = ''; Expected = 'Other' }
    ) {
        $rows = @(ConvertTo-DATBuildSummaryResults -Results @(
            [pscustomobject]@{ OEM = 'Dell'; Model = 'Example'; DriverStatus = $Driver; BIOSStatus = $BIOS; Warning = $Warning }
        ))
        $rows.Count | Should -Be 1
        $rows[0].Outcome | Should -Be $Expected
        $rows[0].DriverStatus | Should -Be $Driver
        $rows[0].BIOSStatus | Should -Be $BIOS
    }

    It 'counts mixed, warning and unclassified outcomes separately' {
        $rows = @(ConvertTo-DATBuildSummaryResults -Results @(
            [pscustomobject]@{ OEM='Dell'; Model='Mixed'; DriverStatus='Updated'; BIOSStatus='Failed'; Warning='' }
            [pscustomobject]@{ OEM='HP'; Model='Warning'; DriverStatus='Incomplete'; BIOSStatus=''; Warning='' }
            [pscustomobject]@{ OEM='Dell'; Model='Retained'; DriverStatus='Retained'; BIOSStatus=''; Warning='' }
        ))
        $summary = Show-DATBuildSummary -Results $rows -TotalDuration ([TimeSpan]::Zero) -PassThru
        $summary.Built | Should -Be 0
        $summary.Failed | Should -Be 1
        $summary.Warnings | Should -Be 1
        $summary.Other | Should -Be 1
        ($summary | ConvertTo-Json -Depth 5 | ConvertFrom-Json).Results[0].BIOSStatus | Should -Be 'Failed'
    }

    It 'truncates a long status to fit the summary frame' {
        $lines = @(Show-DATBuildSummary -Results @(
            [pscustomobject]@{ Model='Example'; Type='Drivers'; Status=('x' * 100) }
        ) -TotalDuration ([TimeSpan]::Zero) 6>&1)
        foreach ($line in $lines) {
            (Remove-AnsiCodes ([string]$line)).Length | Should -Be 82
        }
    }
}
