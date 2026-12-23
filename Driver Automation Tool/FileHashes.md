# File Hashes

SHA256 manifest of the core PowerShell files that make up the Driver Automation Tool.
Regenerate with the **update-file-hashes** skill whenever a core `.ps1`, `.psm1` or `.psd1` file changes.

Hashes are taken from the checked-out working copy. The repository `.gitattributes` pins
`.ps1`, `.psm1`, `.psd1` and `.xaml` files to CRLF line endings, so a `git clone` produces the
same bytes â€” and therefore the same SHA256 values â€” on every platform regardless of the local
`core.autocrlf` setting.

Git stores these text files with LF endings. Automatic GitHub source archives
and `git archive` can therefore differ from this CRLF working-copy manifest.
To publish a checksum-verifiable release ZIP, package the tracked files from a
clean checkout without rewriting their bytes, retain the required licenses,
and publish a SHA256 checksum for the ZIP itself.

| | |
|---|---|
| Version | `10.5.9.0` |
| Generated (UTC) | 2026-12-22 22:44:17 |
| Files | 21 |
| Algorithm | SHA256 |

## Entry Points

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| Start-DriverAutomationTool.ps1 | `Start-DriverAutomationTool.ps1` | 27.0 | `934332E424CC120CC5C47552AF547E2A9C1487D3EE4DD611D6B1276975BB7CFD` |
| Start-DATHeadlessBuild.ps1 | `Start-DATHeadlessBuild.ps1` | 52.0 | `FA317E96AC38178261F34AC9E6B17A97F3174DA654F9F9970CF2C0336B952F30` |

## Core Module

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| DriverAutomationToolCore.psd1 | `Modules/DriverAutomationToolCore/DriverAutomationToolCore.psd1` | 9.6 | `3AA6C878ACA3EBE6327FDFF84A0ED600D4D6F75BB4B0045ED3A0D093C70D7C05` |
| DriverAutomationToolCore.psm1 | `Modules/DriverAutomationToolCore/DriverAutomationToolCore.psm1` | 2003.0 | `218279A340F69C07FF3A40E38FDC25F191AE272FFC4002182F80EF45CF36D1E0` |
| DAT.ConsoleUI.psm1 | `Modules/DAT.ConsoleUI/DAT.ConsoleUI.psm1` | 19.2 | `CC9714C12C9CDCD0BC64C65A8FABC28DC2E14052F26A441986FB3CF01AF764F8` |
| Deploy-BIOSPassword-Detection.ps1 | `Modules/DriverAutomationToolCore/Templates/Deploy-BIOSPassword-Detection.ps1` | 1.8 | `84E55B09DA36DC923479C4284B17161D169B11621F91E79F48985DCAD36697C0` |
| Deploy-BIOSPassword-Remediation.ps1 | `Modules/DriverAutomationToolCore/Templates/Deploy-BIOSPassword-Remediation.ps1` | 3.3 | `B52B0003365129380D71751DEA81329F1844EB307A5C55BAC8D621BCF0BFD838` |
| Import-CMOfflinePackages.ps1 | `Modules/DriverAutomationToolCore/Templates/Import-CMOfflinePackages.ps1` | 10.1 | `0CEAEA94C1FDEA9899E1ECB59E32CC46363474DF3CB235CE2834578A8057B9DA` |
| Install-BIOS.ps1 | `Modules/DriverAutomationToolCore/Templates/Install-BIOS.ps1` | 149.3 | `2E1A54D691F3C0A4312E6E6031A01F78004E872E5ED5BD3975108A68343495AE` |
| Install-Drivers.ps1 | `Modules/DriverAutomationToolCore/Templates/Install-Drivers.ps1` | 69.0 | `AC167B63D628D4C08625869CCB44F308AFC914E302E4F70F1F7F86F07064B38F` |
| Invoke-DATToastTest.ps1 | `Modules/DriverAutomationToolCore/Templates/Invoke-DATToastTest.ps1` | 29.6 | `2446DEE152595405F336AD8CFB2B92961AE61139E13DA021193595F7CA025BAD` |
| Test-DATMaintenanceWindow.ps1 | `Modules/DriverAutomationToolCore/Templates/Test-DATMaintenanceWindow.ps1` | 7.1 | `490BEF37597DDDB75DDDC05DE6BA9A66056A97DAAEA832881E6DBEC49F737495` |

## UI Layer

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| MainApplication.ps1 | `UI/MainApplication.ps1` | 1961.3 | `AC9172C2C3AF3D420A98C556608955A2B460ABBFD01AC101040B3A1AB71863B4` |
| ThemeDefinitions.ps1 | `UI/Themes/ThemeDefinitions.ps1` | 9.7 | `B7BC9E63C71CA7C752272D9A77B94522C77C116B12668DBAA7735F6DFCF4840F` |

## Deployment Scripts

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| Invoke-CMApplyDriverPackage.ps1 | `Scripts/Invoke-CMApplyDriverPackage.ps1` | 168.4 | `6F6208502F293884B4B2C7D210AF857B72B8B98F4A798F65B37E3F2DEB0C58D5` |
| Invoke-CMDownloadBIOSPackage.ps1 | `Scripts/Invoke-CMDownloadBIOSPackage.ps1` | 110.8 | `CECA9B28002BFD23443F13449688AC468F4C75A3409DFF0D6B7888F2126A3972` |
| Invoke-DellBIOSUpdate.ps1 | `Scripts/Invoke-DellBIOSUpdate.ps1` | 20.9 | `3601FF8D76D2BEBD695C54AC533EA232B16DF9C8A6A33BC270317836F989E62B` |
| Invoke-HPBIOSUpdate.ps1 | `Scripts/Invoke-HPBIOSUpdate.ps1` | 16.1 | `6BC4A441BDC949D0846D101DE430B4E5706ED8ADC1371751D8122E53279A8340` |
| Invoke-LenovoBIOSUpdate.ps1 | `Scripts/Invoke-LenovoBIOSUpdate.ps1` | 16.9 | `EC9BC31ECEA342FA0903435B79853F073F4E82416F53B1EF48E741B8035B7289` |
| Invoke-MicrosoftBIOSUpdate.ps1 | `Scripts/Invoke-MicrosoftBIOSUpdate.ps1` | 8.0 | `75ADC861848562C7AFF0C326193EC94F29F8F7F602F3152501A9B0A0809EB053` |
| Remove-DATStaleBIOSMarkers.ps1 | `Scripts/Remove-DATStaleBIOSMarkers.ps1` | 5.4 | `D247574816F6CE10F0936F107F45430D4A91A45F8330D1AAFF17AB80036BFC41` |

---

Verify a copy of the tool against this manifest:

```powershell
Get-FileHash -Path .\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psm1 -Algorithm SHA256
```
