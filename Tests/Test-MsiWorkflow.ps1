$ErrorActionPreference = 'Stop'

$workflowPath = Join-Path (Split-Path -Parent $PSScriptRoot) '.github\workflows\build-installer.yml'
$workflow = Get-Content -LiteralPath $workflowPath -Raw
$packagePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'installer\package.json'
$package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json

function Assert-Contains {
    param ([string]$Text, [string]$Expected, [string]$Description)

    if (-not $Text.Contains($Expected)) {
        throw "FAILED: $Description"
    }
    Write-Host "PASS: $Description"
}

Assert-Contains $package.msi.upgradeCode '{177E82F1-8AA7-49F1-8745-49975CDBA4A9}' 'package has a stable MSI upgrade code'
Assert-Contains ($package.msi.properties | ConvertTo-Json -Depth 5) 'ARPHELPLINK' 'package defines ARP help metadata'
Assert-Contains ($package.msi.properties | ConvertTo-Json -Depth 5) 'ARPURLUPDATEINFO' 'package defines ARP update metadata'
Assert-Contains $package.msi.installDialog.packageDescription 'Automates OEM driver' 'package defines a visible description'
Assert-Contains $package.shortcuts[0].description 'graphical launcher' 'shortcut defines a tooltip description'
if ($package.publisher -ne 'Driver Automation Tool') { throw 'FAILED: unexpected publisher' }
$actions = $package.msi.customActions
if (@($actions.PSObject.Properties.Name).Count -ne 1 -or
    @($actions.setProperty).Count -ne 1 -or
    $actions.setProperty[0].propertyName -ne 'ARPINSTALLLOCATION' -or
    $actions.setProperty[0].propertyValue -ne '[INSTALLDIR]' -or
    $actions.setProperty[0].sequence -ne '1100') {
    throw 'FAILED: unexpected MSI custom action'
}
foreach ($entry in @(
    @{ Source = 'installer\DAT-MSI.txt'; Target = '$.installDir\DAT-MSI.txt' }
)) {
    if (@($package.fileSystemEntries | Where-Object { $_.sourcePath -eq $entry.Source -and $_.targetPath -eq $entry.Target }).Count -ne 1 -or
        -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $entry.Source) -PathType Leaf)) {
        throw "FAILED: MSI payload missing $($entry.Source)"
    }
}
if (@($package.shortcuts | Where-Object { $_.location -eq '%PUBLIC%\Desktop' }).Count -ne 1 -or
    @($package.shortcuts | Where-Object { $_.location -eq '%PROGRAMDATA%\Microsoft\Windows\Start Menu\Programs' }).Count -ne 1) {
    throw 'FAILED: expected desktop and Start menu shortcuts'
}
foreach ($shortcut in $package.shortcuts) {
    Assert-Contains $shortcut.arguments 'Join-Path $dir' 'launcher path is resolved before elevation'
    Assert-Contains $shortcut.arguments '-NoShortcut' 'MSI launcher does not rewrite managed shortcuts'
    if ($shortcut.arguments -match '\[[^]]+\]') { throw 'FAILED: shortcut arguments contain an unescaped MSI property reference' }
}

