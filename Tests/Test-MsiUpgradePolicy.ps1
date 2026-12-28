param ([Parameter(Mandatory)][string]$MsiPath)

$ErrorActionPreference = 'Stop'
$directory = Join-Path ([IO.Path]::GetTempPath()) ('dat-msi-policy-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $directory | Out-Null
$copy = Join-Path $directory 'test.msi'
$installer = New-Object -ComObject WindowsInstaller.Installer

function Get-MsiValues {
    param ([string]$Path, [string]$Sql, [int]$Columns)
    $database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($Path, 0))
    try {
        $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database, @($Sql))
        try {
            [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
            $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
            if ($null -eq $record) { throw "Expected MSI row not found: $Sql" }
            try {
                for ($index = 1; $index -le $Columns; $index++) {
                    $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, @($index))
                }
                $next = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
                if ($null -ne $next) {
                    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($next)
                    throw "Multiple MSI rows found: $Sql"
                }
            } finally {
                [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($record)
            }
        } finally {
            [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
            [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($view)
        }
    } finally {
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($database)
    }
}

function Get-MsiPackageCode {
    param ([string]$Path)
    $summary = $installer.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $installer, @($Path, 0))
    try {
        return $summary.GetType().InvokeMember('Property', 'GetProperty', $null, $summary, @(9))
    } finally {
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($summary)
    }
}

try {
    Copy-Item -LiteralPath $MsiPath -Destination $copy
    $upgradeQuery = "SELECT ``UpgradeCode``, ``VersionMin``, ``VersionMax``, ``Language``, ``Attributes``, ``Remove``, ``ActionProperty`` FROM ``Upgrade`` WHERE ``ActionProperty`` = 'NEWERPRODUCTFOUND'"
    $productQuery = "SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = 'ProductCode'"
    $sequenceQuery = "SELECT ``Sequence`` FROM ``InstallExecuteSequence`` WHERE ``Action`` = 'RemoveExistingProducts'"
    $originalUpgrade = @(Get-MsiValues -Path $copy -Sql $upgradeQuery -Columns 7)
    $originalProduct = @(Get-MsiValues -Path $copy -Sql $productQuery -Columns 1)
    $originalPackage = Get-MsiPackageCode -Path $copy
    & (Join-Path (Split-Path -Parent $PSScriptRoot) 'installer\Set-MsiUpgradePolicy.ps1') -MsiPath $copy
    $updatedUpgrade = @(Get-MsiValues -Path $copy -Sql $upgradeQuery -Columns 7)
    for ($index = 0; $index -lt 7; $index++) {
        $expected = $originalUpgrade[$index]
        if ($index -eq 4) { $expected = '258' }
        if ($updatedUpgrade[$index] -ne $expected) { throw "Unexpected Upgrade table value at field $index." }
    }
    if ((Get-MsiValues -Path $copy -Sql $sequenceQuery -Columns 1) -ne '1501' -or
        (Get-MsiValues -Path $copy -Sql $productQuery -Columns 1) -ne $originalProduct[0] -or
        (Get-MsiPackageCode -Path $copy) -eq $originalPackage) {
        throw 'MSI upgrade sequence or package identity is incorrect.'
    }
    $componentQuery = "SELECT ``ComponentId``, ``Directory_``, ``Attributes`` FROM ``Component`` WHERE ``Component`` = 'DAT_InstallDirectory'"
    $guardQuery = "SELECT ``Condition``, ``Sequence`` FROM ``InstallExecuteSequence`` WHERE ``Action`` = 'DAT_RejectOccupiedDirectory'"
    $guardMessageQuery = "SELECT ``Target`` FROM ``CustomAction`` WHERE ``Action`` = 'DAT_RejectOccupiedDirectory'"
    $relocationQuery = "SELECT ``Condition``, ``Sequence`` FROM ``InstallExecuteSequence`` WHERE ``Action`` = 'DAT_RejectRelocation'"
    $locatorQuery = "SELECT ``ComponentId``, ``Type`` FROM ``CompLocator`` WHERE ``Signature_`` = 'DAT_PreviousDirectory'"
    $targetQuery = "SELECT ``Path``, ``Depth`` FROM ``DrLocator`` WHERE ``Signature_`` = 'DAT_TargetDirectory'"
    $component = @(Get-MsiValues -Path $copy -Sql $componentQuery -Columns 3)
    $guard = @(Get-MsiValues -Path $copy -Sql $guardQuery -Columns 2)
    $guardMessage = @(Get-MsiValues -Path $copy -Sql $guardMessageQuery -Columns 1)
    $relocation = @(Get-MsiValues -Path $copy -Sql $relocationQuery -Columns 2)
    $locator = @(Get-MsiValues -Path $copy -Sql $locatorQuery -Columns 2)
    $target = @(Get-MsiValues -Path $copy -Sql $targetQuery -Columns 2)
    if ($component[0] -ne '{1C70B1AD-155D-4871-BA72-5CBBBA81DF5B}' -or
        $component[1] -ne 'INSTALLDIR' -or $component[2] -ne '256' -or
        $locator[0] -ne $component[0] -or $locator[1] -ne '0' -or
        $target[0] -ne '[INSTALLDIR]' -or $target[1] -ne '0' -or
        $guard[0] -ne 'DATEXISTINGTARGET AND NOT Installed AND NOT (UPGRADEPROPERTY AND DATPREVIOUSINSTALL AND DATEXISTINGTARGET ~= DATPREVIOUSINSTALL)' -or
        $guard[1] -ne '1051' -or
        $guardMessage[0] -notlike '*directory that does not exist*' -or
        $relocation[0] -ne 'NOT Installed AND UPGRADEPROPERTY AND (NOT DATPREVIOUSINSTALL OR NOT (DATEXISTINGTARGET AND DATEXISTINGTARGET ~= DATPREVIOUSINSTALL))' -or
        $relocation[1] -ne '1052') {
        throw 'MSI installation directory guard is incorrect.'
    }
    foreach ($column in @('Signature', 'FileName', 'MinVersion', 'MaxVersion', 'MinSize', 'MaxSize', 'MinDate', 'MaxDate', 'Languages')) {
        $validationQuery = "SELECT ``Nullable`` FROM ``_Validation`` WHERE ``Table`` = 'Signature' AND ``Column`` = '$column'"
        $validation = @(Get-MsiValues -Path $copy -Sql $validationQuery -Columns 1)
        if ($validation[0] -ne $(if ($column -in @('Signature', 'FileName')) { 'N' } else { 'Y' })) {
            throw "MSI Signature validation metadata is incorrect for $column."
        }
    }
    $hash = (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash
    $rejected = $false
    try {
        & (Join-Path (Split-Path -Parent $PSScriptRoot) 'installer\Set-MsiUpgradePolicy.ps1') -MsiPath $copy
    } catch {
        $rejected = $true
    }
    if (-not $rejected -or (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -ne $hash) {
        throw 'Unexpected MSI input was not rejected without modification.'
    }
    Write-Host 'MSI upgrade policy table and identity checks passed.'
} finally {
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer)
    Remove-Item -LiteralPath $directory -Recurse -Force
}
