$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Import-Module Microsoft.PowerShell.Utility
Import-Module Microsoft.PowerShell.Management
. (Join-Path $repoRoot 'installer\Invoke-MsiDefenderScan.ps1')
$actualRepair = ${function:Invoke-DefenderWmiSchemaRepair}

function Get-MpComputerStatus { [CmdletBinding()]param() return [pscustomobject]@{ AntivirusEnabled = $script:enabled } }
function Update-MpSignature {
    [CmdletBinding()]param()
    if ($script:updateFails) { throw 'signature update failed' }
}
function Test-Path { [CmdletBinding()]param($LiteralPath, $PathType) return $script:fileExists }
function Get-FileHash {
    [CmdletBinding()]param($LiteralPath, $Algorithm)
    $script:hashCalls++
    if ($script:hashChanged -and $script:hashCalls -gt 1) { return [pscustomobject]@{ Hash = 'changed' } }
    return [pscustomobject]@{ Hash = 'original' }
}
function Start-MpScan {
    [CmdletBinding()]param($ScanType, $ScanPath)
    if ($ScanType -ne 'CustomScan' -or $ScanPath -ne 'C:\mock\package.msi') {
        throw 'unexpected scan target or type'
    }
    $script:scanCalls++
    $id = $script:scanErrors[$script:scanCalls - 1]
    if ($id) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new('simulated scan failure'), $id,
            [System.Management.Automation.ErrorCategory]::NotSpecified, $null
        )
        throw $errorRecord
    }
}
function Get-MpThreatDetection {
    [CmdletBinding()]param()
    $script:threatCalls++
    if ($script:threatFails) { throw 'threat query failed' }
    if ($script:detected) { return [pscustomobject]@{ Resources = @('file:C:\mock\package.msi') } }
}
function Invoke-DefenderWmiSchemaRepair {
    $script:repairCalls++
    if ($script:repairFails) { throw 'schema repair failed' }
}
function Reset-Mocks {
    $script:enabled = $true
    $script:fileExists = $true
    $script:hashChanged = $false
    $script:updateFails = $false
    $script:scanErrors = @('', '')
    $script:repairFails = $false
    $script:threatFails = $false
    $script:detected = $false
    $script:scanCalls = 0
    $script:repairCalls = 0
    $script:threatCalls = 0
    $script:hashCalls = 0
}
function Assert-Equal {
    param ($Actual, $Expected, [string]$Description)
    if ($Actual -ne $Expected) { throw "FAILED: $Description (expected '$Expected', got '$Actual')" }
    Write-Host "PASS: $Description"
}
function Assert-Failure {
    param ([scriptblock]$Action, [string]$Message, [string]$Description)
    try { & $Action | Out-Null } catch {
        if ($_.Exception.Message -notlike "*$Message*") { throw "FAILED: $Description ($($_.Exception.Message))" }
        Write-Host "PASS: $Description"
        return
    }
    throw "FAILED: $Description did not fail"
}

$path = 'C:\mock\package.msi'
$providerError = 'HRESULT 0x80041013,Start-MpScan'
Reset-Mocks
Invoke-MsiDefenderScan -Path $path
Assert-Equal $script:scanCalls 1 'clean scan runs once'
Assert-Equal $script:repairCalls 0 'clean scan never repairs'
Assert-Equal $script:threatCalls 1 'clean scan requires threat history'

Reset-Mocks
$script:scanErrors = @($providerError, '')
Invoke-MsiDefenderScan -Path $path
Assert-Equal $script:scanCalls 2 'provider failure retries the scan once'
Assert-Equal $script:repairCalls 1 'provider failure attempts one repair'
Assert-Equal $script:threatCalls 1 'repaired scan still requires threat history'

Reset-Mocks
$script:scanErrors = @($providerError, '')
$script:detected = $true
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'reported a threat' 'repair cannot hide a detected threat'

Reset-Mocks
$script:scanErrors = @('different error', '')
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'repair was not attempted' 'other scan errors fail closed'
Assert-Equal $script:repairCalls 0 'other errors never trigger repair'
Assert-Equal $script:threatCalls 0 'failed scan cannot pass via threat history'