$trigger = [regex]::Match($workflow, '(?ms)^on:\r?\n(?<body>.*?)(?=^permissions:)')
if (-not $trigger.Success) {
    throw 'FAILED: workflow triggers not found'
}
foreach ($path in @('Driver Automation Tool/**', 'installer/**', 'Tests/Test-MsiDefenderScan.ps1', 'Tests/Test-MsiVersion.ps1', 'Tests/Test-MsiWorkflow.ps1', 'Tests/Test-MsiInstallInfo.ps1', 'Tests/Test-MsiUpgradePolicy.ps1', '.github/workflows/build-installer.yml')) {
    Assert-Contains $trigger.Groups['body'].Value "'$path'" "PR includes $path"
}
Assert-Contains $trigger.Groups['body'].Value '  pull_request:' 'pull request trigger exists'
Assert-Contains $workflow "REF_TYPE: `${{ github.event_name == 'pull_request' && 'branch' || github.ref_type }}" `
    'PR merge ref is treated as a branch'
Assert-Contains $workflow 'persist-credentials: false' 'checkout does not persist credentials'
Assert-Contains $workflow 'runs-on: windows-2022' 'MSI build uses the supported Windows Server 2022 image'
Assert-Contains $workflow 'mpdev_self_contained_x64_2.4.0.msi' 'installer uses a pinned Master Packager Dev release'
Assert-Contains $workflow '82dfdc333a67aa1a4a91744d5a154244880f63d5df63d246efd20b1fdf7b2377' 'installer uses a pinned approved SHA-256'
Assert-Contains $workflow 'cdn.masterpackager.com' 'installer download is restricted to the official CDN'
Assert-Contains $workflow 'Get-FileHash -LiteralPath $installerPath -Algorithm SHA256' 'installer download is SHA-256 verified'
Assert-Contains $workflow 'System32\msiexec.exe' 'verified MSI is installed with Windows Installer'
Assert-Contains $workflow 'OpenDatabase' 'workflow opens the verified MSI database'
Assert-Contains $workflow "'ProductCode', 'ProductVersion'" 'workflow derives both ProductCode and ProductVersion from MSI properties'
Assert-Contains $workflow "'ProductInfo', 'GetProperty'" 'workflow resolves installed product information through Windows Installer'
Assert-Contains $workflow "@(`$productCode, 'VersionString')" 'workflow confirms the installed ProductVersion via Windows Installer VersionString'
Assert-Contains $workflow 'Get-MpdevComponentGuid -MsiPath $installerPath' 'workflow reads the component from the verified MSI'
Assert-Contains $workflow 'SELECT `File`, `Component_`, `FileName` FROM `File`' 'workflow examines MSI File rows'
Assert-Contains $workflow '$fileRows.Count -ne 1' 'workflow rejects missing or ambiguous mpdev File rows'
Assert-Contains $workflow 'FROM ``Component``' 'workflow examines MSI Component metadata'
Assert-Contains $workflow '$keyPath -cne $fileRows[0].File' 'workflow requires mpdev.exe to be the component key path'
Assert-Contains $workflow '($attributes -band 4) -ne 0' 'workflow rejects registry component key paths'
Assert-Contains $workflow "'ComponentPath', 'GetProperty', `$null, `$installer, @(`$productCode, `$mpdevComponentGuid)" 'workflow resolves the MSI component for the installed product'
Assert-Contains $workflow "[IO.Path]::GetFileName([string]`$mpdevPath) -ine 'mpdev.exe'" 'workflow requires the installed component path to identify mpdev.exe'
Assert-Contains $workflow 'Test-Path -LiteralPath $mpdevPath -PathType Leaf' 'workflow requires the resolved executable to exist'
Assert-Contains $workflow 'Split-Path -Parent $mpdevPath | Out-File -FilePath $env:GITHUB_PATH -Encoding utf8 -Append' 'workflow adds only the resolved executable directory to GITHUB_PATH'
if ($workflow.IndexOf('Get-MpdevComponentGuid -MsiPath $installerPath') -le $workflow.IndexOf('if ($actualHash -ne $expectedHash)')) {
    throw 'FAILED: component metadata must be read only after MSI hash verification'
}
if ($workflow -match 'Get-Command\s+mpdev|LOCALAPPDATA|Get-ChildItem\s+-Path\s+\$env:ProgramFiles' ) {
    throw 'FAILED: workflow must not use ambient mpdev lookup or broad filesystem fallback'
}
Assert-Contains $workflow 'Verify release tag is in master' 'tag releases require ancestry in master'
Assert-Contains $workflow '+refs/heads/master:refs/remotes/origin/master' 'fetch updates the trusted branch reference'
Assert-Contains $workflow 'git merge-base --is-ancestor $env:GITHUB_SHA origin/master' 'tag target is checked against master'
Assert-Contains $workflow 'Scan upgrade fixture with Microsoft Defender' 'upgrade fixture is scanned before installation'
Assert-Contains $workflow 'Scan same-version fixture with Microsoft Defender' 'same-version fixture is scanned before installation'
$policyPosition = $workflow.IndexOf('.\installer\Set-MsiUpgradePolicy.ps1')
if ($policyPosition -lt 0 -or $policyPosition -ge $workflow.IndexOf('      - name: Scan MSI with Microsoft Defender') -or
    -not $workflow.Contains('.\Tests\Test-MsiUpgradePolicy.ps1 -MsiPath')) {
    throw 'FAILED: MSI policy must be checked and applied before scanning'
}
if ($workflow -match 'signpath|virustotal') { throw 'FAILED: workflow must not submit package contents to third parties' }
Assert-Contains $workflow 'sha256sum DriverAutomationTool.msi' 'release checksum names the published file'
Assert-Contains $workflow 'DAT_ALLOW_UNSIGNED_RELEASE' 'unsigned publication requires explicit opt-in'
Assert-Contains $workflow 'flags=(--draft)' 'unsigned release is always created as a draft'

