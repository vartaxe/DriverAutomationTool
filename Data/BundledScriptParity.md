# Consolidated ConfigMgr deployment scripts

This repository is the canonical maintained home for the copies of the ConfigMgr
driver and BIOS package selectors and four vendor BIOS apply scripts bundled
with DAT. ModernDriverManagement and ModernBIOSManagement remain independently
maintained projects, not historical-only archives. The revisions below record
reviewed sources for DAT's bundled copies, not the current heads or maintenance
status of the standalone forks:

| DAT artifact set | Source project | Pinned maintenance baseline |
|---|---|---|
| `Invoke-CMApplyDriverPackage.ps1` | `vartaxe/ModernDriverManagement` | `ffd45de80ae58ece1dd83e9c10fa2406fa320e70` |
| `Invoke-CMDownloadBIOSPackage.ps1`, `Invoke-LenovoBIOSUpdate.ps1` (selective integration, 2026-12-22) | `vartaxe/ModernBIOSManagement` | `a08d514e450ee83d166ff102716f912f929c74f1` |
| `Invoke-DellBIOSUpdate.ps1`, `Invoke-HPBIOSUpdate.ps1`, `Invoke-MicrosoftBIOSUpdate.ps1` | `vartaxe/ModernBIOSManagement` | `3859244657c7a05b62203cb174576f2c3720d060` |

The 2026-12-22 review ports single-match package metadata, labeled Lenovo release
dates, WinPEUPTP preference in WinPE, and full-Windows 32-bit utility fallback.
WinUPTP remains preferred over Flash.cmd, and 64-bit WinPE does not fall back to
32-bit tools. Native architecture is preferred within each utility family;
WinPEUPTP is considered only in WinPE. DAT's CIM inventory, VM exclusion,
credential cleanup, certificate callback restoration, hierarchy filters,
password masking, verified one-reboot BitLocker handling, and conservative exit
handling are retained. This is not a whole-file replacement or a claim of
byte-for-byte parity. `Tests/Test-FirmwareSafety.ps1` exercises the selection
and metadata changes without running firmware tools or changing BitLocker.

The package selectors include the standalone maintenance fixes plus DAT's
certificate-pinning compatibility and ConfigMgr hierarchy scoping. `-SiteCode`
or the `MDMSiteCode` task-sequence variable limits AdminService results using
the ConfigMgr `SMS_Package.SourceSite` property and XML package entries by the
`PackageID` site-code prefix. Driver fallback queries use the same site scope.
Omitting a site code preserves the previous all-sites behavior.

`Tests/Test-BundledScriptParity.ps1` protects the shared XML/AdminService
surface, scoped certificate-pinning boundary, AdminService and XML hierarchy
filters, fallback-driver site scoping, and vendor-script presence. It also
documents Getac manufacturer normalization for administrator-created or
imported matching driver packages.
Getac recognition does not represent automated catalog acquisition or BIOS
firmware support. Any future port must update this contract and preserve those
DAT-specific controls.

Preserve the original authorship and per-file license notices. Both the reviewed
source and DAT BIOS selector explicitly state PolyForm Shield License 1.0.0;
their required copyright notices remain unchanged. The standalone repository's
root MIT license and `LICENSES/MSEndpointMgr-MIT.txt` are retained where
applicable, but must not be used to relabel an explicitly licensed file. The
Lenovo updater retains its author history and the source repository's MIT
attribution. No license terms are changed by this integration; the rest of DAT
remains under its existing license.