Reset-Mocks
$script:scanErrors = @($providerError, $providerError)
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'scan failed after schema repair' 'retry failure fails closed'
Assert-Equal $script:repairCalls 1 'retry failure never causes a second repair'
Assert-Equal $script:threatCalls 0 'failed retry never queries threat history as a substitute'

Reset-Mocks
$script:scanErrors = @($providerError, '')
$script:repairFails = $true
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'schema repair failed' 'repair error fails closed'
Assert-Equal $script:scanCalls 1 'repair failure does not allow retry or success'

Reset-Mocks
$script:detected = $true
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'reported a threat' 'detected malware fails closed'

Reset-Mocks
$script:threatFails = $true
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'threat query failed' 'threat query failure fails closed'

Reset-Mocks
$script:hashChanged = $true
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'disappeared or changed' 'modified MSI fails closed'

Reset-Mocks
$script:updateFails = $true
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'signature update failed' 'signature update failure fails closed'
Assert-Equal $script:scanCalls 0 'signature update failure prevents scan'

Reset-Mocks
$script:enabled = $false
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'not available' 'disabled antivirus fails closed'

Reset-Mocks
$script:fileExists = $false
Assert-Failure { Invoke-MsiDefenderScan -Path $path } 'MSI to scan was not found' 'missing MSI fails closed'
Assert-Equal $script:scanCalls 0 'missing MSI prevents scan'

Reset-Mocks
$previousActions = $env:GITHUB_ACTIONS
$previousRunner = $env:RUNNER_ENVIRONMENT
try {
    $env:GITHUB_ACTIONS = 'false'
    $env:RUNNER_ENVIRONMENT = 'self-hosted'
    Assert-Failure { & $actualRepair } 'restricted to GitHub-hosted' 'repair refuses a non-hosted environment'
    $env:GITHUB_ACTIONS = 'true'
    Assert-Failure { & $actualRepair } 'restricted to GitHub-hosted' 'repair refuses a self-hosted runner'
    $env:GITHUB_ACTIONS = 'false'
    $env:RUNNER_ENVIRONMENT = 'github-hosted'
    Assert-Failure { & $actualRepair } 'restricted to GitHub-hosted' 'repair refuses execution outside GitHub Actions'

    function Get-ChildItem {
        [CmdletBinding()]param($LiteralPath, [switch]$Directory)
        return [pscustomobject]@{ Name = '4.18.1.1'; FullName = 'C:\mock\4.18.1.1' }
    }
    function Get-AuthenticodeSignature {
        [CmdletBinding()]param($LiteralPath)
        return $script:signature
    }
    $env:GITHUB_ACTIONS = 'true'
    $env:RUNNER_ENVIRONMENT = 'github-hosted'
    $script:signature = [pscustomobject]@{
        Status = 'NotSigned'
        SignerCertificate = $null
    }
    Assert-Failure { & $actualRepair } 'invalid or unexpected signature' 'repair refuses an unsigned executable'
    $script:signature = [pscustomobject]@{
        Status = 'Valid'
        SignerCertificate = [pscustomobject]@{ Subject = 'CN=Other Publisher, O=Other Company' }
    }
    Assert-Failure { & $actualRepair } 'invalid or unexpected signature' 'repair refuses a non-Microsoft signer'
} finally {
    $env:GITHUB_ACTIONS = $previousActions
    $env:RUNNER_ENVIRONMENT = $previousRunner
}

$workflow = Get-Content -LiteralPath (Join-Path $repoRoot '.github\workflows\build-installer.yml') -Raw
if (-not $workflow.Contains('run: .\installer\Invoke-MsiDefenderScan.ps1') -or
    $workflow.IndexOf('name: Scan MSI with Microsoft Defender') -ge $workflow.IndexOf('name: Smoke test MSI install and uninstall')) {
    throw 'FAILED: smoke test must remain after the Defender scan gate'
}
Write-Host 'PASS: workflow retains the Defender gate before the smoke test'
Write-Host 'Defender scan regression harness completed without invoking Defender or changing its settings.'
