#Requires -Version 5.1
<#
.SYNOPSIS
    Console presentation and logging helpers for Driver Automation Tool.
.DESCRIPTION
    Provides PS 5.1-safe startup, pre-flight, progress, and summary output.
#>

try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$Script:DATLogFile = $null
$Script:Esc = [char]27

function Initialize-DATConsoleVT {
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($PSVersionTable.PSVersion.Major -ge 7) { return $true }
    if ($Host.UI.SupportsVirtualTerminal) { return $true }
    try {
        $sig = @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
'@
        $win32 = Add-Type -MemberDefinition $sig -Name "DATConsoleVT" -Namespace "Win32" -PassThru -ErrorAction Stop
        $handle = $win32::GetStdHandle(-11)
        $mode = 0
        if ($win32::GetConsoleMode($handle, [ref]$mode)) {
            if ($win32::SetConsoleMode($handle, ($mode -bor 0x0004))) { return $true }
        }
    } catch { }
    return $false
}

$Script:UseAnsi = Initialize-DATConsoleVT
$Script:DATTheme = if ($Script:UseAnsi) {
    @{
        Cyan = "$($Script:Esc)[38;2;56;189;248m"; Border = "$($Script:Esc)[38;2;71;85;105m"
        Label = "$($Script:Esc)[38;2;148;163;184m"; Val = "$($Script:Esc)[38;2;241;245;249m"
        Green = "$($Script:Esc)[38;2;74;222;128m"; Amber = "$($Script:Esc)[38;2;251;191;36m"
        Red = "$($Script:Esc)[38;2;248;113;113m"; Bold = "$($Script:Esc)[1m"; Reset = "$($Script:Esc)[0m"
    }
} else {
    @{ Cyan = ''; Border = ''; Label = ''; Val = ''; Green = ''; Amber = ''; Red = ''; Bold = ''; Reset = '' }
}

function Remove-DATAnsi {
    param([AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { return '' }
    return ($Text -replace "$([char]27)\[[0-9;]*m", '')
}

function Truncate-DATText {
    param([AllowNull()][object]$Value, [Parameter(Mandatory)][int]$Width)
    $text = if ($null -eq $Value) { '' } else { [string]$Value }
    if ($text.Length -le $Width) { return $text }
    if ($Width -le 1) { return $text.Substring(0, [Math]::Max(0, $Width)) }
    return $text.Substring(0, $Width - 1) + '…'
}

function Set-DATLogPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $parent = Split-Path -Path $Path -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -Path $parent -ItemType Directory -Force | Out-Null
    }
    $Script:DATLogFile = $Path
}

