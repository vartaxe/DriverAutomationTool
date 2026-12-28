$ErrorActionPreference = 'Stop'

if ($env:GITHUB_ACTIONS -ne 'true' -or
    $env:GITHUB_EVENT_NAME -ne 'pull_request' -or
    $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'The MSI smoke test is restricted to GitHub-hosted pull request runners.'
}

$packages = @(Get-ChildItem -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'output') -Filter '*.msi' -File)
if ($packages.Count -ne 1) {
    throw "Expected exactly one MSI in output; found $($packages.Count)."
}
$upgradePackages = @(Get-ChildItem -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'output-upgrade') -Filter '*.msi' -File)
if ($upgradePackages.Count -ne 1) {
    throw "Expected exactly one upgrade fixture MSI in output-upgrade; found $($upgradePackages.Count)."
}
$samePackages = @(Get-ChildItem -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'output-same-version') -Filter '*.msi' -File)
if ($samePackages.Count -ne 1) {
    throw "Expected exactly one same-version fixture MSI; found $($samePackages.Count)."
}

$installDirectory = Join-Path $env:ProgramFiles 'Driver Automation Tool'
$registryPath = 'HKLM:\SOFTWARE\DriverAutomationTool'
$programDataMarker = Join-Path $env:ProgramData 'Driver Automation Tool\UpgradeTestMarker.txt'
$sharedMarker = Join-Path $env:ProgramData 'DriverAutomationTool\UpgradeTestMarker.txt'
$sourceDirectory = Join-Path $env:RUNNER_TEMP 'dat-msi-test-source'
$sourcePackage = Join-Path $sourceDirectory 'DriverAutomationTool.msi'
$unavailablePackage = Join-Path $sourceDirectory 'DriverAutomationTool.unavailable'
$failurePackage = Join-Path $sourceDirectory 'DriverAutomationTool-failure.msi'
$customGuardPath = Join-Path $env:RUNNER_TEMP 'dat-msi-occupied-target'
$otherInstallPath = Join-Path $env:RUNNER_TEMP 'dat-msi-other-install'
$legacyFixture = Join-Path $env:RUNNER_TEMP 'dat-msi-legacy-fixture.msi'
$shortcuts = @(
    (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Driver Automation Tool.lnk'),
    (Join-Path $env:PUBLIC 'Desktop\Driver Automation Tool.lnk')
)
$packageDefinition = Get-Content -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'installer\package.json') -Raw | ConvertFrom-Json
$shortcutDefinitions = foreach ($location in @('%PROGRAMDATA%\Microsoft\Windows\Start Menu\Programs', '%PUBLIC%\Desktop')) {
    $matches = @($packageDefinition.shortcuts | Where-Object { $_.location -eq $location })
    if ($matches.Count -ne 1) { throw "Expected one package shortcut definition for $location." }
    $matches[0]
}
foreach ($path in @($installDirectory, $registryPath, $programDataMarker, $sharedMarker, $sourceDirectory, $customGuardPath, $otherInstallPath, $legacyFixture) + $shortcuts) {
    if (Test-Path -LiteralPath $path) {
        throw "Refusing to overwrite an existing installation directory or test resource: $path"
    }
}

$installer = New-Object -ComObject WindowsInstaller.Installer
function Get-MsiProperty {
    param ([Parameter(Mandatory)][string]$MsiPath, [Parameter(Mandatory)][ValidateSet('ProductCode', 'ProductVersion')][string]$Name)
    $database = $null
    $view = $null
    $record = $null
    try {
        $database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($MsiPath, 0))
        $query = "SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = '$Name'"
        $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database, @($query))
        [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
        $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
        if ($null -eq $record) { throw "MSI property $Name is missing in $MsiPath." }
        return $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, @(1))
    } finally {
        if ($null -ne $view) { [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null) }
        foreach ($object in @($record, $view, $database)) {
            if ($null -ne $object) { [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($object) }
        }
    }
}

function Get-MsiProductCode {
    param ([Parameter(Mandatory)][string]$MsiPath)
    $rawProductCode = Get-MsiProperty -MsiPath $MsiPath -Name 'ProductCode'
    $guid = [guid]::Empty
    if (-not [guid]::TryParse($rawProductCode, [ref]$guid) -or $guid -eq [guid]::Empty) {
        throw "MSI ProductCode is invalid: $rawProductCode"
    }
    return $guid.ToString('B').ToUpperInvariant()
}

