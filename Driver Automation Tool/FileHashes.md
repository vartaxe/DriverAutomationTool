# File Hashes

SHA256 manifest of the core PowerShell files that make up the Driver Automation Tool.
Regenerate with the **update-file-hashes** skill whenever a core `.ps1`, `.psm1` or `.psd1` file changes.

| | |
|---|---|
| Version | `10.5.9.0` |
| Generated (UTC) | 2026-12-28 00:52:44 |
| Files | 17 |
| Algorithm | SHA256 |

## Entry Points

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| Start-DriverAutomationTool.ps1 | `Start-DriverAutomationTool.ps1` | 26.8 | `8D71AF593BA9C06FD487AE92EFC2D9F743FBB6C74FC297C0658086A17B391141` |
| Start-DATHeadlessBuild.ps1 | `Start-DATHeadlessBuild.ps1` | 48.5 | `543C0FD64316FA13FA077CC339402BD8B6BA6B824A40294C2F775F44849FA850` |

## Core Module

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| DriverAutomationToolCore.psd1 | `Modules/DriverAutomationToolCore/DriverAutomationToolCore.psd1` | 9.3 | `E2B8D64CBD236784445067977813EDB0A0BAFE1239D3F465CA7F025CF9A32D51` |
| DriverAutomationToolCore.psm1 | `Modules/DriverAutomationToolCore/DriverAutomationToolCore.psm1` | 1982.8 | `435B6907E9AFC4BEE702ED9F7FDFEC3AB72AF96EF7244F18DF8B46014FDB240F` |
| Deploy-BIOSPassword-Detection.ps1 | `Modules/DriverAutomationToolCore/Templates/Deploy-BIOSPassword-Detection.ps1` | 1.8 | `84E55B09DA36DC923479C4284B17161D169B11621F91E79F48985DCAD36697C0` |
| Deploy-BIOSPassword-Remediation.ps1 | `Modules/DriverAutomationToolCore/Templates/Deploy-BIOSPassword-Remediation.ps1` | 3.1 | `25AD02B790EED413AA5A6ECE454F2E7F7DB56059D854D59DA6456DDA9A7A05DF` |
| Import-CMOfflinePackages.ps1 | `Modules/DriverAutomationToolCore/Templates/Import-CMOfflinePackages.ps1` | 10.1 | `0CEAEA94C1FDEA9899E1ECB59E32CC46363474DF3CB235CE2834578A8057B9DA` |
| Install-BIOS.ps1 | `Modules/DriverAutomationToolCore/Templates/Install-BIOS.ps1` | 149 | `05564ABDA44BA52697F98E4BE7B924CD16544FAF4CA2A172F2C783E870B34D61` |
| Install-Drivers.ps1 | `Modules/DriverAutomationToolCore/Templates/Install-Drivers.ps1` | 69.1 | `6B0449F6E3F085152EA314B900B8CE7F6317FC099DC8CAA878844F5B2DE4212E` |
| Invoke-DATToastTest.ps1 | `Modules/DriverAutomationToolCore/Templates/Invoke-DATToastTest.ps1` | 29.6 | `2446DEE152595405F336AD8CFB2B92961AE61139E13DA021193595F7CA025BAD` |
| Test-DATMaintenanceWindow.ps1 | `Modules/DriverAutomationToolCore/Templates/Test-DATMaintenanceWindow.ps1` | 7.1 | `490BEF37597DDDB75DDDC05DE6BA9A66056A97DAAEA832881E6DBEC49F737495` |

## UI Layer

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| MainApplication.ps1 | `UI/MainApplication.ps1` | 2014.0 | `CB006E79EE24B2B041AFB5CDAFF33469319A3773F8938ED9CF7926B178C42F7F` |
| ThemeDefinitions.ps1 | `UI/Themes/ThemeDefinitions.ps1` | 9.7 | `B7BC9E63C71CA7C752272D9A77B94522C77C116B12668DBAA7735F6DFCF4840F` |

## Deployment Scripts

| File | Path | Size (KB) | SHA256 |
|------|------|-----------|--------|
| Invoke-CMApplyDriverPackage.ps1 | `Scripts/Invoke-CMApplyDriverPackage.ps1` | 207.1 | `09E66608AF1F0A06D466D543BEEC79956AF8AF50FF45CA922CBB8A4068F7EBFD` |
| Invoke-CMDownloadBIOSPackage.ps1 | `Scripts/Invoke-CMDownloadBIOSPackage.ps1` | 116.8 | `5BD21EA129B7992A8A2AE222A463E4B45060F51CF0712436A67AD41333F611CD` |
| Remove-DATStaleBIOSMarkers.ps1 | `Scripts/Remove-DATStaleBIOSMarkers.ps1` | 5.4 | `AF624C70258F547046769565C2BAE3E2A2D422790883835C5A8D904CC0A8C031` |
| Test-ModernDriverManagement.ps1 | `Scripts/Test-ModernDriverManagement.ps1` | 130 | `2EC033D4A9D5ED79DE015AE652B39897D58EA752E506352F097DCE43688FF47B` |

---

Verify a copy of the tool against this manifest:

```powershell
Get-FileHash -Path .\Modules\DriverAutomationToolCore\DriverAutomationToolCore.psm1 -Algorithm SHA256
```