$smokeStep = @'
      - name: Smoke test MSI lifecycle
        if: ${{ github.event_name == 'pull_request' }}
        shell: powershell
        run: .\installer\Test-MsiInstall.ps1
'@
if (-not $workflow.Replace("`r`n", "`n").Contains($smokeStep.Replace("`r`n", "`n"))) {
    throw 'FAILED: MSI smoke test must run only for pull requests'
}
$smoke = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'installer\Test-MsiInstall.ps1') -Raw
foreach ($required in @(
    '$env:GITHUB_ACTIONS -ne ''true''',
    '$env:GITHUB_EVENT_NAME -ne ''pull_request''',
    '$env:RUNNER_ENVIRONMENT -ne ''github-hosted''',
    'Refusing to overwrite an existing installation directory',
    'Get-MsiProductState -ProductCode $upgradeProductCode',
    'Get-MsiProductState -ProductCode $currentProductCode',
    'Get-MsiProductState -ProductCode $sameProductCode',
    'Choose a different path that does not already exist',
    "Test-OccupiedInstallDirectory -Directory `$similarInstallPath -Name 'similar-product-location' -WithFile -CustomPath",
    'New-MsiRollbackFixture',
    '$link.Arguments -cne $shortcutDefinitions[$index].arguments',
    'RemoveExistingProducts',
    'DAT_TEST_FAIL',
    'Get-InstalledFileHashes',
    'dat-msi-downgrade.log',
    'dat-msi-locked-upgrade.log',
    "Invoke-MsiExec -Operation 'MSI upgrade'",
    "Invoke-MsiExec -Operation 'MSI repair'",
    "ARP uninstall entry",
    "InvokeMember('ProductState', 'GetProperty'",
    "'/i',",
    "'/x', `$currentProductCode",
    "'/qn', '/norestart'",
    'Start-DriverAutomationTool.ps1',
    'Modules\DriverAutomationToolCore\DriverAutomationToolCore.psd1',
    'UI\MainApplication.ps1',
    'if ($installAttempted -and -not $uninstallVerified)',
    "Invoke-MsiExec -Operation 'MSI cleanup'",
    '[int[]]$AcceptedExitCodes = @(0)',
    '-AcceptedExitCodes @(0, 3010)'
)) {
    Assert-Contains $smoke $required "smoke test contains $required"
}
if ([regex]::Matches($smoke, '-AcceptedExitCodes').Count -ne 1) {
    throw 'FAILED: 3010 accepted-exit override must appear only on the narrow cleanup call'
}
Write-Host 'PASS: MSI smoke test is PR-only and has preflight and cleanup guards'