$currentProductCode = Get-MsiProductCode -MsiPath $packages[0].FullName
$upgradeProductCode = Get-MsiProductCode -MsiPath $upgradePackages[0].FullName
$sameProductCode = Get-MsiProductCode -MsiPath $samePackages[0].FullName
$currentVersion = [version](Get-MsiProperty -MsiPath $packages[0].FullName -Name 'ProductVersion')
$upgradeVersion = [version](Get-MsiProperty -MsiPath $upgradePackages[0].FullName -Name 'ProductVersion')
$sameVersion = [version](Get-MsiProperty -MsiPath $samePackages[0].FullName -Name 'ProductVersion')
if ($currentProductCode -eq $sameProductCode -or $currentProductCode -eq $upgradeProductCode -or
    $sameProductCode -eq $upgradeProductCode -or $currentVersion -ne $sameVersion -or
    $upgradeVersion -ge $currentVersion) {
    throw 'MSI fixtures do not have the expected distinct product codes and version ordering.'
}

function Get-MsiProductState {
    param ([Parameter(Mandatory)][string]$ProductCode)
    return $installer.GetType().InvokeMember('ProductState', 'GetProperty', $null, $installer, @($ProductCode))
}

if ((Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
    (Get-MsiProductState -ProductCode $upgradeProductCode) -ne -1 -or
    (Get-MsiProductState -ProductCode $sameProductCode) -ne -1) {
    throw 'Refusing to modify an existing MSI product.'
}

function Remove-MsiProductIfPresent {
    param ([string]$ProductCode, [string]$Operation)

    if ((Get-MsiProductState -ProductCode $ProductCode) -eq -1) { return }

    $cleanup = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/x', $ProductCode, '/qn', '/norestart', '/l*v',
            ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-cleanup.log'))) -Wait -PassThru
    if ($cleanup.ExitCode -notin @(0, 3010)) {
        throw "$Operation failed with msiexec exit code $($cleanup.ExitCode)."
    }
    if ((Get-MsiProductState -ProductCode $ProductCode) -ne -1) {
        throw "$Operation did not remove MSI product $ProductCode."
    }
    if ($cleanup.ExitCode -eq 3010) { Write-Host "$Operation requires a restart." }
}

function Remove-MsiProducts {
    param ([string[]]$ProductCodes)

    $cleanupFailures = [System.Collections.Generic.List[string]]::new()
    foreach ($registeredCode in $ProductCodes) {
        try {
            Remove-MsiProductIfPresent -ProductCode $registeredCode -Operation 'MSI cleanup'
        } catch {
            $cleanupFailures.Add("${registeredCode}: $($_.Exception.Message)")
        }
    }
    if ($cleanupFailures.Count -gt 0) {
        throw "MSI cleanup failed: $($cleanupFailures -join '; ')"
    }
}

function New-LegacyMsiFixture {
    Copy-Item -LiteralPath $upgradePackages[0].FullName -Destination $legacyFixture -ErrorAction Stop
    $database = $installer.OpenDatabase($legacyFixture, 1)
    try {
        foreach ($sql in @(
            "DELETE FROM ``CreateFolder`` WHERE ``Component_`` = 'DAT_InstallDirectory'",
            "DELETE FROM ``FeatureComponents`` WHERE ``Component_`` = 'DAT_InstallDirectory'",
            "DELETE FROM ``Component`` WHERE ``Component`` = 'DAT_InstallDirectory'"
        )) {
            $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database, @($sql))
            try {
                [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
            } finally {
                [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
                [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($view)
            }
        }
        $summary = $database.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $database, @(1))
        try {
            [void]$summary.GetType().InvokeMember('Property', 'SetProperty', $null, $summary, @(9, [guid]::NewGuid().ToString('B').ToUpperInvariant()))
            [void]$summary.GetType().InvokeMember('Persist', 'InvokeMethod', $null, $summary, $null)
        } finally {
            [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($summary)
        }
        [void]$database.GetType().InvokeMember('Commit', 'InvokeMethod', $null, $database, $null)
    } finally {
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($database)
    }
}

try {
    New-LegacyMsiFixture
    & (Join-Path $env:GITHUB_WORKSPACE 'installer\Invoke-MsiDefenderScan.ps1') -MsiPath $legacyFixture
    $legacyInstall = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $legacyFixture), '/qn', '/norestart',
            ('INSTALLDIR="{0}"' -f $otherInstallPath), '/l*v',
            ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-legacy-install.log'))) -Wait -PassThru
    $legacyLauncher = Join-Path $otherInstallPath 'Start-DriverAutomationTool.ps1'
    if ($legacyInstall.ExitCode -ne 0 -or (Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5 -or
        -not (Test-Path -LiteralPath $legacyLauncher -PathType Leaf)) {
        throw 'Legacy MSI fixture could not be installed.'
    }
    $legacyHash = (Get-FileHash -LiteralPath $legacyLauncher -Algorithm SHA256).Hash
    $legacyUpgradeLog = Join-Path $env:RUNNER_TEMP 'dat-msi-legacy-upgrade.log'
    $legacyUpgrade = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $packages[0].FullName), '/qn', '/norestart',
            '/l*v', ('"{0}"' -f $legacyUpgradeLog)) -Wait -PassThru
    if ($legacyUpgrade.ExitCode -ne 1603 -or
        (Get-Content -LiteralPath $legacyUpgradeLog -Raw) -notmatch 'location cannot be verified' -or
        (Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
        (Test-Path -LiteralPath $installDirectory) -or
        -not (Test-Path -LiteralPath $legacyLauncher -PathType Leaf) -or
        (Get-FileHash -LiteralPath $legacyLauncher -Algorithm SHA256).Hash -ne $legacyHash) {
        throw 'An upgrade with an unverifiable legacy location was not safely rejected.'
    }
    $legacySamePathLog = Join-Path $env:RUNNER_TEMP 'dat-msi-legacy-same-path.log'
    $legacySamePath = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $packages[0].FullName), '/qn', '/norestart',
            ('INSTALLDIR="{0}"' -f $otherInstallPath), '/l*v',
            ('"{0}"' -f $legacySamePathLog)) -Wait -PassThru
    if ($legacySamePath.ExitCode -ne 1603 -or
        (Get-Content -LiteralPath $legacySamePathLog -Raw) -notmatch 'installation directory already exists and is not owned' -or
        (Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
        -not (Test-Path -LiteralPath $legacyLauncher -PathType Leaf) -or
        (Get-FileHash -LiteralPath $legacyLauncher -Algorithm SHA256).Hash -ne $legacyHash) {
        throw 'A same-location upgrade without the legacy marker was not safely rejected.'
    }
} finally {
    try {
        Remove-MsiProducts -ProductCodes @($currentProductCode, $upgradeProductCode)
    } finally {
        if (Test-Path -LiteralPath $legacyFixture -PathType Leaf) {
            Remove-Item -LiteralPath $legacyFixture -Force
        }
    }
}

function Test-OccupiedInstallDirectory {
    param ([string]$Directory, [string]$Name, [switch]$WithFile, [switch]$CustomPath)

    $marker = Join-Path $Directory 'unmanaged-file.txt'
    $log = Join-Path $env:RUNNER_TEMP "dat-msi-occupied-$Name.log"
    New-Item -Path $Directory -ItemType Directory -ErrorAction Stop | Out-Null
    try {
        if ($WithFile) { [IO.File]::WriteAllText($marker, 'Do not remove') }
        $arguments = @('/i', ('"{0}"' -f $packages[0].FullName), '/qn', '/norestart', '/l*v', ('"{0}"' -f $log))
        if ($CustomPath) { $arguments += ('INSTALLDIR="{0}"' -f $Directory) }
        $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
            -ArgumentList $arguments -Wait -PassThru
        $files = @(Get-ChildItem -LiteralPath $Directory -Force)
        if ($process.ExitCode -ne 1603 -or
            (Get-Content -LiteralPath $log -Raw) -notmatch 'The installation directory already exists and is not owned' -or
            (Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
            ($WithFile -and ($files.Count -ne 1 -or -not (Test-Path -LiteralPath $marker) -or
                [IO.File]::ReadAllText($marker) -ne 'Do not remove')) -or
            (-not $WithFile -and $files.Count -ne 0)) {
            throw "An unmanaged $Name directory was not safely rejected."
        }
    } catch {
        $probeFailure = $_
        try {
            Remove-MsiProductIfPresent -ProductCode $currentProductCode -Operation "Occupied-directory $Name probe cleanup"
        } catch {
            throw "Occupied-directory $Name probe failed: $($probeFailure.Exception.Message) Cleanup failed: $($_.Exception.Message)"
        }
        throw $probeFailure
    } finally {
        if (Test-Path -LiteralPath $marker -PathType Leaf) { Remove-Item -LiteralPath $marker -Force }
        if ((Test-Path -LiteralPath $Directory -PathType Container) -and
            @(Get-ChildItem -LiteralPath $Directory -Force).Count -eq 0) {
            Remove-Item -LiteralPath $Directory -Force
        }
    }
}

Test-OccupiedInstallDirectory -Directory $installDirectory -Name 'empty'
Test-OccupiedInstallDirectory -Directory $installDirectory -Name 'populated' -WithFile
Test-OccupiedInstallDirectory -Directory $customGuardPath -Name 'custom' -WithFile -CustomPath

try {
    $otherInstall = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $upgradePackages[0].FullName), '/qn', '/norestart',
            ('INSTALLDIR="{0}"' -f $otherInstallPath), '/l*v',
            ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-other-install.log'))) -Wait -PassThru
    if ($otherInstall.ExitCode -ne 0 -or (Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5) {
        throw 'The related MSI fixture could not be installed at the alternate location.'
    }
    Test-OccupiedInstallDirectory -Directory $installDirectory -Name 'other-product-location' -WithFile
    if ((Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5) {
        throw 'The unmanaged target test changed the related MSI at the alternate location.'
    }
    $relocationLog = Join-Path $env:RUNNER_TEMP 'dat-msi-relocation.log'
    $relocation = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $packages[0].FullName), '/qn', '/norestart',
            '/l*v', ('"{0}"' -f $relocationLog)) -Wait -PassThru
    if ($relocation.ExitCode -ne 1603 -or
        (Get-Content -LiteralPath $relocationLog -Raw) -notmatch 'existing MSI installation is in a different directory' -or
        (Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne -1) {
        throw 'An unintended upgrade relocation was not safely rejected.'
    }
    $customUpgrade = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $packages[0].FullName), '/qn', '/norestart',
            ('INSTALLDIR="{0}"' -f $otherInstallPath), '/l*v',
            ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-custom-upgrade.log'))) -Wait -PassThru
    if ($customUpgrade.ExitCode -ne 0 -or
        (Get-MsiProductState -ProductCode $upgradeProductCode) -ne -1 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne 5 -or
        -not (Test-Path -LiteralPath (Join-Path $otherInstallPath 'Start-DriverAutomationTool.ps1') -PathType Leaf)) {
        throw 'The custom-location MSI upgrade failed.'
    }
    $customArp = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$currentProductCode"
    if ($customArp.InstallLocation.TrimEnd('\') -ine $otherInstallPath.TrimEnd('\')) {
        throw 'The custom-location MSI has an incorrect ARP InstallLocation.'
    }
    $customRepair = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/fa', $currentProductCode, '/qn', '/norestart', '/l*v',
            ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-custom-repair.log'))) -Wait -PassThru
    if ($customRepair.ExitCode -ne 0 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne 5 -or
        -not (Test-Path -LiteralPath (Join-Path $otherInstallPath 'Start-DriverAutomationTool.ps1') -PathType Leaf) -or
        (Test-Path -LiteralPath $installDirectory)) {
        throw 'The custom-location MSI repair changed the installation location.'
    }
} finally {
    foreach ($product in @($currentProductCode, $upgradeProductCode)) {
        if ((Get-MsiProductState -ProductCode $product) -ne -1) {
            $otherUninstall = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
                -ArgumentList @('/x', $product, '/qn', '/norestart', '/l*v',
                    ('"{0}"' -f (Join-Path $env:RUNNER_TEMP "dat-msi-other-uninstall-$product.log"))) -Wait -PassThru
            if ($otherUninstall.ExitCode -ne 0 -or (Get-MsiProductState -ProductCode $product) -ne -1) {
                throw 'The alternate-location MSI fixture could not be removed.'
            }
        }
    }
    if (Test-Path -LiteralPath (Join-Path $otherInstallPath 'Start-DriverAutomationTool.ps1') -PathType Leaf) {
        throw 'The alternate-location MSI launcher remains after uninstall.'
    }
}

New-Item -Path $sourceDirectory -ItemType Directory | Out-Null
Copy-Item -LiteralPath $packages[0].FullName -Destination $sourcePackage

function Invoke-MsiExec {
    param ([string[]]$Arguments, [string]$Operation)

    $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList $Arguments -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        throw "$Operation failed with msiexec exit code $($process.ExitCode)."
    }
}

function Get-InstalledFileHashes {
    $hashes = @{}
    foreach ($file in Get-ChildItem -LiteralPath $installDirectory -File -Recurse -Force) {
        $relative = $file.FullName.Substring($installDirectory.Length).TrimStart('\')
        $hashes[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return $hashes
}

function New-MsiRollbackFixture {
    param ([Parameter(Mandatory)][string]$Path)

    Copy-Item -LiteralPath $sourcePackage -Destination $Path
    $database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($Path, 1))
    try {
        $queries = @(
            "INSERT INTO ``CustomAction`` (``Action``, ``Type``, ``Target``) VALUES ('DAT_TEST_FAIL', 19, 'Intentional rollback test failure.')",
            "INSERT INTO ``InstallExecuteSequence`` (``Action``, ``Sequence``) VALUES ('DAT_TEST_FAIL', 1502)"
        )
        foreach ($query in $queries) {
            $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database, @($query))
            try {
                [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
            } finally {
                [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
                [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($view)
            }
        }
        $summary = $database.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $database, @(1))
        try {
            [void]$summary.GetType().InvokeMember('Property', 'SetProperty', $null, $summary, @(9, [guid]::NewGuid().ToString('B').ToUpperInvariant()))
            [void]$summary.GetType().InvokeMember('Persist', 'InvokeMethod', $null, $summary, $null)
        } finally {
            [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($summary)
        }
        [void]$database.GetType().InvokeMember('Commit', 'InvokeMethod', $null, $database, $null)
    } finally {
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($database)
    }
}

$installAttempted = $false
$uninstallVerified = $false
$failure = $null
try {
    $installAttempted = $true
    Invoke-MsiExec -Operation 'upgrade fixture MSI install' -Arguments @(
        '/i', ('"{0}"' -f $upgradePackages[0].FullName), '/qn', '/norestart',
        '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-install.log'))
    )
    if ((Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5) {
        throw "Upgrade fixture MSI product $upgradeProductCode is not installed."
    }

    New-Item -Path $registryPath -Force | Out-Null
    Set-ItemProperty -LiteralPath $registryPath -Name 'UpgradeTestMarker' -Value 'PreserveDuringUpgrade'
    foreach ($marker in @($programDataMarker, $sharedMarker)) {
        New-Item -Path (Split-Path -Parent $marker) -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath $marker -Value 'PreserveDuringUpgrade'
    }

    $launcherPath = Join-Path $installDirectory 'Start-DriverAutomationTool.ps1'
    $oldFiles = Get-InstalledFileHashes
    $oldArpKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$upgradeProductCode"
    $oldArpVersion = (Get-ItemProperty -LiteralPath $oldArpKey -Name 'DisplayVersion').DisplayVersion
    foreach ($shortcut in $shortcuts) {
        if (-not (Test-Path -LiteralPath $shortcut -PathType Leaf)) {
            throw "Upgrade fixture shortcut is missing before rollback: $shortcut"
        }
    }
    New-MsiRollbackFixture -Path $failurePackage
    & (Join-Path $env:GITHUB_WORKSPACE 'installer\Invoke-MsiDefenderScan.ps1') -MsiPath $failurePackage
    $failureLog = Join-Path $env:RUNNER_TEMP 'dat-msi-rollback.log'
    $failedUpgrade = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $failurePackage), '/qn', '/norestart', '/l*v', ('"{0}"' -f $failureLog)) -Wait -PassThru
    $rollbackLog = Get-Content -LiteralPath $failureLog -Raw
    $removalPattern = '(?s)Action start [^\r\n]*: RemoveExistingProducts\..*?\*{7}\s+Product: ' +
        [regex]::Escape($upgradeProductCode) + '.*?Command Line: UPGRADINGPRODUCTCODE=' +
        [regex]::Escape($currentProductCode) + '[^\r\n]*\bREMOVE=ALL\b.*?' +
        'Action ended [^\r\n]*: RemoveExistingProducts\. Return value 1\..*?Action start [^\r\n]*: DAT_TEST_FAIL\.'
    if ($failedUpgrade.ExitCode -ne 1603 -or
        $rollbackLog -notmatch $removalPattern -or
        $rollbackLog -notmatch 'Intentional rollback test failure') {
        throw 'Rollback fixture did not fail after successful RemoveExistingProducts execution.'
    }
    if ((Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
        (Get-ItemProperty -LiteralPath $oldArpKey -Name 'DisplayVersion').DisplayVersion -ne $oldArpVersion) {
        throw 'The previous MSI registration was not restored after the failed upgrade.'
    }
    $restoredFiles = Get-InstalledFileHashes
    if ($oldFiles.Count -eq 0 -or $restoredFiles.Count -ne $oldFiles.Count) {
        throw 'The previous installation file set was not restored after the failed upgrade.'
    }
    foreach ($relative in $oldFiles.Keys) {
        if (-not $restoredFiles.ContainsKey($relative) -or $restoredFiles[$relative] -ne $oldFiles[$relative]) {
            throw "The previous installation file was not restored after the failed upgrade: $relative"
        }
    }
    foreach ($shortcut in $shortcuts) {
        if (-not (Test-Path -LiteralPath $shortcut -PathType Leaf)) {
            throw "The previous MSI shortcut was not restored after the failed upgrade: $shortcut"
        }
    }
    if ((Get-ItemProperty -LiteralPath $registryPath -Name 'UpgradeTestMarker').UpgradeTestMarker -ne 'PreserveDuringUpgrade') {
        throw 'DAT registry settings were not preserved during rollback.'
    }
    foreach ($marker in @($programDataMarker, $sharedMarker)) {
        if (-not (Test-Path -LiteralPath $marker -PathType Leaf) -or
            (Get-Content -LiteralPath $marker -Raw).Trim() -ne 'PreserveDuringUpgrade') {
            throw "DAT ProgramData state was not preserved during rollback: $marker"
        }
    }

    Invoke-MsiExec -Operation 'MSI upgrade' -Arguments @(
        '/i', ('"{0}"' -f $sourcePackage), '/qn', '/norestart',
        '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-upgrade.log'))
    )
    if ((Get-MsiProductState -ProductCode $upgradeProductCode) -ne -1) {
        throw "Upgrade fixture product $upgradeProductCode remains registered after upgrade."
    }
    if ((Get-MsiProductState -ProductCode $currentProductCode) -ne 5) {
        throw "Current MSI product $currentProductCode is not installed after upgrade."
    }
    foreach ($relative in @(
        'Start-DriverAutomationTool.ps1',
        'DAT-MSI.txt',
        'Modules\DriverAutomationToolCore\DriverAutomationToolCore.psd1',
        'UI\MainApplication.ps1',
        'Start-DATShortcut.ps1'
    )) {
        if (-not (Test-Path -LiteralPath (Join-Path $installDirectory $relative) -PathType Leaf)) {
            throw "Installed file is missing: $relative"
        }
    }

    if ((Get-ItemProperty -LiteralPath $registryPath -Name 'UpgradeTestMarker').UpgradeTestMarker -ne 'PreserveDuringUpgrade') {
        throw 'DAT registry settings were not preserved during upgrade.'
    }
    foreach ($marker in @($programDataMarker, $sharedMarker)) {
        if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) {
            throw "DAT ProgramData state was not preserved during upgrade: $marker"
        }
    }
    $shell = New-Object -ComObject WScript.Shell
    for ($index = 0; $index -lt $shortcuts.Count; $index++) {
        $shortcut = $shortcuts[$index]
        if (-not (Test-Path -LiteralPath $shortcut -PathType Leaf)) {
            throw "MSI shortcut is missing: $shortcut"
        }
        $link = $shell.CreateShortcut($shortcut)
        if ($link.TargetPath -ine (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -or
            $link.WorkingDirectory.TrimEnd('\') -ine $installDirectory.TrimEnd('\') -or
            $link.Arguments -cne $shortcutDefinitions[$index].arguments -or
            [string]::IsNullOrWhiteSpace($link.IconLocation)) {
            throw "MSI shortcut has unexpected properties: $shortcut"
        }
    }

    $sameLog = Join-Path $env:RUNNER_TEMP 'dat-msi-same-version.log'
    $sameInstall = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $samePackages[0].FullName), '/qn', '/norestart', '/l*v', ('"{0}"' -f $sameLog)) -Wait -PassThru
    if ($sameInstall.ExitCode -ne 1603 -or
        (Get-Content -LiteralPath $sameLog -Raw) -notmatch 'The same or a newer version is already installed\.' -or
        (Get-MsiProductState -ProductCode $sameProductCode) -ne -1 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne 5) {
        throw 'Same-version fixture did not safely reject the second product.'
    }

    $currentLauncherHash = (Get-FileHash -LiteralPath $launcherPath -Algorithm SHA256).Hash
    $downgradeLog = Join-Path $env:RUNNER_TEMP 'dat-msi-downgrade.log'
    $downgrade = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList @('/i', ('"{0}"' -f $upgradePackages[0].FullName), '/qn', '/norestart', '/l*v', ('"{0}"' -f $downgradeLog)) -Wait -PassThru
    if ($downgrade.ExitCode -ne 1603 -or
        (Get-Content -LiteralPath $downgradeLog -Raw) -notmatch 'The same or a newer version is already installed\.' -or
        (Get-MsiProductState -ProductCode $upgradeProductCode) -ne -1 -or
        (Get-MsiProductState -ProductCode $currentProductCode) -ne 5 -or
        (Get-FileHash -LiteralPath $launcherPath -Algorithm SHA256).Hash -ne $currentLauncherHash) {
        throw 'The older MSI did not safely reject a downgrade.'
    }

    $localPackage = $installer.GetType().InvokeMember('ProductInfo', 'GetProperty', $null, $installer, @($currentProductCode, 'LocalPackage'))
    $cacheDirectory = [IO.Path]::GetFullPath((Join-Path $env:SystemRoot 'Installer')).TrimEnd('\') + '\'
    if (-not [IO.Path]::GetFullPath($localPackage).StartsWith($cacheDirectory, [StringComparison]::OrdinalIgnoreCase) -or
        -not (Test-Path -LiteralPath $localPackage -PathType Leaf)) {
        throw 'Windows Installer did not register a local cached package in the expected runner cache.'
    }

    Invoke-MsiExec -Operation 'same MSI reinstall' -Arguments @(
        '/i', ('"{0}"' -f $sourcePackage), '/qn', '/norestart',
        '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-reinstall.log'))
    )
    if ((Get-MsiProductState -ProductCode $currentProductCode) -ne 5) {
        throw 'The original MSI is not registered after reinstall.'
    }

    Remove-Item -LiteralPath $launcherPath -Force
    $offlineLog = Join-Path $env:RUNNER_TEMP 'dat-msi-offline-repair.log'
    Move-Item -LiteralPath $sourcePackage -Destination $unavailablePackage
    try {
        $offlineRepair = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
            -ArgumentList @('/fa', $currentProductCode, '/qn', '/norestart', '/l*v', ('"{0}"' -f $offlineLog)) -Wait -PassThru
    } finally {
        Move-Item -LiteralPath $unavailablePackage -Destination $sourcePackage
    }
    if ($offlineRepair.ExitCode -eq 0) {
        if (-not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) {
            throw 'Offline repair reported success but did not restore the launcher.'
        }
        Write-Host 'Repair without the original source succeeded on this runner.'
    } elseif ($offlineRepair.ExitCode -eq 1612 -or
        ($offlineRepair.ExitCode -eq 1603 -and (Get-Content -LiteralPath $offlineLog -Raw) -match '1706')) {
        Write-Host "Repair without the original source requires source media (exit $($offlineRepair.ExitCode))."
    } else {
        throw "Unexpected offline repair failure: $($offlineRepair.ExitCode)."
    }

    if (Test-Path -LiteralPath $launcherPath) { Remove-Item -LiteralPath $launcherPath -Force }
    Invoke-MsiExec -Operation 'MSI repair' -Arguments @(
        '/fvomus', ('"{0}"' -f $sourcePackage), '/qn', '/norestart',
        '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-repair.log'))
    )
    if (-not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) {
        throw 'MSI repair did not restore the launcher entry point.'
    }

    $arpKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$currentProductCode"
    if (-not (Test-Path -LiteralPath $arpKey)) {
        throw "ARP uninstall entry $arpKey is missing."
    }
    $arp = Get-ItemProperty -LiteralPath $arpKey
    foreach ($name in @('DisplayName', 'DisplayVersion', 'Publisher', 'InstallLocation', 'HelpLink', 'URLInfoAbout', 'URLUpdateInfo')) {
        if ($null -eq $arp.PSObject.Properties[$name] -or [string]::IsNullOrWhiteSpace([string]$arp.PSObject.Properties[$name].Value)) {
            throw "ARP entry is missing '$name'."
        }
    }
    if ($arp.Publisher -ne 'Driver Automation Tool') { throw "Unexpected ARP publisher: $($arp.Publisher)" }
    if ($arp.DisplayName -ne 'Driver Automation Tool') { throw "Unexpected ARP name: $($arp.DisplayName)" }
    if ($arp.HelpLink -ne 'https://github.com/maurice-daly/DriverAutomationTool/issues') { throw "Unexpected ARP help link: $($arp.HelpLink)" }
    if ($arp.URLInfoAbout -ne 'https://www.driverautomationtool.com') { throw "Unexpected ARP homepage: $($arp.URLInfoAbout)" }
    $manifestPath = Join-Path $env:GITHUB_WORKSPACE 'Driver Automation Tool\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psd1'
    $expectedVersion = & (Join-Path $env:GITHUB_WORKSPACE 'installer\Resolve-MsiVersion.ps1') -ManifestPath $manifestPath -RefType 'branch'
    if ($arp.DisplayVersion -ne $expectedVersion) { throw "Unexpected ARP version: $($arp.DisplayVersion); expected $expectedVersion." }
    if ($arp.InstallLocation.TrimEnd('\') -ine $installDirectory.TrimEnd('\')) { throw "Unexpected ARP installation location: $($arp.InstallLocation)" }

    Invoke-MsiExec -Operation 'MSI uninstall' -Arguments @(
        '/x', $currentProductCode, '/qn', '/norestart',
        '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-uninstall.log'))
    )
    if ((Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
        (Test-Path -LiteralPath $installDirectory)) {
        throw "MSI uninstall verification failed for $currentProductCode."
    }
    foreach ($shortcut in $shortcuts) {
        if (Test-Path -LiteralPath $shortcut) { throw "MSI shortcut remains after uninstall: $shortcut" }
    }
    if ((Get-ItemProperty -LiteralPath $registryPath -Name 'UpgradeTestMarker').UpgradeTestMarker -ne 'PreserveDuringUpgrade') {
        throw 'DAT registry settings were not preserved during uninstall.'
    }
    foreach ($marker in @($programDataMarker, $sharedMarker)) {
        if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { throw "DAT state was not preserved during uninstall: $marker" }
    }
    Invoke-MsiExec -Operation 'locked-file fixture install' -Arguments @(
        '/i', ('"{0}"' -f $upgradePackages[0].FullName), '/qn', '/norestart',
        '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-lock-install.log'))
    )
    $lockedHash = (Get-FileHash -LiteralPath $launcherPath -Algorithm SHA256).Hash
    if ($lockedHash -eq $currentLauncherHash) {
        throw 'The older fixture launcher must differ from the current payload.'
    }
    $lockedLog = Join-Path $env:RUNNER_TEMP 'dat-msi-locked-upgrade.log'
    $stream = [IO.File]::Open($launcherPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $blocked = $false
        try {
            $probe = [IO.File]::Open($launcherPath, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::Read)
            $probe.Dispose()
        } catch [IO.IOException] {
            $blocked = $true
        }
        if (-not $blocked) { throw 'The fixture did not prevent writes to the locked file.' }
        $lockedUpgrade = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
            -ArgumentList @('/i', ('"{0}"' -f $sourcePackage), '/qn', '/norestart', '/l*v', ('"{0}"' -f $lockedLog)) -Wait -PassThru
    } finally {
        $stream.Dispose()
    }
    if ($lockedUpgrade.ExitCode -eq 1603) {
        if ((Get-MsiProductState -ProductCode $upgradeProductCode) -ne 5 -or
            (Get-MsiProductState -ProductCode $currentProductCode) -ne -1 -or
            (Get-FileHash -LiteralPath $launcherPath -Algorithm SHA256).Hash -ne $lockedHash) {
            throw 'The failed locked-file upgrade did not preserve the previous product and launcher.'
        }
    } elseif ($lockedUpgrade.ExitCode -eq 0 -or $lockedUpgrade.ExitCode -eq 3010) {
        if ((Get-MsiProductState -ProductCode $upgradeProductCode) -ne -1 -or
            (Get-MsiProductState -ProductCode $currentProductCode) -ne 5 -or
            -not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) {
            throw 'The locked-file upgrade reported success without the expected product and launcher.'
        }
        $sessionManager = Get-Item -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
        $pending = @($sessionManager.GetValue('PendingFileRenameOperations'))
        if ($lockedUpgrade.ExitCode -eq 0) {
            if ((Get-FileHash -LiteralPath $launcherPath -Algorithm SHA256).Hash -ne $currentLauncherHash -or
                @($pending | Where-Object { $_ -and $_.IndexOf($launcherPath, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count -gt 0) {
                throw 'The locked-file upgrade did not replace the launcher immediately without pending operations.'
            }
        } else {
            $replacementIndex = -1
            $replacementSource = ''
            $removalIndex = -1
            for ($index = 0; $index + 1 -lt $pending.Count; $index += 2) {
                $source = [string]$pending[$index] -replace '^(?:\*1)?!?\\\?\?\\', ''
                $destination = [string]$pending[$index + 1] -replace '^(?:\*1)?!?\\\?\?\\', ''
                if ($source -like '*Driver Automation Tool*' -or $destination -like '*Driver Automation Tool*') {
                    Write-Host "Pending MSI file operation: source='$source' destination='$destination' sourceExists=$($source -and (Test-Path -LiteralPath $source -PathType Leaf))"
                }
                if ($source -ieq $launcherPath -and [string]::IsNullOrEmpty($destination)) {
                    $removalIndex = $index
                }
                if ($destination -ieq $launcherPath) {
                    $replacementIndex = $index
                    $replacementSource = $source
                }
            }
            if ($replacementIndex -lt 0 -or $replacementIndex -lt $removalIndex -or
                [string]::IsNullOrEmpty($replacementSource) -or
                -not (Test-Path -LiteralPath $replacementSource -PathType Leaf) -or
                (Get-FileHash -LiteralPath $replacementSource -Algorithm SHA256).Hash -ne $currentLauncherHash) {
                throw "No final pending replacement containing the current launcher was found among $($pending.Count) registry entries."
            }
        }
    } else {
        throw "Unexpected locked-file upgrade exit code: $($lockedUpgrade.ExitCode)"
    }
    Write-Host "Locked-file upgrade returned $($lockedUpgrade.ExitCode); post-reboot completion is not checked."
    foreach ($registeredCode in @($upgradeProductCode, $currentProductCode)) {
        if ((Get-MsiProductState -ProductCode $registeredCode) -ne -1) {
            $cleanup = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
                -ArgumentList @('/x', $registeredCode, '/qn', '/norestart', '/l*v', ('"{0}"' -f (Join-Path $env:RUNNER_TEMP 'dat-msi-lock-cleanup.log'))) -Wait -PassThru
            if ($cleanup.ExitCode -notin @(0, 3010) -or (Get-MsiProductState -ProductCode $registeredCode) -ne -1) {
                throw "Locked-file fixture cleanup failed with exit code $($cleanup.ExitCode)."
            }
            if ($cleanup.ExitCode -eq 3010) { Write-Host 'Locked-file fixture cleanup requires a restart.' }
        }
    }
    $uninstallVerified = $true
    Write-Host 'MSI install, upgrade, rollback, version guards, repair, ARP detection, uninstall, and state preservation verified.'
} catch {
    $failure = $_
} finally {
    if ($installAttempted -and -not $uninstallVerified) {
        try {
            Remove-MsiProducts -ProductCodes @($upgradeProductCode, $currentProductCode, $sameProductCode)
        } catch {
            if ($null -ne $failure) {
                throw "Original smoke test failure: $($failure.Exception.Message) Cleanup failed: $($_.Exception.Message)"
            }
            throw
        }
    }
}
if ($null -ne $failure) {
    throw $failure
}
