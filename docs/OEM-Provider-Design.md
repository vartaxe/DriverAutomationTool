# Design: Extensible OEM Providers and Feasibility Assessment

Status: proposal. No code changes. Feasibility ratings come from general knowledge of each vendor's public
download model and are **unverified**. Each OEM needs a hands-on spike (URL stability, redistribution/ToS,
SMBIOS-to-model mapping) before any commitment.

## 1. Current state

- OEM endpoints live in `Data/OEMLinks.xml` (`<Manufacturer><Link Type=... URL=.../>`), loaded by `Get-DATOEMSources`.
- Per-OEM logic (catalogue parsing, model lookup, download) is hardcoded in `DriverAutomationToolCore.psm1`
  (`Get-DATOEMModelInfo`, `Get-DATOEMDownloadLinks`, `Invoke-DATOEMDownloadModule`, `Invoke-DATFujitsuDownload`, ...)
  and in UI bindings (`UI/MainApplication.ps1`).
- Downstream stages (extraction, INF validation, WIM packaging, ConfigMgr/MDM/Intune/standalone WIM output) are
  largely OEM-agnostic and should be reused unchanged.

## 2. Proposed architecture

A **provider contract**: a new OEM is a data file plus, at most, one small adapter, with no core edits.

### 2.1 Provider definition (`Data/Providers/<oem>.json`)

```json
{
  "schemaVersion": 1,
  "name": "Wortmann",
  "aliases": ["WORTMANN AG", "TERRA"],
  "acquisition": "driverpack",
  "allowedHosts": ["example.vendor.com"],
  "catalogue": { "type": "html-index | json | xml | cab | static", "url": "...", "adapter": "optional-name" },
  "match": { "keys": ["SystemSKU", "BaseBoardProduct", "SystemFamily", "Model"], "pattern": "regex or lookup column" },
  "package": { "format": "zip | exe-sfx | cab | msi | 7z", "hash": "sha256 | md5 | none" },
  "winpe": { "network": "url or pack ref", "storage": "url or pack ref" },
  "limits": { "individualDrivers": false, "requiresLogin": false }
}
```

### 2.2 Provider interface (all optional except the first three)

| Function | Purpose |
|---|---|
| `Get-DATProviderCatalog` | Fetch/cache and normalise to the common record |
| `Find-DATProviderModel` | Match SMBIOS/SKU/baseboard/hardware ID to a record |
| `Get-DATProviderPackage` | Resolve URL(s), hash, size, OS/arch applicability |
| `Get-DATProviderWinPEDrivers` | Optional NIC/storage-only acquisition |
| `Get-DATProviderIndividualDriver` | Optional per-hardware-ID acquisition |

Common record: `Manufacturer, Model, SystemSKU[], BaseBoard[], OS, Arch, Version, ReleaseDate, Url[], Hash, HashMethod, Size, PackageFormat`.

Generic providers need zero code: `json`, `xml`, `cab`, `html-index` (regex/XPath scrape), `static` (curated list).
Only vendors needing auth, APIs or unusual formats need an in-module adapter.

### 2.3 Reused pipeline (unchanged)

Download (hash, TLS, host allow-list) → extraction → INF validation → version tracking → WIM packaging →
ConfigMgr / MDM / Intune / standalone WIM. Provider URLs must pass the existing host allow-list approach
(cf. `Test-DATAcerDownloadUri`); each provider declares its allowed hosts.

### 2.4 Matching strategy

1. Normalise `Win32_ComputerSystem.Manufacturer` via provider `aliases`.
2. Match in per-provider key order: SystemSKU → BaseBoardProduct → Model → SystemFamily.
3. Fallback for unsupported models: hardware-ID matching against INFs from a family pack (individual acquisition),
   or Microsoft Update Catalog.
4. Cache matches with the catalogue version for deterministic reruns.

### 2.5 WinPE drivers

Separate packaging path. If a vendor has no NIC/storage subset, filter extracted INFs by class
(`Net`, `SCSIAdapter`, `HDC`, `System`).

### 2.6 Delivery phases

1. Schema, loader, validator, unit-tested `static` + `json` generic providers; move one existing OEM onto it with parity tests.
2. Pilot adapters for Tier 1 (section 3).
3. UI: build the manufacturer list dynamically from loaded providers.
4. Tier 2/3 as spikes confirm.

### 2.7 Security

Hash verification where published (else pin on first download and record); HTTPS only; no credentials in provider
files (DPAPI machine-scope for tokens); extraction path-traversal and Authenticode checks; provider files are data
only and versioned/signed with `OEMLinks.xml`; adapters ship in-module so catalogue updates cannot deliver code.

## 3. Per-OEM feasibility (unverified; spike required)

**A** = published pack/catalogue, likely automatable; **B** = per-model downloads, scrape or curated list;
**C** = no packs, login or dynamic pages; individual-driver or manual only.

### Tier 1: first spikes
| OEM | Source | Rating | Notes |
|---|---|---|---|
| Wortmann TERRA | SCCM driver packages | A/B | Per-model packages; `html-index`/`static`. |
| H3C | MDT/SCCM deployment packs | B | Confirm client-device coverage and portal access. |
| Elo | Computer Driver Packs | B | Few models; curated `static` list. |
| Framework | Windows driver bundles | A/B | Bundles per laptop generation; family-level match. |
| Beckhoff | IPC driver repository | B | Archives by IPC series. |
| Siemens SIMATIC IPC | Support portal | B/C | Verify link; often support-ID pages. |
| Kontron | Product downloads | B | Per-product pages; scrape or curated. |

### Tier 2: alternative mechanisms
| OEM | Notes |
|---|---|
| Dynabook | Deployment Driver Catalog: check for machine-readable form, else per-model `html-index`. |
| Huawei | DriverTools: wrap as external acquisition adapter; check licence for unattended use. |
| MSI, Samsung, HONOR, LG | Per-model support pages; mostly individual drivers; low packaging value. |
| Stone Computers | SCCM/WDS/MDT packs; confirm access (may be customer-only). |

### Tier 3: industrial and mini-PC (mostly individual drivers)
Advantech, AAEON, ADLINK, ASRock Industrial, Axiomtek, NEXCOM, Vecow, Winmate, Posiflex, OnLogic, Getac,
Durabook/Twinhead, GMKtec, MINISFORUM, Beelink, GEEKOM.
Typically per-product pages with OS-specific zips, often JS/form-driven, no catalogue API. Use `static` provider
plus hardware-ID matching as best effort, with chipset-vendor/Microsoft Update Catalog fallback. Mini-PC brands
share a few chipset platforms, so platform-level sets can cover several models.

## 4. Open questions

- Does each vendor's terms permit automated download/redistribution? (Blocking per OEM.)
- Where is the curated catalogue hosted and updated (`OEMLinks.xml` pipeline or a new providers feed)?
- Gate low-confidence providers behind an "experimental" UI flag?
- OSDCloud/OSD, Modern Driver Management, Microsoft Update Catalog: optional fallback sources only, no hard runtime dependency.
