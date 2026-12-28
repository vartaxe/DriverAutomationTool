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
    @{ Source = 'installer\Start-DATShortcut.ps1'; Target = '$.installDir\Start-DATShortcut.ps1' }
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
    Assert-Contains $shortcut.arguments '-File ".\Start-DATShortcut.ps1"' 'shortcut launches the MSI elevation helper'
    if ($shortcut.arguments.Length -gt 255) { throw 'FAILED: shortcut arguments exceed the MSI schema limit' }
    if ($shortcut.arguments -match '\[[^]]+\]') { throw 'FAILED: shortcut arguments contain an unescaped MSI property reference' }
}

$shortcutStart = @{}
function Start-Process {
    param ($FilePath, $Verb, $WorkingDirectory, $ArgumentList)
    $shortcutStart.FilePath = $FilePath
    $shortcutStart.Verb = $Verb
    $shortcutStart.WorkingDirectory = $WorkingDirectory
    $shortcutStart.ArgumentList = $ArgumentList
}
$helper = Join-Path (Split-Path -Parent $PSScriptRoot) 'installer\Start-DATShortcut.ps1'
& $helper
$helperDirectory = Split-Path -Parent $helper
if ($shortcutStart.FilePath -ne (Join-Path $PSHOME 'powershell.exe') -or
    $shortcutStart.Verb -ne 'RunAs' -or
    $shortcutStart.WorkingDirectory -ne $helperDirectory -or
    $shortcutStart.ArgumentList -ne ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -NoShortcut' -f (Join-Path $helperDirectory 'Start-DriverAutomationTool.ps1'))) {
    throw 'FAILED: shortcut elevation helper has unexpected launch parameters'
}
Remove-Item Function:\Start-Process

$trigger = [regex]::Match($workflow, '(?ms)^on:\r?\n(?<body>.*?)(?=^permissions:)')
if (-not $trigger.Success) {
    throw 'FAILED: workflow triggers not found'
}
foreach ($path in @('Driver Automation Tool/**', 'installer/**', 'Tests/Test-MsiDefenderScan.ps1', 'Tests/Test-MsiVersion.ps1', 'Tests/Test-MsiWorkflow.ps1', 'Tests/Test-MsiInstallInfo.ps1', 'Tests/Test-MsiUpgradePolicy.ps1', 'Tests/Test-ReleaseTag.ps1', '.github/workflows/build-installer.yml')) {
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
Assert-Contains $workflow 'installer/Assert-ReleaseTag.ps1' 'release verifies the current tag target'
Assert-Contains $workflow '.\Tests\Test-ReleaseTag.ps1' 'tag verification regression tests run'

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
    'Remove-MsiProductIfPresent -ProductCode $currentProductCode',
    'if ($cleanup.ExitCode -notin @(0, 3010))',
    'Remove-MsiProducts -ProductCodes @($upgradeProductCode, $currentProductCode, $sameProductCode)'
)) {
    Assert-Contains $smoke $required "smoke test contains $required"
}
Write-Host 'PASS: MSI smoke test is PR-only and has preflight and cleanup guards'

