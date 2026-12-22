$ErrorActionPreference = 'Stop'

$workflowPath = Join-Path (Split-Path -Parent $PSScriptRoot) '.github\workflows\build-installer.yml'
$workflow = Get-Content -LiteralPath $workflowPath -Raw

function Assert-Contains {
    param ([string]$Text, [string]$Expected, [string]$Description)

    if (-not $Text.Contains($Expected)) {
        throw "FAILED: $Description"
    }
    Write-Host "PASS: $Description"
}

$trigger = [regex]::Match($workflow, '(?ms)^on:\r?\n(?<body>.*?)(?=^permissions:)')
if (-not $trigger.Success) {
    throw 'FAILED: workflow triggers not found'
}
foreach ($path in @('Driver Automation Tool/**', 'installer/**', 'Tests/Test-MsiVersion.ps1', 'Tests/Test-MsiWorkflow.ps1', '.github/workflows/build-installer.yml')) {
    Assert-Contains $trigger.Groups['body'].Value "'$path'" "PR includes $path"
}
Assert-Contains $trigger.Groups['body'].Value '  pull_request:' 'pull request trigger exists'
Assert-Contains $workflow "REF_TYPE: `${{ github.event_name == 'pull_request' && 'branch' || github.ref_type }}" `
    'PR merge ref is treated as a branch'
Assert-Contains $workflow 'persist-credentials: false' 'checkout does not persist credentials'

$eventGuard = "(github.event_name == 'push' || github.event_name == 'workflow_dispatch')"
$stepConditions = @{
    'Scan MSI with VirusTotal' = "github.event_name == 'push' || github.event_name == 'workflow_dispatch'"
    'Sign MSI with SignPath' = "$eventGuard && vars.SIGNPATH_ORGANIZATION_ID != ''"
    'Upload signed MSI' = "$eventGuard && vars.SIGNPATH_ORGANIZATION_ID != ''"
}
foreach ($name in $stepConditions.Keys) {
    $pattern = '(?m)^      - name: ' + [regex]::Escape($name) + '\r?\n        if: \$\{\{ (?<condition>.*?) \}\}\r?$'
    $match = [regex]::Match($workflow, $pattern)
    if (-not $match.Success -or $match.Groups['condition'].Value -cne $stepConditions[$name]) {
        throw "FAILED: $name must have the expected non-PR event guard"
    }
    Write-Host "PASS: $name has the non-PR event guard"
}

$release = [regex]::Match($workflow, '(?ms)^  release:\r?\n(?<body>.*)$')
if (-not $release.Success) {
    throw 'FAILED: release job not found'
}
Assert-Contains $release.Groups['body'].Value `
    ('if: ${{ ' + $eventGuard + " && github.ref_type == 'tag' }}") `
    'release requires a push or manual dispatch on a tag'
Assert-Contains $workflow 'name: Upload unsigned MSI' 'unsigned MSI artifact is available'
Write-Host 'MSI workflow guard regression harness completed successfully.'
