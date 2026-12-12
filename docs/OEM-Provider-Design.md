# Design: Extensible OEM Providers and Feasibility Assessment

Status: proposal. No code changes. Feasibility ratings come from general knowledge of each vendor's public
download model and are **unverified**. Each OEM needs a hands-on spike (URL stability, redistribution/ToS,
SMBIOS-to-model mapping) before any commitment.

## 1. Current state

- OEM endpoints live in `Data/OEMLinks.xml` (`<Manufacturer><Link Type=... URL=.../>`), loaded by `Get-DATOEMSources`.
- Per-OEM logic (catalogue parsing, model lookup, download) is hardcoded in `DriverAutomationToolCore.psm1`
  (`Get-DATOEMModelInfo`, `Get-DATOEMDownloadLinks`, `Invoke-DATOEMDownloadModule`, `Invoke-DATFujitsuDownload`, ...)
  and in UI bindings (`UI/MainApplication.ps1`).
- DAT API catalogue mode defaults to enabled and loads models via `Get-DATDriverCatalog`, bypassing individual
  OEM sources. When disabled, model loading uses those individual sources.
- INF validation, version tracking, WIM packaging and ConfigMgr/MDM/Intune/standalone WIM output can largely be
  reused; download verification and extraction need provider-aware integration before that pipeline.

## 2. Proposed architecture

A **provider contract**: a new OEM can use a data file and, where needed, an adapter when existing acquisition
and extraction strategies suffice. A new extraction method also requires a trusted strategy implementation.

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
  "package": { "format": "zip | exe-sfx | cab | msi | 7z", "extractionStrategy": "registered-strategy-id" },
  "trustedPublishers": ["vetted publisher CN"],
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

Common record: `Manufacturer, Model, SystemSKU[], BaseBoard[], OS, OSBuild, Arch, Version, ReleaseDate, Url[], Hash, HashMethod, Size, PackageFormat, PackageRole, ProviderId, ExtractionStrategy`.

Zero-code generic providers are restricted to `static` and `json` catalogues already in the common record schema.
The definition above is illustrative, not a mapping language: vendor-specific JSON, XML, HTML and CAB catalogues
require an in-module adapter to select records and fields, including the inner file for CABs, and normalise them.
Authentication, APIs and other nonstandard acquisition also require an adapter. Additional generic formats or
declarative selectors would require a separately designed and tested extension.

In DAT API mode, keep `Get-DATDriverCatalog` and merge its normalized records with records from enabled providers
before the existing OS/architecture filtering and grid-row construction. Adapt provider records to the grid and
carry their provider identity and package metadata through selection to download and extraction. For exact
duplicates, the DAT API record wins; identify duplicates by canonical manufacturer, model or stable hardware
identifier, OS/build, architecture, package role and version. Keep different versions or applicability separate;
do not combine fields from competing records. If identity is ambiguous, keep both with their sources visible.
If the API is unavailable, report the failure and show successfully loaded provider records rather than silently
claiming a complete catalogue. In individual-source mode, retain existing OEM sources and merge enabled providers
at the same normalized boundary, giving existing OEM records precedence for exact duplicates. The manufacturer
selector must expose enabled providers in both modes.

### 2.3 Pipeline and extraction boundary

Provider-aware download and extraction → INF validation → version tracking → WIM packaging → ConfigMgr / MDM /
Intune / standalone WIM. Provider URLs must pass the existing host allow-list approach (cf.
`Test-DATAcerDownloadUri`); each provider declares its allowed hosts.

The initial migration must introduce a provider-aware extraction boundary that dispatches the verified package
using a registered, trusted extraction strategy and returns a staging directory to the existing pipeline. Preserve
existing OEM EXE behavior with parity tests. The current extractor handles EXE/ZIP/CAB/MSI, with OEM-specific EXE
switches, but has no `.7z` branch; implement and test a safe 7z strategy before enabling that format. New EXE
methods need a registered implementation, not arbitrary commands or switches supplied by catalogue data. Reject
unsupported strategies and unsafe archive paths rather than continuing with an empty or partial staging directory.

### 2.4 Matching strategy

1. Normalise `Win32_ComputerSystem.Manufacturer` via provider `aliases`.
2. Match in per-provider key order: SystemSKU → BaseBoardProduct → Model → SystemFamily.
3. Fallback for unsupported models: hardware-ID matching against INFs from a family pack (individual acquisition),
   or Microsoft Update Catalog.
4. Cache matches with the catalogue version for deterministic reruns.

### 2.5 WinPE drivers

Separate packaging path. Prefer a vendor's WinPE pack, but validate its applicability too. If no NIC/storage
subset exists, select extracted `Net`, `SCSIAdapter` and `HDC` INFs only when their hardware IDs match the
target NICs or storage controllers. Include `System` INFs only for explicitly required dependencies of those
matched controllers, not the entire class. Validate each selected driver and dependency against the target WinPE
architecture and build, including required components; a full-Windows driver is not automatically WinPE-compatible.
If hardware IDs, dependencies or compatibility cannot be established, report the gap and do not claim a complete
or compatible WinPE pack.

### 2.6 Delivery phases

1. Schema, loader, validator, unit-tested `static` + `json` generic providers, both model-loading modes and
   provider-aware download/extraction; move one existing OEM onto it with parity tests. Cover duplicate
   precedence and API failure, normalization, extraction dispatch and unsafe paths, trusted hashes and publisher
   rejection, and WinPE hardware/architecture/build/dependency filtering before enabling those paths.
2. Pilot adapters for Tier 1 (section 3).
3. Expand UI presentation and provider management beyond the manufacturer selection required in phase 1.
4. Tier 2/3 as spikes confirm.

### 2.7 Security

Require a trusted published SHA-256, or complete Authenticode validation against vetted provider publisher CNs.
Provider publisher metadata must be reviewed and distributed through the trusted provider-definition channel, not
supplied by the downloaded catalogue; pass it to `Test-DATFileSignature -AllowedPublishers` rather than relying
on its fixed default list. Preserve its complete archive-member validation and reject packages it cannot verify.
MD5 and a first-download hash alone do not establish authenticity. Record a SHA-256 pin only after one of the
trusted checks succeeds; a pin does not replace authenticity checks for later downloads. Fail closed if neither
verification path succeeds.

Use HTTPS only; no credentials in provider files (DPAPI machine-scope for tokens); check extraction for path
traversal. Provider files are data only and versioned/signed with `OEMLinks.xml`; adapters ship in-module so
catalogue updates cannot deliver code.

## 3. Per-OEM feasibility (unverified; spike required)

**A** = published pack/catalogue, likely automatable; **B** = per-model downloads, scrape or curated list;
**C** = no packs, login or dynamic pages; individual-driver or manual only.

### Tier 1: first spikes
| OEM | Source | Rating | Notes |
|---|---|---|---|
| Wortmann TERRA | SCCM driver packages | A/B | Per-model packages; HTML adapter or curated `static` list. |
| H3C | MDT/SCCM deployment packs | B | Confirm client-device coverage and portal access. |
| Elo | Computer Driver Packs | B | Few models; curated `static` list. |
| Framework | Windows driver bundles | A/B | Bundles per laptop generation; family-level match. |
| Beckhoff | IPC driver repository | B | Archives by IPC series. |
| Siemens SIMATIC IPC | Support portal | B/C | Verify link; often support-ID pages. |
| Kontron | Product downloads | B | Per-product pages; scrape or curated. |

### Tier 2: alternative mechanisms
| OEM | Notes |
|---|---|
| Dynabook | Deployment Driver Catalog: check for machine-readable form; an adapter is needed unless it uses the common schema. |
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