function Write-DATCMTraceEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet(1,2,3)][int]$Severity = 1,
        [string]$Component = 'DriverAutomationTool',
        [string]$LogPath = $Script:DATLogFile
    )
    if ([string]::IsNullOrEmpty($LogPath)) { return }
    try {
        $parent = Split-Path -Path $LogPath -Parent
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -Path $parent -ItemType Directory -Force | Out-Null
        }
        if ((Test-Path -LiteralPath $LogPath) -and ((Get-Item -LiteralPath $LogPath).Length -ge 1MB)) {
            for ($i = 4; $i -ge 1; $i--) {
                $old = "$LogPath.$i.bak"; $new = "$LogPath.$($i + 1).bak"
                if (Test-Path -LiteralPath $old) { Move-Item -LiteralPath $old -Destination $new -Force }
            }
            Move-Item -LiteralPath $LogPath -Destination "$LogPath.1.bak" -Force
        }
        $now = Get-Date
        $timeStr = $now.ToString('HH:mm:ss.fff')
        $bias = [System.TimeZoneInfo]::Local.GetUtcOffset($now).TotalMinutes
        $biasSign = if ($bias -ge 0) { '+' } else { '-' }
        $formattedTime = "$timeStr$biasSign$([Math]::Abs([int]$bias))"
        $dateStr = $now.ToString('MM-dd-yyyy')
        $context = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        $threadId = [System.Threading.Thread]::CurrentThread.ManagedThreadId
        $safeMessage = ($Message -replace ']]>', '] ] >')
        $xmlLine = "<![LOG[$safeMessage]LOG]!><time=`"$formattedTime`" date=`"$dateStr`" component=`"$Component`" context=`"$context`" type=`"$Severity`" thread=`"$threadId`" file=`"DAT.ConsoleUI.psm1`">"
        Add-Content -LiteralPath $LogPath -Value $xmlLine -Encoding UTF8
    } catch {
        Write-Warning "Could not write DAT console log '$LogPath': $($_.Exception.Message)"
    }
}

function Write-DATStep {
    [CmdletBinding()]
    param([Parameter(Mandatory)][int]$Step,[Parameter(Mandatory)][int]$Total,[Parameter(Mandatory)][string]$Title,[ValidateSet('Running','Complete','Warning','Failed')][string]$Status='Running')
    $branch = if ($Status -eq 'Failed' -or $Status -eq 'Warning' -or ($Step -eq $Total)) { '└─' } else { '├─' }
    $plain = " $branch [$Step/$Total] $Title ($Status)"
    Write-DATLog -Message "[${Step}/${Total}] $Title ($Status)" -Level $(if ($Status -eq 'Failed') {'Error'} elseif ($Status -eq 'Warning') {'Warn'} else {'Info'}) -NoConsole
    $t = $Script:DATTheme
    $color = if ($Status -eq 'Failed') { $t.Red } elseif ($Status -eq 'Warning') { $t.Amber } elseif ($Status -eq 'Complete') { $t.Green } else { $t.Cyan }
    if ($Script:UseAnsi) { Write-Host " $($t.Border)$branch$($t.Reset) [$Step/$Total] $($color)$Title$($t.Reset) $($t.Label)($Status)$($t.Reset)" }
    else { Write-Host $plain }
}

function Write-DATLog {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Message,[ValidateSet('Info','Warn','Error')][string]$Level='Info',[switch]$Last,[switch]$NoConsole)
    $severity = if ($Level -eq 'Warn') {2} elseif ($Level -eq 'Error') {3} else {1}
    $branch = if ($Last) {'└─'} else {'├─'}
    if (-not $NoConsole) {
        $prefix = " $branch "
        $plain = "$prefix$Message"
        if ($Script:UseAnsi) {
            $t = $Script:DATTheme
            $color = if ($Level -eq 'Error') {$t.Red} elseif ($Level -eq 'Warn') {$t.Amber} else {$t.Label}
            Write-Host "$($t.Border)$prefix$($t.Reset)$($color)$Message$($t.Reset)"
        } else { Write-Host $plain }
    }
    Write-DATCMTraceEntry -Message $Message -Severity $severity -Component 'DriverAutomationTool'
}

function Write-DATProgress {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Activity,[int]$PercentComplete,[switch]$Complete)
    $percent = [Math]::Max(0,[Math]::Min(100,$PercentComplete))
    if ($Complete) {$percent=100}
    $width=40
    $filled=[int][Math]::Floor(($percent/100)*$width)
    $plain = " $Activity $percent% [" + ('█'*$filled) + ('░'*($width-$filled)) + ']'
    if ([Console]::IsOutputRedirected -or -not [Environment]::UserInteractive) {
        Write-DATLog -Message "$Activity $percent%" -Level Info
        return
    }
    if ($Script:UseAnsi) {
        $t=$Script:DATTheme
        $line=" $($t.Label)$Activity$($t.Reset) $($t.Cyan)$percent%$($t.Reset) $($t.Cyan)"+('█'*$filled)+"$($t.Reset)$($t.Border)"+('░'*($width-$filled))+"$($t.Reset)"
        Write-Host "`r$line" -NoNewline
        if ($Complete) {Write-Host ''}
    } else {Write-Host "`r$plain" -NoNewline}
}

function Test-DATOEMReachability {
    [CmdletBinding()]
    param([string[]]$OEMs)
    $endpoints = @{
        HP='https://hp.com'; Dell='https://dell.com'; Lenovo='https://lenovo.com'
        Microsoft='https://www.microsoft.com'; Acer='https://acer.com'; ASUS='https://www.asus.com'
        Fujitsu='https://www.fujitsu.com'; Panasonic='https://www.panasonic.com'
    }
    $results=@{}
    foreach ($oem in @($OEMs)) {
        $endpoint=$endpoints[$oem]
        if ([string]::IsNullOrEmpty($endpoint)) {continue}
        try {
            $response=Invoke-WebRequest -Uri $endpoint -Method Head -TimeoutSec 3 -UseBasicParsing -ErrorAction Stop
            $results[$oem]=($response.StatusCode -ge 200 -and $response.StatusCode -lt 400)
        } catch {$results[$oem]=$false}
    }
    return $results
}