$tokens = $null
$parseErrors = $null
$smokeAst = [System.Management.Automation.Language.Parser]::ParseInput($smoke, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'FAILED: MSI smoke test has PowerShell parse errors' }
$cleanupFunctionAsts = $smokeAst.FindAll({
    param ($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -in @('Remove-MsiProductIfPresent', 'Remove-MsiProducts', 'Test-OccupiedInstallDirectory')
}, $true)
if ($cleanupFunctionAsts.Count -ne 3) { throw 'FAILED: MSI failure-cleanup functions not found' }
$cleanupFunctionCode = ($cleanupFunctionAsts | ForEach-Object { $_.Extent.Text }) -join "`n"

function Test-MsiFailureCleanup {
    param ([string]$FunctionCode)

    $currentProductCode = 'probe'
    $packages = @([pscustomobject]@{ FullName = 'fixture.msi' })
    $installDirectory = 'C:\fixture'
    $installed = @{ probe = $false; absent = $false; reboot = $true; stuck = $true; failure = $true; later = $true }
    $exitCodes = @{ probe = 3010; reboot = 3010; stuck = 3010; failure = 1603; later = 0 }
    $events = [System.Collections.Generic.List[string]]::new()

    function Get-MsiProductState {
        param ($ProductCode)
        $events.Add("state:$ProductCode")
        if ($installed[$ProductCode]) { return 5 }
        return -1
    }
    function Start-Process {
        param ($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
        if ($ArgumentList[0] -eq '/i') {
            $installed.probe = $true
            $events.Add('install:probe')
            return [pscustomobject]@{ ExitCode = 0 }
        }
        $productCode = $ArgumentList[1]
        $events.Add("uninstall:$productCode")
        $exitCode = $exitCodes[$productCode]
        if ($exitCode -in @(0, 3010) -and $productCode -ne 'stuck') { $installed[$productCode] = $false }
        return [pscustomobject]@{ ExitCode = $exitCode }
    }
    function New-Item {
        param ($Path, $ItemType, $ErrorAction)
        $events.Add("create:$Path")
    }
    function Get-ChildItem {
        param ($LiteralPath, [switch]$Force)
        return @()
    }
    function Get-Content {
        param ($LiteralPath, $Raw)
        return 'unexpected successful installation'
    }
    function Test-Path {
        param ($LiteralPath, $PathType)
        return $PathType -eq 'Container'
    }
    function Remove-Item {
        param ($LiteralPath, [switch]$Force)
        $events.Add("remove:$LiteralPath")
    }

    Invoke-Expression $FunctionCode
    $previousRunnerTemp = $env:RUNNER_TEMP
    try {
        $env:RUNNER_TEMP = $env:TEMP
        $failed = $false
        try {
            Test-OccupiedInstallDirectory -Directory $installDirectory -Name 'unit'
        } catch {
            if ($_.Exception.Message -ne 'An unmanaged unit directory was not safely rejected.') { throw }
            $failed = $true
        }
        if (-not $failed -or $installed.probe -or
            $events.IndexOf('uninstall:probe') -lt 0 -or
            $events.IndexOf('remove:C:\fixture') -le $events.IndexOf('uninstall:probe')) {
            throw "FAILED: occupied-directory failure cleanup ordering: $($events -join ', ')"
        }

        Remove-MsiProductIfPresent -ProductCode 'absent' -Operation 'test cleanup'
        Remove-MsiProductIfPresent -ProductCode 'reboot' -Operation 'test cleanup'
        $stateCheckFailed = $false
        try {
            Remove-MsiProductIfPresent -ProductCode 'stuck' -Operation 'test cleanup'
        } catch {
            if ($_.Exception.Message -notlike '*did not remove MSI product stuck*') { throw }
            $stateCheckFailed = $true
        }
        $cleanupFailed = $false
        try {
            Remove-MsiProducts -ProductCodes @('failure', 'later')
        } catch {
            if ($_.Exception.Message -notlike '*failure: MSI cleanup failed with msiexec exit code 1603*') {
                throw
            }
            $cleanupFailed = $true
        }
        if (-not $stateCheckFailed -or -not $cleanupFailed -or $installed.reboot -or -not $installed.stuck -or
            -not $installed.failure -or $installed.later -or
            $events.Contains('uninstall:absent') -or $events.IndexOf('uninstall:later') -lt 0) {
            throw "FAILED: MSI cleanup status handling: $($events -join ', ')"
        }
    } finally {
        $env:RUNNER_TEMP = $previousRunnerTemp
    }
}

Test-MsiFailureCleanup -FunctionCode $cleanupFunctionCode
Write-Host 'PASS: MSI cleanup handles occupied probes, restart-required uninstalls, and subsequent fixtures'

$pendingCheck = $smokeAst.Find({
    param ($node)
    $node -is [System.Management.Automation.Language.IfStatementAst] -and
        $null -ne $node.ElseClause -and
        $node.ElseClause.Extent.Text.Contains('$replacementIndex = -1')
}, $true)
if ($null -eq $pendingCheck) { throw 'FAILED: pending launcher replacement check not found' }
$pendingCheckCode = $pendingCheck.ElseClause.Extent.Text
$pendingCheckCode = $pendingCheckCode.Substring(1, $pendingCheckCode.Length - 2)

function Test-PendingLauncherReplacement {
    param ([string[]]$Pending, [switch]$ExpectSuccess)

    $launcherPath = 'C:\fixture\launcher.ps1'
    $currentLauncherHash = 'current'
    function Test-Path {
        param ($LiteralPath, $PathType)
        return $LiteralPath -ne 'C:\fixture\missing.ps1'
    }
    function Get-FileHash {
        param ($LiteralPath, $Algorithm)
        $hash = if ($LiteralPath -eq 'C:\fixture\valid.ps1') { 'current' } else { 'stale' }
        return [pscustomobject]@{ Hash = $hash }
    }

    $failed = $false
    try {
        Invoke-Expression $pendingCheckCode
    } catch {
        if ($_.Exception.Message -notlike 'No final pending replacement containing the current launcher*') { throw }
        $failed = $true
    }
    if ($failed -eq $ExpectSuccess.IsPresent) {
        throw "FAILED: unexpected pending replacement result for $($Pending -join ', ')"
    }
}

$launcher = 'C:\fixture\launcher.ps1'
$valid = 'C:\fixture\valid.ps1'
$stale = 'C:\fixture\stale.ps1'
$missing = 'C:\fixture\missing.ps1'
Test-PendingLauncherReplacement -Pending @($launcher, '', $valid, $launcher) -ExpectSuccess
Test-PendingLauncherReplacement -Pending @($valid, $launcher, $stale, $launcher)
Test-PendingLauncherReplacement -Pending @($valid, $launcher, $missing, $launcher)
Test-PendingLauncherReplacement -Pending @($valid, $launcher, $launcher, '')
Test-PendingLauncherReplacement -Pending @($stale, $launcher, $valid, $launcher) -ExpectSuccess
Write-Host 'PASS: final pending launcher replacement and removal ordering'

$cleanup = $smokeAst.Find({
    param ($node)
    $node -is [System.Management.Automation.Language.TryStatementAst] -and
        $null -ne $node.Finally -and
        $node.Finally.Extent.Text.Contains('The alternate-location MSI launcher remains after uninstall.')
}, $true)
if ($null -eq $cleanup) { throw 'FAILED: alternate-location cleanup not found' }
$cleanupCode = $cleanup.Finally.Extent.Text
$cleanupCode = $cleanupCode.Substring(1, $cleanupCode.Length - 2)

function Test-AlternateLocationCleanup {
    param ([switch]$CurrentInstalled, [switch]$LauncherRemains)

    $currentProductCode = 'current'
    $upgradeProductCode = 'older'
    $otherInstallPath = $env:TEMP
    $installed = @{ current = $CurrentInstalled.IsPresent; older = $true }
    $events = [System.Collections.Generic.List[string]]::new()
    function Get-MsiProductState {
        param ($ProductCode)
        $events.Add("state:$ProductCode")
        if ($installed[$ProductCode]) { return 5 }
        return -1
    }
    function Start-Process {
        param ($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
        $events.Add("uninstall:$($ArgumentList[1])")
        $installed[$ArgumentList[1]] = $false
        return [pscustomobject]@{ ExitCode = 0 }
    }
    function Test-Path {
        param ($LiteralPath, $PathType)
        $events.Add('launcher')
        return $LauncherRemains.IsPresent -or $installed.current -or $installed.older
    }

    $previousRunnerTemp = $env:RUNNER_TEMP
    try {
        $env:RUNNER_TEMP = $env:TEMP
        $failed = $false
        try {
            Invoke-Expression $cleanupCode
        } catch {
            if ($_.Exception.Message -ne 'The alternate-location MSI launcher remains after uninstall.') { throw }
            $failed = $true
        }
        if ($failed -ne $LauncherRemains.IsPresent -or $installed.older -or $installed.current -or
            $events.IndexOf('state:current') -lt 0 -or $events.IndexOf('uninstall:older') -lt 0 -or
            $events.IndexOf('launcher') -le $events.IndexOf('uninstall:older') -or
            $events[$events.Count - 1] -ne 'launcher' -or
            ($CurrentInstalled -and $events.IndexOf('uninstall:current') -lt 0)) {
            throw "FAILED: alternate-location cleanup ordering: $($events -join ', ')"
        }
    } finally {
        $env:RUNNER_TEMP = $previousRunnerTemp
    }
}

Test-AlternateLocationCleanup
Test-AlternateLocationCleanup -CurrentInstalled
Test-AlternateLocationCleanup -LauncherRemains
Write-Host 'PASS: alternate-location launcher is checked after both products are processed'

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
