BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $configPath = Join-Path $repoRoot 'Data\DATAPIConfig.json'
    $activeModulePath = Join-Path $repoRoot 'Driver Automation Tool\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psm1'
    $hotfixModulePath = Join-Path $repoRoot 'HotFix\10.1.5\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psm1'
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $activeModule = Get-Content -LiteralPath $activeModulePath -Raw
    $hotfixModule = Get-Content -LiteralPath $hotfixModulePath -Raw
}

Describe 'Public DAT API request mode' {
    It 'does not distribute a shared API secret' {
        $config.PSObject.Properties.Name | Should -Not -Contain 'hmacSecret'
        $config.requestAuthMode | Should -BeExactly 'public'
    }

    It 'does not generate request-signature headers in the active client' {
        $activeModule | Should -Not -Match 'x-dat-signature'
        $activeModule | Should -Not -Match 'x-dat-timestamp'
        $activeModule | Should -Not -Match '\[System\.Security\.Cryptography\.HMACSHA256\]'
    }

    It 'does not generate request-signature headers in the distributed hotfix' {
        $hotfixModule | Should -Not -Match 'x-dat-signature'
        $hotfixModule | Should -Not -Match 'x-dat-timestamp'
        $hotfixModule | Should -Not -Match '\[System\.Security\.Cryptography\.HMACSHA256\]'
    }

    It 'loads its public configuration from the maintained fork' {
        $activeModule | Should -Match 'vartaxe/DriverAutomationTool/.*/DATAPIConfig\.json'
        $hotfixModule | Should -Match 'vartaxe/DriverAutomationTool/.*/DATAPIConfig\.json'
    }

    It 'discards stale shared secrets from cached configuration' {
        $activeModule | Should -Match "PSObject\.Properties\.Remove\('hmacSecret'\)"
        $hotfixModule | Should -Match "PSObject\.Properties\.Remove\('hmacSecret'\)"
    }
}