function Show-DATStartupScreen {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Config,[switch]$Headless,[switch]$SkipNetworkCheck)
    $t=if($Script:UseAnsi){$Script:DATTheme}else{
        @{ Border=''; Reset=''; Cyan=''; Bold=''; Amber=''; Green=''; Red=''; Label=''; Val='' }
    }
    $inner=78
    $isHeadless=$Headless.IsPresent -or -not [Environment]::UserInteractive -or [Console]::IsOutputRedirected
    $version=if($Config.Version){[string]$Config.Version}else{'10.5.9'}
    $title="  ⚙↗  DRIVER AUTOMATION TOOL  v$version"
    $badge=if($isHeadless){'[HEADLESS]'}else{' '}
    $titlePlain="$title$(' ' * [Math]::Max(1,$inner-$title.Length-$badge.Length))$badge"
    $frame=$t.Border
    Write-Host "  $frame╭$('─'*$inner)╮$($t.Reset)"
    if($Script:UseAnsi){
        Write-Host "  $frame│$($t.Reset)$($t.Cyan)$($t.Bold)$title$($t.Reset)$(' ' * [Math]::Max(1,$inner-$title.Length-$badge.Length))$(if($isHeadless){$t.Amber+$badge+$t.Reset}else{' '})$frame│$($t.Reset)"
    }else{Write-Host "  │$titlePlain│"}

    $elevation=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $adminText=if($elevation){'✔ Admin'}else{'✖ Not elevated'}
    $pwText="PS $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)"
    $curlText=if(Get-Command curl.exe -ErrorAction SilentlyContinue){'✔ curl.exe'}else{'✖ curl.exe'}
    $seven=$null
    $sevenCmd=Get-Command 7z.exe -ErrorAction SilentlyContinue
    if($sevenCmd){$sevenText='✔ 7-Zip'}elseif(Test-Path "$env:ProgramFiles\7-Zip\7z.exe"){$sevenText='✔ 7-Zip'}else{$sevenText='◌ DISM'}
    $temp=[string]$Config.TempStorage
    $drive=$null
    try{$drive=Get-PSDrive -Name ([IO.Path]::GetPathRoot($temp).Substring(0,1)) -ErrorAction Stop}catch{}
    $freeGb=if($drive){[Math]::Round($drive.Free/1GB,1)}else{$null}
    $diskText=if($null-ne$freeGb){$symbol=if($freeGb-ge20){'✔'}elseif($freeGb-ge5){'⚠'}else{'✖'}; "$symbol $freeGb GB"}else{'⚠ Unavailable'}
    $selected=@()
    if($Config.SelectedOEMs){$selected=@([string]$Config.SelectedOEMs -split '[,;]' | ForEach-Object{$_.Trim()}|Where-Object{$_})}
    if($SkipNetworkCheck){
        $networkText='○ Not checked'
    }else{
        $reach=Test-DATOEMReachability -OEMs $selected
        $online=@($reach.Values|Where-Object{$_}).Count
        $networkText=if($selected.Count-eq0){'○ No OEM selected'}elseif($online-eq$selected.Count){"✔ $online/$($selected.Count) OEMs"}else{"⚠ $online/$($selected.Count) OEMs"}
    }

    $checks=@(
        @('Elevation',$adminText),
        @('PowerShell',$pwText),
        @('Binaries',$curlText),
        @('Archive',$sevenText),
        @('Storage',$diskText),
        @('Network',$networkText)
    )
    $cellWidth=[int](($inner-2)/3)
    for($row=0;$row -lt 2;$row++){
        $parts=@()
        for($col=0;$col -lt 3;$col++){
            $check=$checks[($row*3)+$col]
            $plain=" $($check[0]): $($check[1])"
            $plain=Truncate-DATText -Value $plain -Width $cellWidth
            $plain=$plain.PadRight($cellWidth)
            $parts+= $plain
        }
        $line=($parts -join '').PadRight($inner)
        if($Script:UseAnsi){Write-Host "  $frame│$($t.Reset)$line$frame│$($t.Reset)"}
        else{Write-Host "  │$line│"}
    }

    if($selected.Count -gt 0 -and ($selected -contains 'HP')){
        $hpStatus='✖ HPCMSL Missing'
        $hpColor=$t.Red
        try{
            if(Get-Command Get-DATHPCMSLModule -ErrorAction SilentlyContinue){
                $hpInfo=Get-DATHPCMSLModule
                if($hpInfo.Module){$hpStatus="✔ HPCMSL $($hpInfo.Version)";$hpColor=$t.Green}
                elseif(@($hpInfo.Excluded).Count -gt 0){$hpStatus='⚠ HPCMSL (User scope only)';$hpColor=$t.Amber}
            }else{
                $hp=Get-Module -ListAvailable -Name HPCMSL -ErrorAction SilentlyContinue|Select-Object -First 1
                if($hp){
                    $hpBase=[string]$hp.ModuleBase
                    $allUsersRoots=@(
                        (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules'),
                        (Join-Path $env:ProgramFiles 'PowerShell\Modules'),
                        (Join-Path $env:ProgramData 'WindowsPowerShell\Modules')
                    )
                    $isAllUsers=$false
                    foreach($root in $allUsersRoots){
                        if(-not [string]::IsNullOrEmpty($root)-and $hpBase.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){$isAllUsers=$true;break}
                    }
                    if($isAllUsers){$hpStatus="✔ HPCMSL $($hp.Version)";$hpColor=$t.Green}
                    else{$hpStatus='⚠ HPCMSL (User scope only)';$hpColor=$t.Amber}
                }
            }
        }catch{}
        if($Script:UseAnsi){Write-Host "  $frame│$($t.Reset) HP CMSL: $($hpColor)$hpStatus$($t.Reset)$(' '*[Math]::Max(1,$inner-10-$hpStatus.Length))$frame│$($t.Reset)"}
        else{Write-Host "  │ HP CMSL: $hpStatus $(" "*[Math]::Max(1,$inner-10-$hpStatus.Length))│"}
    }

    Write-Host "  $frame├$('─'*$inner)┤$($t.Reset)"
    $legend=' ● supplied  ○ false  ◌ unavailable'
    Write-Host "  $frame│$($t.Reset)$($legend.PadRight($inner))$frame│$($t.Reset)"
    $sections=@(
        @{Name='Environment & Paths';Keys=@('RegistryPath','SiteServer','TempStorage','PkgStorage','Telemetry','CleanOnExit')},
        @{Name='Target Hardware & Platform';Keys=@('SelectedOEMs','ModelCount','OS','Architecture','Platform','PackageType')},
        @{Name='Packaging & Engine';Keys=@('WIMEngine','DISMCompress','ChunkSize','ParallelUps','BinaryDiff','DellLogoAction','DownloadExtract')},
        @{Name='Network & Downloads';Keys=@('CURLMode','CURLSource','ProxyMode','HPDownloads','TeamsEnabled','MaintenanceEnabled','DisableRestart')}
    )
    foreach($section in $sections){
        $heading=" $($section.Name)"
        if($Script:UseAnsi){Write-Host "  $frame│$($t.Reset)$($t.Cyan)$heading$($t.Reset)$(' '*[Math]::Max(1,$inner-$heading.Length))$frame│$($t.Reset)"}
        else{Write-Host "  │$heading$(' '*[Math]::Max(1,$inner-$heading.Length))│"}
        foreach($key in $section.Keys){
            $hasValue=$Config.ContainsKey($key) -and $null -ne $Config[$key] -and -not [string]::IsNullOrWhiteSpace([string]$Config[$key])
            $value=if($hasValue){[string]$Config[$key]}else{'(unavailable)'}
            $indicator=if(-not $hasValue){'◌'}elseif($Config[$key] -is [bool] -and -not $Config[$key]){'○'}else{'●'}
            $plainKey=("  $indicator $key").PadRight(24)
            $value=(Truncate-DATText -Value $value -Width 51).PadRight(51)
            $line=("$plainKey $value").PadRight($inner)
            if($Script:UseAnsi){Write-Host "  $frame│$($t.Reset)$($t.Label)$plainKey$($t.Reset) $($t.Val)$value$($t.Reset)$(' '*($inner-76))$frame│$($t.Reset)"}
            else{Write-Host "  │$line│"}
        }
    }
    Write-Host "  $frame╰$('─'*$inner)╯$($t.Reset)"
    Write-Host ''
}

