# Security Policy

## Supported Versions

This fork follows the upstream Driver Automation Tool 10.x release line. Fork-specific maintenance
changes are supported on the default branch only.

| Version | Supported          |
| ------- | ------------------ |
| 10.x.x  | :white_check_mark: |
| < 10.0  | :x:                |

## Reporting a Vulnerability

For vulnerabilities in the upstream Driver Automation Tool product, follow the
[upstream security policy](https://github.com/maurice-daly/DriverAutomationTool/security/policy)
or report them to `maurice.daly@outlook.com`.

For vulnerabilities introduced by this fork's maintenance changes, use
[private vulnerability reporting](https://github.com/vartaxe/DriverAutomationTool/security/advisories/new).
Do not disclose an unpatched vulnerability in a public issue or discussion.

No response or remediation SLA is provided, in line with the upstream EULA.

## Installer malware scanning and false positives

The installer workflow pins the SHA256 of bundled third-party binaries and scans the built MSI
with Microsoft Defender and, when configured, VirusTotal. A flagged build keeps its MSI as a
workflow artifact for review and does not proceed to signing.

If a scan flags the MSI:

1. Identify the file and engines involved, and confirm the file matches the official upstream release hash.
2. Treat a Defender detection, or several major engines naming a specific malware family, as real and stop the release.
3. Treat one or two generic heuristic detections as likely false positives. Submit the file to the vendor
   (Microsoft: https://www.microsoft.com/wdsi/filesubmission) and record the hash, report link and submission ID here.
4. Replace or update bundled binaries and their pinned hashes in `.github/workflows/build-installer.yml` when upstream publishes a clean release.

Known false positives: none recorded.
