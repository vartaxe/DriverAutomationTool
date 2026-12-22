# MSI release and validation notes

The MSI `ProductVersion` is derived from the DAT module manifest's numeric
`MAJOR.MINOR.PATCH` version. A SemVer prerelease or build-metadata suffix does
not change that MSI version. Consequently, prerelease tags sharing the same
numeric version can produce MSIs with the same `ProductVersion`; Windows
Installer may not treat one such prerelease as an upgrade to another. Do not
rely on same-version prerelease upgrades without verifying the actual installer
behavior.

The regression tests validate version resolution and release-tag classification,
not Windows Installer servicing. Before relying on a release, test real MSI
installation, upgrade, and uninstall behavior on a disposable Windows system.
Include upgrades between prereleases with the same numeric version and from a
prerelease to the corresponding stable version.

Installer-related pull requests build an unsigned MSI on GitHub-hosted Windows
runners. They do not invoke VirusTotal or SignPath or publish a release. The
uploaded unsigned artifact is untrusted PR output and is not a release.
The guards in a pull request's workflow cannot defend against someone who can
modify that workflow and is trusted to run same-repository workflows with
secrets. Protect workflow changes and restrict that access; fork pull requests
receive GitHub's reduced token permissions and no repository secrets by default.