function ConvertTo-DATBuildSummaryResults {
    <#
    .SYNOPSIS
        Converts recorded model outcomes into console summary rows.
    .DESCRIPTION
        Preserves the driver and BIOS statuses reported by the build engine.
    .PARAMETER Results
        Per-model outcome rows from the current build.
    .OUTPUTS
        System.Object[]
    .EXAMPLE
        ConvertTo-DATBuildSummaryResults -Results $modelResults
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results)

    foreach ($result in $Results) {
        $driver = [string]$result.DriverStatus
        $bios = [string]$result.BIOSStatus
        $statuses = @(@($driver, $bios) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $type = if ($driver -and $bios) { 'Drivers/BIOS' } elseif ($driver) { 'Drivers' } elseif ($bios) { 'BIOS' } else { 'Unknown' }
        $status = if ($driver -and $bios) { "D:$driver B:$bios" } elseif ($driver) { $driver } elseif ($bios) { $bios } else { 'Not recorded' }
        $unknown = @($statuses | Where-Object { $_ -notin @('Updated', 'Current', 'N/A', 'No update', 'Retained', 'Incomplete', 'Partial', 'Failed') })
        $outcome = if ($statuses -contains 'Failed') { 'Failed' }
                   elseif ($statuses -contains 'Incomplete' -or $statuses -contains 'Partial' -or -not [string]::IsNullOrWhiteSpace([string]$result.Warning)) { 'Warning' }
                   elseif ($unknown.Count -gt 0 -or $statuses.Count -eq 0) { 'Other' }
                   elseif ($statuses -contains 'Updated') { 'Built' }
                   elseif ($statuses -contains 'Current' -and @($statuses | Where-Object { $_ -notin @('Current', 'N/A') }).Count -eq 0) { 'Up-to-date' }
                   else { 'Other' }
        [PSCustomObject]@{
            Model = [string]$result.Model
            OEM = [string]$result.OEM
            Type = $type
            Status = $status
            Outcome = $outcome
            DriverStatus = $driver
            BIOSStatus = $bios
            Warning = [string]$result.Warning
        }
    }
}

