[CmdletBinding(SupportsShouldProcess)]
param (
    [Parameter(Mandatory)]
    [string]$MsiPath
)

$ErrorActionPreference = 'Stop'
$file = Get-Item -LiteralPath $MsiPath
if ($file.Extension -ne '.msi' -or
    (Get-AuthenticodeSignature -LiteralPath $file.FullName).Status -ne 'NotSigned') {
    throw 'Upgrade policy requires an unsigned MSI, before scanning and signing.'
}
if (-not $PSCmdlet.ShouldProcess($file.FullName, 'Set MSI upgrade policy')) { return }

$installer = New-Object -ComObject WindowsInstaller.Installer
$database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($file.FullName, 1))

function Invoke-MsiQuery {
    param ([string]$Sql, [int]$Columns = 0)

    $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database, @($Sql))
    try {
        [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
        if ($Columns -gt 0) {
            $rows = @()
            while ($record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)) {
                try {
                    $values = @(for ($index = 1; $index -le $Columns; $index++) {
                        $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, @($index))
                    })
                    $rows += ,$values
                } finally {
                    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($record)
                }
            }
            return $rows
        }
    } finally {
        [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($view)
    }
}

try {
    $sequence = @(Invoke-MsiQuery -Columns 2 -Sql 'SELECT `Action`, `Sequence` FROM `InstallExecuteSequence`')
    $initialize = @($sequence | Where-Object { $_[0] -eq 'InstallInitialize' })
    $remove = @($sequence | Where-Object { $_[0] -eq 'RemoveExistingProducts' })
    $find = @($sequence | Where-Object { $_[0] -eq 'FindRelatedProducts' })
    $appSearch = @($sequence | Where-Object { $_[0] -eq 'AppSearch' })
    $cost = @($sequence | Where-Object { $_[0] -eq 'CostFinalize' })
    $tables = @(Invoke-MsiQuery -Columns 1 -Sql 'SELECT `Name` FROM `_Tables`')
    $feature = @(Invoke-MsiQuery -Columns 1 -Sql 'SELECT `Feature` FROM `Feature`')
    if ($initialize.Count -ne 1 -or $initialize[0][1] -ne '1500' -or
        $remove.Count -ne 1 -or $remove[0][1] -ne '1499' -or
        $find.Count -ne 1 -or $find[0][1] -ne '300' -or
        $appSearch.Count -ne 1 -or $appSearch[0][1] -ne '100' -or
        $cost.Count -ne 1 -or $cost[0][1] -ne '1000' -or
        $feature.Count -ne 1 -or $feature[0][0] -ne 'Complete' -or
        @($tables | Where-Object { $_[0] -in @('Signature', 'AppSearch', 'DrLocator', 'CompLocator', 'CreateFolder', 'InstallUISequence') }).Count -ne 0 -or
        @($sequence | Where-Object { $_[1] -in @('98', '99', '1051', '1052', '1501') }).Count -ne 0) {
        throw 'Unexpected MSI transaction sequence; refusing to modify the package.'
    }

    $upgrade = @(Invoke-MsiQuery -Columns 7 -Sql "SELECT ``ActionProperty``, ``Attributes``, ``UpgradeCode``, ``VersionMin``, ``VersionMax``, ``Language``, ``Remove`` FROM ``Upgrade`` WHERE ``ActionProperty`` = 'NEWERPRODUCTFOUND'")
    $olderUpgrade = @(Invoke-MsiQuery -Columns 4 -Sql "SELECT ``UpgradeCode``, ``VersionMin``, ``VersionMax``, ``Attributes`` FROM ``Upgrade`` WHERE ``ActionProperty`` = 'UPGRADEPROPERTY'")
    $installDirectory = @(Invoke-MsiQuery -Columns 1 -Sql "SELECT ``Directory`` FROM ``Directory`` WHERE ``Directory`` = 'INSTALLDIR'")
    $version = @(Invoke-MsiQuery -Columns 1 -Sql "SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = 'ProductVersion'")
    $code = @(Invoke-MsiQuery -Columns 1 -Sql "SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = 'UpgradeCode'")
    $action = @(Invoke-MsiQuery -Columns 2 -Sql "SELECT ``Action``, ``Type`` FROM ``CustomAction`` WHERE ``Action`` = 'CA_NEWERPRODUCTFOUND'")
    $guard = @(Invoke-MsiQuery -Columns 2 -Sql "SELECT ``Condition``, ``Sequence`` FROM ``InstallExecuteSequence`` WHERE ``Action`` = 'CA_NEWERPRODUCTFOUND'")
    $secure = @(Invoke-MsiQuery -Columns 1 -Sql "SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = 'SecureCustomProperties'")
    if ($upgrade.Count -ne 1 -or $upgrade[0][1] -ne '2' -or $olderUpgrade.Count -ne 1 -or
        $version.Count -ne 1 -or $code.Count -ne 1 -or
        $installDirectory.Count -ne 1 -or $olderUpgrade[0][0] -ne $code[0][0] -or
        $olderUpgrade[0][1] -ne '' -or $olderUpgrade[0][2] -ne $version[0][0] -or $olderUpgrade[0][3] -ne '0' -or
        $upgrade[0][2] -ne $code[0][0] -or $upgrade[0][3] -ne $version[0][0] -or $upgrade[0][4] -ne '' -or
        $action.Count -ne 1 -or $action[0][1] -ne '19' -or
        $guard.Count -ne 1 -or $guard[0][0] -ne 'NEWERPRODUCTFOUND' -or $guard[0][1] -ne '301' -or
        $secure.Count -ne 1 -or $secure[0][0].Split(';') -notcontains 'NEWERPRODUCTFOUND' -or
        $secure[0][0].Split(';') -notcontains 'UPGRADEPROPERTY') {
        throw 'Unexpected MSI version guard; refusing to modify the package.'
    }

    Invoke-MsiQuery -Sql 'CREATE TABLE `Signature` (`Signature` CHAR(72) NOT NULL, `FileName` CHAR(255) NOT NULL, `MinVersion` CHAR(20), `MaxVersion` CHAR(20), `MinSize` LONG, `MaxSize` LONG, `MinDate` LONG, `MaxDate` LONG, `Languages` CHAR(255) PRIMARY KEY `Signature`)'
    foreach ($column in @(
        @('Signature', 'N', 'Identifier'),
        @('FileName', 'N', 'Text'),
        @('MinVersion', 'Y', 'Text'),
        @('MaxVersion', 'Y', 'Text'),
        @('MinSize', 'Y', ''),
        @('MaxSize', 'Y', ''),
        @('MinDate', 'Y', ''),
        @('MaxDate', 'Y', ''),
        @('Languages', 'Y', 'Language')
    )) {
        if ($column[2]) {
            Invoke-MsiQuery -Sql "INSERT INTO ``_Validation`` (``Table``, ``Column``, ``Nullable``, ``Category``) VALUES ('Signature', '$($column[0])', '$($column[1])', '$($column[2])')"
        } else {
            Invoke-MsiQuery -Sql "INSERT INTO ``_Validation`` (``Table``, ``Column``, ``Nullable``, ``MinValue``, ``MaxValue``) VALUES ('Signature', '$($column[0])', '$($column[1])', 0, 2147483647)"
        }
    }
    Invoke-MsiQuery -Sql 'CREATE TABLE `AppSearch` (`Property` CHAR(72) NOT NULL, `Signature_` CHAR(72) NOT NULL PRIMARY KEY `Property`, `Signature_`)'
    Invoke-MsiQuery -Sql 'CREATE TABLE `DrLocator` (`Signature_` CHAR(72) NOT NULL, `Parent` CHAR(72), `Path` CHAR(255), `Depth` SHORT PRIMARY KEY `Signature_`, `Parent`, `Path`)'
    Invoke-MsiQuery -Sql 'CREATE TABLE `CompLocator` (`Signature_` CHAR(72) NOT NULL, `ComponentId` CHAR(38) NOT NULL, `Type` SHORT PRIMARY KEY `Signature_`)'
    Invoke-MsiQuery -Sql 'CREATE TABLE `CreateFolder` (`Directory_` CHAR(72) NOT NULL, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Directory_`, `Component_`)'
    Invoke-MsiQuery -Sql "INSERT INTO ``Component`` (``Component``, ``ComponentId``, ``Directory_``, ``Attributes``) VALUES ('DAT_InstallDirectory', '{1C70B1AD-155D-4871-BA72-5CBBBA81DF5B}', 'INSTALLDIR', 256)"
    Invoke-MsiQuery -Sql "INSERT INTO ``FeatureComponents`` (``Feature_``, ``Component_``) VALUES ('Complete', 'DAT_InstallDirectory')"
    Invoke-MsiQuery -Sql "INSERT INTO ``CreateFolder`` (``Directory_``, ``Component_``) VALUES ('INSTALLDIR', 'DAT_InstallDirectory')"
    Invoke-MsiQuery -Sql "INSERT INTO ``AppSearch`` (``Property``, ``Signature_``) VALUES ('DATEXISTINGTARGET', 'DAT_TargetDirectory')"
    Invoke-MsiQuery -Sql "INSERT INTO ``AppSearch`` (``Property``, ``Signature_``) VALUES ('DATPREVIOUSINSTALL', 'DAT_PreviousDirectory')"
    Invoke-MsiQuery -Sql "INSERT INTO ``DrLocator`` (``Signature_``, ``Path``, ``Depth``) VALUES ('DAT_TargetDirectory', '[INSTALLDIR]', 0)"
    Invoke-MsiQuery -Sql "INSERT INTO ``CompLocator`` (``Signature_``, ``ComponentId``, ``Type``) VALUES ('DAT_PreviousDirectory', '{1C70B1AD-155D-4871-BA72-5CBBBA81DF5B}', 0)"
    Invoke-MsiQuery -Sql "INSERT INTO ``CustomAction`` (``Action``, ``Type``, ``Target``) VALUES ('DAT_RejectMissingProgramFiles', 19, 'The 64-bit Program Files directory is unavailable.')"
    Invoke-MsiQuery -Sql "INSERT INTO ``CustomAction`` (``Action``, ``Type``, ``Source``, ``Target``) VALUES ('DAT_DefaultInstallDirectory', 51, 'INSTALLDIR', '[ProgramFiles64Folder]Driver Automation Tool')"
    Invoke-MsiQuery -Sql "INSERT INTO ``CustomAction`` (``Action``, ``Type``, ``Target``) VALUES ('DAT_RejectOccupiedDirectory', 19, 'The installation directory already exists and is not owned by the related MSI installation. Choose a directory that does not exist or remove the unmanaged installation first.')"
    Invoke-MsiQuery -Sql "INSERT INTO ``CustomAction`` (``Action``, ``Type``, ``Target``) VALUES ('DAT_RejectRelocation', 19, 'The existing MSI installation is in a different directory or its location cannot be verified. Specify its installation directory, or uninstall the older MSI first.')"
    Invoke-MsiQuery -Sql "INSERT INTO ``InstallExecuteSequence`` (``Action``, ``Condition``, ``Sequence``) VALUES ('DAT_RejectMissingProgramFiles', 'NOT INSTALLDIR AND NOT ProgramFiles64Folder', 98)"
    Invoke-MsiQuery -Sql "INSERT INTO ``InstallExecuteSequence`` (``Action``, ``Condition``, ``Sequence``) VALUES ('DAT_DefaultInstallDirectory', 'NOT INSTALLDIR', 99)"
    Invoke-MsiQuery -Sql "INSERT INTO ``InstallExecuteSequence`` (``Action``, ``Condition``, ``Sequence``) VALUES ('DAT_RejectOccupiedDirectory', 'DATEXISTINGTARGET AND NOT Installed AND NOT (UPGRADEPROPERTY AND DATPREVIOUSINSTALL AND DATEXISTINGTARGET ~= DATPREVIOUSINSTALL)', 1051)"
    Invoke-MsiQuery -Sql "INSERT INTO ``InstallExecuteSequence`` (``Action``, ``Condition``, ``Sequence``) VALUES ('DAT_RejectRelocation', 'NOT Installed AND UPGRADEPROPERTY AND (NOT DATPREVIOUSINSTALL OR NOT (DATEXISTINGTARGET AND DATEXISTINGTARGET ~= DATPREVIOUSINSTALL))', 1052)"
    Invoke-MsiQuery -Sql "UPDATE ``InstallExecuteSequence`` SET ``Sequence`` = 1501 WHERE ``Action`` = 'RemoveExistingProducts'"
    # Attributes is part of the Upgrade table's primary key and must be replaced, not updated.
    Invoke-MsiQuery -Sql "DELETE FROM ``Upgrade`` WHERE ``ActionProperty`` = 'NEWERPRODUCTFOUND'"
    $insert = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database,
        @('INSERT INTO `Upgrade` (`UpgradeCode`, `VersionMin`, `VersionMax`, `Language`, `Attributes`, `Remove`, `ActionProperty`) VALUES (?, ?, ?, ?, ?, ?, ?)'))
    $record = $installer.GetType().InvokeMember('CreateRecord', 'InvokeMethod', $null, $installer, @(7))
    try {
        $values = @($upgrade[0][2], $upgrade[0][3], $upgrade[0][4], $upgrade[0][5], $null, $upgrade[0][6], $upgrade[0][0])
        for ($index = 1; $index -le 7; $index++) {
            if ($index -eq 5) {
                [void]$record.GetType().InvokeMember('IntegerData', 'SetProperty', $null, $record, @($index, 258))
            } elseif (-not [string]::IsNullOrEmpty($values[$index - 1])) {
                [void]$record.GetType().InvokeMember('StringData', 'SetProperty', $null, $record, @($index, $values[$index - 1]))
            }
        }
        [void]$insert.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $insert, @($record))
    } finally {
        [void]$insert.GetType().InvokeMember('Close', 'InvokeMethod', $null, $insert, $null)
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($record)
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($insert)
    }
    Invoke-MsiQuery -Sql "UPDATE ``CustomAction`` SET ``Target`` = 'The same or a newer version is already installed.' WHERE ``Action`` = 'CA_NEWERPRODUCTFOUND'"
    $summary = $database.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $database, @(1))
    try {
        $packageCode = [guid]::NewGuid().ToString('B').ToUpperInvariant()
        [void]$summary.GetType().InvokeMember('Property', 'SetProperty', $null, $summary, @(9, $packageCode))
        [void]$summary.GetType().InvokeMember('Persist', 'InvokeMethod', $null, $summary, $null)
    } finally {
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($summary)
    }
    [void]$database.GetType().InvokeMember('Commit', 'InvokeMethod', $null, $database, $null)
} finally {
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($database)
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer)
}