$tokens = $null
$parseErrors = $null
$smokeAst = [System.Management.Automation.Language.Parser]::ParseInput($smoke, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw 'FAILED: MSI smoke test does not parse' }
$probe = $smokeAst.Find({
    param ($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Test-OccupiedInstallDirectory'
}, $true)
if ($null -eq $probe) { throw 'FAILED: occupied-directory probe not found' }

$invokeProbe = $smokeAst.Find({
    param ($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Invoke-MsiExec'
}, $true)
if ($null -eq $invokeProbe) { throw 'FAILED: MSI exec helper not found' }
& {
    param ($definition)
    $exitCode = 3010
    function Start-Process {
        param ($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
        return [pscustomobject]@{ ExitCode = $exitCode }
    }
    . ([scriptblock]::Create($definition))
    $defaultFailure = $null
    try {
        Invoke-MsiExec -Operation 'regression' -Arguments @('/x', '{TEST-PRODUCT}', '/qn', '/norestart')
    } catch {
        $defaultFailure = $_
    }
    if ($null -eq $defaultFailure) { throw 'FAILED: msiexec helper must reject 3010 by default' }
    Invoke-MsiExec -Operation 'cleanup regression' `
        -Arguments @('/x', '{TEST-PRODUCT}', '/qn', '/norestart') `
        -AcceptedExitCodes @(0, 3010)
    $exitCode = 1603
    $unexpectedFailure = $null
    try {
        Invoke-MsiExec -Operation 'cleanup regression' `
            -Arguments @('/x', '{TEST-PRODUCT}', '/qn', '/norestart') `
            -AcceptedExitCodes @(0, 3010)
    } catch {
        $unexpectedFailure = $_
    }
    if ($null -eq $unexpectedFailure) { throw 'FAILED: msiexec cleanup override must still reject exit 1603' }
} $invokeProbe.Extent.Text
Write-Host 'PASS: msiexec 3010 is accepted only by the cleanup override'

$originalRunnerTemp = $env:RUNNER_TEMP
if (-not $env:RUNNER_TEMP) { $env:RUNNER_TEMP = $env:TEMP }
try {
    foreach ($case in @(
        @{ ExitCode = 0; Removed = $true; CleanupFails = $false }
        @{ ExitCode = 3010; Removed = $true; CleanupFails = $false }
        @{ ExitCode = 3010; Removed = $false; CleanupFails = $true }
        @{ ExitCode = 1603; Removed = $true; CleanupFails = $true }
    )) {
        & {
            param ($definition, $case)
            $WarningPreference = 'SilentlyContinue'
            $state = @{ Registered = $false; Events = [System.Collections.ArrayList]::new() }
            $currentProductCode = '{TEST-PRODUCT}'
            $packages = @([pscustomobject]@{ FullName = 'fixture.msi' })
            function New-Item { param ($Path, $ItemType, $ErrorAction) }
            function Get-MsiProductState {
                param ($ProductCode)
                if ($state.Registered) { return 5 }
                return -1
            }
            function Start-Process {
                param ($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
                if ($ArgumentList[0] -eq '/i') {
                    $state.Registered = $true
                    return [pscustomobject]@{ ExitCode = 0 }
                }
                [void]$state.Events.Add('uninstall')
                if ($case.Removed) { $state.Registered = $false }
                return [pscustomobject]@{ ExitCode = $case.ExitCode }
            }
            function Get-ChildItem { param ($LiteralPath, [switch]$Force) }
            function Test-Path { param ($LiteralPath, $PathType) return $true }
            function Remove-Item {
                param ($LiteralPath, [switch]$Force)
                [void]$state.Events.Add('resource')
            }
            . ([scriptblock]::Create($definition))
            $message = $null
            try {
                Test-OccupiedInstallDirectory -Directory (Join-Path $env:RUNNER_TEMP 'dat-probe') -Name 'regression'
            } catch {
                $message = $_.Exception.Message
            }
            if ($case.CleanupFails) {
                if ($message -notlike 'Occupied-directory cleanup failed:*') {
                    throw "FAILED: uninstall exit $($case.ExitCode) did not report cleanup failure: $message"
                }
            } elseif ($message -ne 'An unmanaged regression directory was not safely rejected.') {
                throw "FAILED: original probe failure was not preserved: $message"
            }
            if ($state.Events.Count -lt 2 -or $state.Events[0] -ne 'uninstall' -or
                $state.Events[1] -ne 'resource') {
                throw 'FAILED: product cleanup must precede test-resource cleanup'
            }
        } $probe.Extent.Text $case
    }
} finally {
    $env:RUNNER_TEMP = $originalRunnerTemp
}
Write-Host 'PASS: occupied-directory probes clean unexpected products and preserve failures'

$eventGuard = "(github.event_name == 'push' || github.event_name == 'workflow_dispatch')"
$release = [regex]::Match($workflow, '(?ms)^  release:\r?\n(?<body>.*)$')
if (-not $release.Success) {
    throw 'FAILED: release job not found'
}
Assert-Contains $release.Groups['body'].Value `
    ('if: ${{ ' + $eventGuard + " && github.ref_type == 'tag' }}") `
    'release requires a push or manual dispatch on a tag'
Assert-Contains $workflow 'name: Upload unsigned MSI' 'unsigned MSI artifact is available'
Write-Host 'MSI workflow guard regression harness completed successfully.'
