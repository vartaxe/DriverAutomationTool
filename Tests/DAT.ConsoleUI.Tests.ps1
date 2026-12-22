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
            if(-not [string]::IsNullOrEmpty($plain)){ $plain.Length | Should -BeLessOrEqual 82 }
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
}