function Show-DATBuildSummary {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results,[Parameter(Mandatory)][TimeSpan]$TotalDuration,[switch]$PassThru,[switch]$AsJson)
    $t=$Script:DATTheme;$inner=78
    $built=0; $skipped=0; $failed=0; $warnings=0; $other=0
    foreach ($result in $Results) {
        $outcome = if ($result.PSObject.Properties['Outcome']) { [string]$result.Outcome } else { [string]$result.Status }
        switch ($outcome) {
            { $_ -in @('Success', 'Built', 'Complete', 'Completed', 'Updated') } { $built++; break }
            { $_ -in @('Skipped', 'Up-to-date', 'Current') } { $skipped++; break }
            { $_ -in @('Failed', 'Error', 'Aborted') } { $failed++; break }
            { $_ -in @('Warning', 'Incomplete', 'Partial') } { $warnings++; break }
            default { $other++ }
        }
    }
    $summary=[PSCustomObject]@{TotalModels=$Results.Count;Built=$built;Skipped=$skipped;Failed=$failed;Warnings=$warnings;Other=$other;DurationSec=[Math]::Round($TotalDuration.TotalSeconds,1);Results=@($Results)}
    if($AsJson){Write-Output ($summary|ConvertTo-Json -Depth 5 -Compress);return}
    if($PassThru){Write-Output $summary;return}
    Write-Host "  $($t.Border)╭$('─'*$inner)╮$($t.Reset)"
    foreach($result in $Results){
        $model=Truncate-DATText -Value $result.Model -Width 36
        $type=Truncate-DATText -Value $result.Type -Width 12
        $status=Truncate-DATText -Value $result.Status -Width ($inner - 51)
        $plain=" $($model.PadRight(36)) $($type.PadRight(12)) $status"
        $plain=$plain.PadRight($inner)
        if($Script:UseAnsi){Write-Host "  $($t.Border)│$($t.Reset)$($t.Val)$plain$($t.Reset)$($t.Border)│$($t.Reset)"}
        else{Write-Host "  │$plain│"}
    }
    $tally=" ✔ $built Built  ○ $skipped Current  ✖ $failed Failed  ⚠ $warnings Warning  $other Other"
    $tally=Truncate-DATText -Value $tally -Width $inner
    $tally=$tally.PadRight($inner)
    Write-Host "  $($t.Border)├$('─'*$inner)┤$($t.Reset)"
    Write-Host "  $($t.Border)│$($t.Reset)$tally$($t.Border)│$($t.Reset)"
    Write-Host "  $($t.Border)╰$('─'*$inner)╯$($t.Reset)"
}

Export-ModuleMember -Function @(
    'Set-DATLogPath','Show-DATStartupScreen','Write-DATStep','Write-DATLog','Write-DATProgress','ConvertTo-DATBuildSummaryResults','Show-DATBuildSummary'
)
