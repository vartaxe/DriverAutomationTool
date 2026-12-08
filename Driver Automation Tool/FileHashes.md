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
| Version | `10.5.0.0` |
| Generated (UTC) | 2026-12-08 20:00:32 |
| Files | 20 |
| Algorithm | SHA256 |

## Entry Points

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| Start-DriverAutomationTool.ps1 | `Start-DriverAutomationTool.ps1` | 23.3 | `830FBB7CDB18C91D8CB40C4F12E1696753BC0A9E34E042FDD25C3B4BD27FC28A` |
| Start-DATHeadlessBuild.ps1 | `Start-DATHeadlessBuild.ps1` | 47.4 | `EAB3DFD40034C04FDA1D68F7F8D2B72022662F5CE5C7D52DF06F96856774569F` |

## Core Module

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| DriverAutomationToolCore.psd1 | `Modules/DriverAutomationToolCore/DriverAutomationToolCore.psd1` | 8.5 | `240AC40B81FD1E60DE60CB671C58A3360131088FE5E595959E45288347E591CC` |
| DriverAutomationToolCore.psm1 | `Modules/DriverAutomationToolCore/DriverAutomationToolCore.psm1` | 1739.4 | `3DAB2A934C4788D9221B2BC001E3A4AC96249FB2C64D20296A4AB611A5993C76` |
| Deploy-BIOSPassword-Detection.ps1 | `Modules/DriverAutomationToolCore/Templates/Deploy-BIOSPassword-Detection.ps1` | 1.8 | `0A47B04E44655EB7D1FD31E42D6795C78436D2D144CEBC302AB31E52CE1B192F` |
| Deploy-BIOSPassword-Remediation.ps1 | `Modules/DriverAutomationToolCore/Templates/Deploy-BIOSPassword-Remediation.ps1` | 3.3 | `D6A8F762CD7DEF555396B568E0DCA2C8F8CBF02502619DC917D6D5AF29C03D24` |
| Import-CMOfflinePackages.ps1 | `Modules/DriverAutomationToolCore/Templates/Import-CMOfflinePackages.ps1` | 10.1 | `0CEAEA94C1FDEA9899E1ECB59E32CC46363474DF3CB235CE2834578A8057B9DA` |
| Install-BIOS.ps1 | `Modules/DriverAutomationToolCore/Templates/Install-BIOS.ps1` | 112.2 | `8FEBDD87CE2178E34663F197CB5475314396E20117776954D456AF7AAB252FCF` |
| Install-Drivers.ps1 | `Modules/DriverAutomationToolCore/Templates/Install-Drivers.ps1` | 67.6 | `B6D8FF9746ECC716067F72F456F8CE476C5EB170ECE2398A4599A0516CBBBCCB` |
| Invoke-DATToastTest.ps1 | `Modules/DriverAutomationToolCore/Templates/Invoke-DATToastTest.ps1` | 29.8 | `67CDAC4343D848864B41AD82F11516DDB05558BF35190A9CBF2ED68C0B70CCA0` |
| Test-DATMaintenanceWindow.ps1 | `Modules/DriverAutomationToolCore/Templates/Test-DATMaintenanceWindow.ps1` | 7.1 | `490BEF37597DDDB75DDDC05DE6BA9A66056A97DAAEA832881E6DBEC49F737495` |

## UI Layer

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| MainApplication.ps1 | `UI/MainApplication.ps1` | 1898.7 | `C74C8BFCECDE5C16ACCD664F758FA745231F50FA066D1010F4915859E988A91C` |
| ThemeDefinitions.ps1 | `UI/Themes/ThemeDefinitions.ps1` | 9.7 | `B7BC9E63C71CA7C752272D9A77B94522C77C116B12668DBAA7735F6DFCF4840F` |

## Deployment Scripts

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| Invoke-CMApplyDriverPackage.ps1 | `Scripts/Invoke-CMApplyDriverPackage.ps1` | 167.1 | `E73664E282D0EE4BBFE0ACB78F1E1D7FAF657A4804BF44842D4F85D724FDED37` |
| Invoke-CMDownloadBIOSPackage.ps1 | `Scripts/Invoke-CMDownloadBIOSPackage.ps1` | 111.1 | `206B28228206797631D201420DFD9C3BB273B05AD438FE1C6CD86291696BF7FA` |
| Invoke-DellBIOSUpdate.ps1 | `Scripts/Invoke-DellBIOSUpdate.ps1` | 20.9 | `3601FF8D76D2BEBD695C54AC533EA232B16DF9C8A6A33BC270317836F989E62B` |
| Invoke-HPBIOSUpdate.ps1 | `Scripts/Invoke-HPBIOSUpdate.ps1` | 16.1 | `6BC4A441BDC949D0846D101DE430B4E5706ED8ADC1371751D8122E53279A8340` |
| Invoke-LenovoBIOSUpdate.ps1 | `Scripts/Invoke-LenovoBIOSUpdate.ps1` | 17.2 | `F58CBEB46260958712F35043D5E96865B51873F927533208CA9A5770AB3506A0` |
| Invoke-MicrosoftBIOSUpdate.ps1 | `Scripts/Invoke-MicrosoftBIOSUpdate.ps1` | 8.0 | `75ADC861848562C7AFF0C326193EC94F29F8F7F602F3152501A9B0A0809EB053` |
| Remove-DATStaleBIOSMarkers.ps1 | `Scripts/Remove-DATStaleBIOSMarkers.ps1` | 5.4 | `D247574816F6CE10F0936F107F45430D4A91A45F8330D1AAFF17AB80036BFC41` |

---

Verify a copy of the tool against this manifest:

```powershell
Get-FileHash -Path .\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psm1 -Algorithm SHA256
```
