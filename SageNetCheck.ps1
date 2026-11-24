#requires -Version 5.1
<#
    SageNetCheck.ps1 - one-click network / shared-folder / Sage diagnostics
    -----------------------------------------------------------------------
    Start it with Run-SageNetCheck.bat (double-click). Admin rights are NOT needed,
    and it should run as the normal user so it can see that user's mapped drives.

    It checks: PC basics, network, firewall & antivirus, Windows services, SMB settings,
    server name/ping/port 445, shared folder read/write/speed, mapped drives, Sage
    (install, data folder, database ports) and internet access.

    Then it shows the user a very simple result page (opened in Edge) and creates a
    full PDF report for IT. The page's "Save report" button asks the user for a file
    name and folder, so they can send the PDF on WhatsApp or by email.
    Add -Detailed to see every check in the console window.
#>
[CmdletBinding()]
param(
    [string]$ConfigPath,
    [switch]$NoBrowser,
    [switch]$NoPause,
    [switch]$Detailed      # show every check in the console window (for IT)
)

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'
$ScriptVersion = '1.2.0'
$StartTime     = Get-Date
$Here          = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ConfigPath) { $ConfigPath = Join-Path $Here 'config.psd1' }

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

try { $Host.UI.RawUI.WindowTitle = 'Sage Network Check' } catch { }

# ----------------------------------------------------------------------------
#  Config
# ----------------------------------------------------------------------------
try {
    $Cfg = Import-PowerShellDataFile -Path $ConfigPath -ErrorAction Stop
} catch {
    Write-Host "ERROR: could not read the settings file $ConfigPath" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host 'Tip: check for a missing quote or a comma after the last item in a list.' -ForegroundColor Yellow
    if (-not $NoPause) { Read-Host 'Press Enter to close' }
    exit 1
}

function Cfg {
    param([string]$Name, $Default = $null)
    if ($Cfg.ContainsKey($Name) -and $null -ne $Cfg[$Name]) { return $Cfg[$Name] }
    return $Default
}

$CompanyName      = [string](Cfg 'CompanyName' '')
$SupportName      = [string](Cfg 'SupportName' 'IT Support')
$SupportEmail     = [string](Cfg 'SupportEmail' '')
$SupportWhatsApp  = [string](Cfg 'SupportWhatsApp' '')
$ServerName       = [string](Cfg 'ServerName' '')
$ServerIP         = [string](Cfg 'ServerIP' '')
$Shares           = @(@(Cfg 'Shares' @()) | Where-Object { $_ })
$ExpectedDrives   = Cfg 'ExpectedDrives' @{}
$WriteTest        = [bool](Cfg 'WriteTest' $true)
$SpeedTestMB      = [int](Cfg 'SpeedTestMB' 5)
$UsesGuest        = [bool](Cfg 'UsesGuestAccess' $false)
$SageName         = [string](Cfg 'SageProductName' 'Sage')
$SageDataPath     = [string](Cfg 'SageDataPath' '')
$SageMarker       = [string](Cfg 'SageMarkerFile' '')
$SageIniFolder    = [Environment]::ExpandEnvironmentVariables([string](Cfg 'SageIniFolder' '%ProgramData%\Sage\Peachtree'))
$SageIniPattern   = [string](Cfg 'SageIniPattern' 'peachtree*')
$SageExpectedPath = [string](Cfg 'SageExpectedDataPath' $SageDataPath)
$SageExePaths     = @(@(Cfg 'SageExePaths' @()) | Where-Object { $_ })
$SageProcs        = @(@(Cfg 'SageProcessNames' @()) | Where-Object { $_ })
$SageAppPattern   = [string](Cfg 'SageAppPattern' 'Sage')
$SagePorts        = @(@(Cfg 'SagePorts' @()) | Where-Object { $_ })
$SageLocalSvcs    = @(@(Cfg 'SageLocalServices' @()) | Where-Object { $_ })
$ExtraServices    = @(@(Cfg 'ExtraServices' @()) | Where-Object { $_ })
$InternetRequired = [bool](Cfg 'InternetRequired' $false)
$InternetHost     = [string](Cfg 'InternetTestHost' 'www.google.com')
$ReportUpload     = [string](Cfg 'ReportUploadPath' '')
$KeepReports      = [int](Cfg 'KeepReports' 20)
$LoginPrompt      = [string](Cfg 'LoginPrompt' 'Always')
$ServerUser       = [string](Cfg 'ServerUser' '')
$RememberLogin    = [bool](Cfg 'RememberLogin' $true)

# ----------------------------------------------------------------------------
#  Helpers
# ----------------------------------------------------------------------------
$S       = @{}   # shared state between checks
$Results = New-Object System.Collections.Generic.List[object]

$script:StepNo = 0
function Write-Section([string]$Title) {
    $script:StepNo++
    if ($Detailed) {
        Write-Host ''
        Write-Host ("== {0} " -f $Title).PadRight(70, '=') -ForegroundColor White
    } else {
        Write-Host ("   [{0}/9]  Checking {1}..." -f $script:StepNo, $Title) -ForegroundColor Gray
    }
}

function Add-Result {
    param(
        [Parameter(Position = 0)][string]$Id,
        [Parameter(Position = 1)][string]$Category,
        [Parameter(Position = 2)][string]$Name,
        [Parameter(Position = 3)][ValidateSet('pass', 'warn', 'fail', 'info', 'skip')][string]$Status,
        [Parameter(Position = 4)][string]$Detail = '',
        [Parameter(Position = 5)][string]$Fix = ''
    )
    $Results.Add([pscustomobject]@{
        id = $Id; category = $Category; name = $Name; status = $Status; detail = $Detail; fix = $Fix
    })
    $colour = switch ($Status) { 'pass' { 'Green' } 'warn' { 'Yellow' } 'fail' { 'Red' } 'info' { 'Cyan' } default { 'DarkGray' } }
    if ($Detailed) { Write-Host ('  [{0}] {1} - {2}' -f $Status.ToUpper().PadRight(4), $Name, $Detail) -ForegroundColor $colour }
}

function Get-InnerMessage($ErrRecord) {
    $e = $ErrRecord.Exception
    while ($e.InnerException) { $e = $e.InnerException }
    return ($e.Message -replace '\s+', ' ').Trim()
}

function Invoke-Check {
    param([string]$Category, [string]$Name, [scriptblock]$Block)
    try { & $Block }
    catch {
        Add-Result ('error-' + ($Name -replace '[^A-Za-z0-9]', '')) $Category $Name 'info' ('This check could not run: ' + (Get-InnerMessage $_))
    }
}

function Test-TcpPort {
    param([string]$TargetHost, [int]$Port, [int]$TimeoutMs = 3000)
    $client = New-Object System.Net.Sockets.TcpClient
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $iar = $client.BeginConnect($TargetHost, $Port, $null, $null)
        $done = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if (-not $done) {
            return [pscustomobject]@{ Open = $false; Ms = $sw.ElapsedMilliseconds; Refused = $false; Error = 'No reply (timed out)' }
        }
        try {
            $client.EndConnect($iar)
            return [pscustomobject]@{ Open = $true; Ms = $sw.ElapsedMilliseconds; Refused = $false; Error = '' }
        } catch {
            $m = Get-InnerMessage $_
            return [pscustomobject]@{ Open = $false; Ms = $sw.ElapsedMilliseconds; Refused = ($m -match 'refused'); Error = $m }
        }
    } catch {
        return [pscustomobject]@{ Open = $false; Ms = $sw.ElapsedMilliseconds; Refused = $false; Error = (Get-InnerMessage $_) }
    } finally {
        $client.Close()
    }
}

function Test-Ping {
    param([string]$Target, [int]$Count = 4, [int]$TimeoutMs = 1000)
    $ping  = New-Object System.Net.NetworkInformation.Ping
    $ok    = 0
    $times = New-Object System.Collections.Generic.List[long]
    $err   = ''
    for ($i = 0; $i -lt $Count; $i++) {
        try {
            $r = $ping.Send($Target, $TimeoutMs)
            if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $ok++; $times.Add($r.RoundtripTime) }
            else { $err = [string]$r.Status }
        } catch {
            $err = Get-InnerMessage $_
            break
        }
        if ($i -lt ($Count - 1)) { Start-Sleep -Milliseconds 150 }
    }
    $ping.Dispose()
    $avg = $null; $max = $null
    if ($times.Count -gt 0) {
        $m = $times | Measure-Object -Average -Maximum
        $avg = [math]::Round($m.Average, 1); $max = $m.Maximum
    }
    return [pscustomobject]@{
        Sent = $Count; Received = $ok; LossPct = [int](100 * ($Count - $ok) / $Count)
        AvgMs = $avg; MaxMs = $max; Error = $err
    }
}

function Test-SameSubnet([string]$IpA, [string]$IpB, [int]$Prefix) {
    try {
        $a = [Net.IPAddress]::Parse($IpA).GetAddressBytes(); [Array]::Reverse($a)
        $b = [Net.IPAddress]::Parse($IpB).GetAddressBytes(); [Array]::Reverse($b)
        $ia = [BitConverter]::ToUInt32($a, 0); $ib = [BitConverter]::ToUInt32($b, 0)
        if ($Prefix -le 0) { return $true }
        $mask = [uint32]([math]::Pow(2, 32) - [math]::Pow(2, 32 - $Prefix))
        return (($ia -band $mask) -eq ($ib -band $mask))
    } catch { return $null }
}

function Get-UncHost([string]$Path) {
    if ($Path -match '^\\\\([^\\]+)') { return $Matches[1] }
    return ''
}

function Get-SmbErrorHint([string]$Msg) {
    switch -Regex ($Msg) {
        'Multiple connections'                         { return 'Windows error 1219: this PC is already connected to the server with a DIFFERENT username. IT: disconnect all drives to that server (net use * /delete), then reconnect with ONE account only.' }
        'unauthenticated guest|guest access'           { return 'Windows is blocking guest (no-password) access to this share. Best fix: give the share a real username/password and save it in Credential Manager. Alternative (less secure): enable "insecure guest logons" by policy.' }
        'not authorized to log in from this station'   { return 'SMB signing mismatch. Newer Windows 11 (24H2) requires SMB signing; the server or NAS does not support it. IT: enable SMB signing on the server/NAS (preferred), or turn off "require signing" on this PC.' }
        'user name or password is incorrect|logon failure|unknown user name|bad password' { return 'Login to the server failed (wrong or changed password). Open Credential Manager > Windows Credentials, remove old entries for the server, then reconnect with the correct account.' }
        'password has expired|must be changed'        { return 'The Windows/server account password has expired. Change it, then reconnect.' }
        'account .*(locked|disabled)|locked out'       { return 'The user account is locked or disabled on the server/domain. IT must unlock or enable it.' }
        'trust relationship'                           { return 'This PC has lost its trust with the domain. IT must re-join the PC to the domain.' }
        'Access .*denied|access is denied'             { return 'The server refused access. Either this user has no permission on the share/folder, or Windows is using the wrong saved login. IT: check share + folder (NTFS) permissions; clear old logins in Credential Manager and reconnect.' }
        'network name cannot be found|network name was not found|bad network name' { return 'The server is reachable but this shared folder name does not exist (renamed, removed or not shared). IT: check the share name on the server.' }
        'network path was not found|network path cannot be found' { return 'Windows cannot find the server for file sharing. Check the server is on, the name/IP is correct and the server firewall allows "File and Printer Sharing".' }
        'no longer available|semaphore timeout|unexpected network error|network error' { return 'The connection dropped part-way. Usually an unstable network (loose cable, bad switch port, weak Wi-Fi) or the server going to sleep. Check cables and server power-saving settings.' }
        'clock|time difference|time skew'              { return 'The PC clock and server clock are too far apart. Fix the date/time on the PC (and server).' }
        default                                        { return 'Send this report to IT - the exact error above tells them what to look at.' }
    }
}

function Get-ServiceLevelResult {
    param([string]$SvcName, [string]$Label, [string]$Level)
    $svc = Get-Service -Name $SvcName -ErrorAction SilentlyContinue
    $id  = 'svc-' + $SvcName.ToLower()
    if (-not $svc) {
        if ($Level -eq 'fail') { Add-Result $id 'Services' $Label 'fail' "Service '$SvcName' is not installed on this PC." 'IT: install or repair the software that provides this service.' }
        else { Add-Result $id 'Services' $Label 'info' "Service '$SvcName' not found (not needed on all PCs)." }
        return
    }
    $start = ''
    try { $start = [string]$svc.StartType } catch { }
    if ($svc.Status -eq 'Running') {
        Add-Result $id 'Services' $Label 'pass' "Running (startup: $start)"
    } else {
        $fix = "Restart the PC. If it still does not start - IT (as admin): Start-Service $SvcName"
        if ($start -eq 'Disabled') { $fix = "This service has been DISABLED. IT (as admin): Set-Service $SvcName -StartupType Automatic; Start-Service $SvcName" }
        Add-Result $id 'Services' $Label $Level "$($svc.Status) (startup: $start)" $fix
        if ($SvcName -eq 'LanmanWorkstation') { $S.WorkstationDown = $true }
    }
}

# ----------------------------------------------------------------------------
#  Server sign-in helpers (pop-up + reconnect). The password is only held in
#  memory for the sign-in; it is never written to the screen, report or logs.
# ----------------------------------------------------------------------------
$NetSource = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class SncNet {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public class NETRESOURCE {
        public int dwScope = 0; public int dwType = 1; public int dwDisplayType = 0; public int dwUsage = 0;
        public string lpLocalName; public string lpRemoteName; public string lpComment; public string lpProvider;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct CREDENTIAL {
        public int Flags; public int Type; public string TargetName; public string Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public int CredentialBlobSize; public IntPtr CredentialBlob; public int Persist;
        public int AttributeCount; public IntPtr Attributes; public string TargetAlias; public string UserName;
    }
    [DllImport("mpr.dll", CharSet = CharSet.Unicode)]
    static extern int WNetAddConnection2(NETRESOURCE nr, string password, string user, int flags);
    [DllImport("mpr.dll", CharSet = CharSet.Unicode)]
    static extern int WNetCancelConnection2(string name, int flags, bool force);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredWrite(ref CREDENTIAL cred, int flags);

    public static int Connect(string remote, string local, string user, string password, bool persistent) {
        NETRESOURCE nr = new NETRESOURCE();
        nr.lpRemoteName = remote;
        nr.lpLocalName = String.IsNullOrEmpty(local) ? null : local;
        return WNetAddConnection2(nr, password, user, persistent ? 1 : 0);
    }
    // force = false: Windows refuses to drop a connection that has open files (protects Sage data)
    public static int Disconnect(string name, bool forgetMapping) {
        return WNetCancelConnection2(name, forgetMapping ? 1 : 0, false);
    }
    public static int SaveCredential(string target, string user, string password) {
        CREDENTIAL c = new CREDENTIAL();
        c.Type = 2; c.TargetName = target; c.UserName = user; c.Persist = 2;
        byte[] b = Encoding.Unicode.GetBytes(password);
        c.CredentialBlobSize = b.Length;
        c.CredentialBlob = Marshal.AllocCoTaskMem(Math.Max(b.Length, 2));
        try {
            Marshal.Copy(b, 0, c.CredentialBlob, b.Length);
            return CredWrite(ref c, 0) ? 0 : Marshal.GetLastWin32Error();
        } finally {
            Marshal.FreeCoTaskMem(c.CredentialBlob);
            Array.Clear(b, 0, b.Length);
        }
    }
}
'@

function Get-LoginErrorInfo([int]$Code) {
    $winMsg = ''
    try { $winMsg = (New-Object System.ComponentModel.Win32Exception($Code)).Message } catch { }
    $tipCaps = 'Check that Caps Lock is off, then run the check again and type the password carefully.'
    $tipAskIT = 'If you have forgotten the password, ask IT for it.'
    switch ($Code) {
        { $_ -in 1326, 86, 2202 } { return @{ User = 'The server password (or user name) was not accepted.'; Tips = @($tipCaps, $tipAskIT)
                                              Tech = "Wrong user name or password (error $Code). Check the account on the server; for a local server account the user name must be SERVER\user." } }
        1909 { return @{ User = 'Your server account is locked because of too many wrong passwords.'; Tips = @('Ask IT to unlock the account.')
                         Tech = 'Account locked out (error 1909). Unlock it on the server / domain.' } }
        1331 { return @{ User = 'Your server account has been switched off.'; Tips = @('Ask IT to switch the account back on.')
                         Tech = 'Account disabled (error 1331).' } }
        { $_ -in 1330, 1907 } { return @{ User = 'The server password has expired and must be changed.'; Tips = @('Ask IT to set a new password.')
                                         Tech = "Password expired / must change (error $Code). Uncheck 'password expires' for this service account or reset it." } }
        1219 { return @{ User = 'Windows is still holding an old connection to the server.'; Tips = @("Close $SageName and any File Explorer windows, then run the check again.", 'If that does not help, restart the computer and run the check again.')
                         Tech = 'Error 1219: another connection to the server with different credentials is still open (could not be closed). Close it with  net use * /delete  or restart the PC.' } }
        { $_ -in 2401, 2404 } { return @{ User = "Files on the server are still open, so the connection could not be refreshed."; Tips = @("Close $SageName, then run the check again.")
                                         Tech = "Error $Code`: open files on the existing connection - it was NOT forced closed to protect the Sage data." } }
        53   { return @{ User = "Your computer can't find the Sage server."; Tips = @('Ask a colleague if Sage works for them.')
                         Tech = 'Error 53: network path not found during sign-in.' } }
        67   { return @{ User = 'The Sage folder name on the server was not found.'; Tips = @('Please send this report to IT.')
                         Tech = 'Error 67: share name not found - check the share name in config.psd1 / on the server.' } }
        5    { return @{ User = 'You signed in, but this account is not allowed to open the Sage folder.'; Tips = @('Please send this report to IT.')
                         Tech = 'Error 5: access denied - give this account permission on the share and folder (NTFS).' } }
        1240 { return @{ User = 'The server refused the sign-in from this computer.'; Tips = @('Please send this report to IT.')
                         Tech = 'Error 1240 (not authorized from this station) - usually an SMB signing mismatch with the server/NAS.' } }
        1272 { return @{ User = 'The server refused the sign-in from this computer.'; Tips = @('Please send this report to IT.')
                         Tech = 'Error 1272: guest logon blocked. Use a real account on the server/NAS.' } }
        default { return @{ User = 'Signing in to the server did not work.'; Tips = @('Restart your computer, then run the check again.')
                            Tech = "Sign-in failed with error $Code ($winMsg)." } }
    }
}

function Invoke-ServerLogin {
    param([string]$User, [string]$Password, [bool]$Remember, [string[]]$LoginShares)
    if ($User -notmatch '[\\@]' -and $ServerName) { $User = "$ServerName\$User" }
    $hosts = @($ServerName, $ServerIP) + @($LoginShares | ForEach-Object { Get-UncHost $_ }) | Where-Object { $_ } | Select-Object -Unique
    $driveKeys = @()
    if ($ExpectedDrives -is [hashtable]) { $driveKeys = @($ExpectedDrives.Keys) }

    # 1) Close the old connections to this server (never forced - open files are protected)
    $busy = @()
    $conns = @(Get-CimInstance Win32_NetworkConnection -ErrorAction SilentlyContinue | Where-Object { $hosts -contains (Get-UncHost $_.RemoteName) })
    foreach ($c in $conns) {
        $name = if ($c.LocalName) { $c.LocalName } else { $c.RemoteName }
        $rc = [SncNet]::Disconnect($name, $false)
        if ($rc -eq 2401 -or $rc -eq 2404) { $busy += $name }
    }
    foreach ($sh in $LoginShares) { $null = [SncNet]::Disconnect($sh, $false) }
    foreach ($h in $hosts) { $null = [SncNet]::Disconnect(('\\' + $h + '\IPC$'), $false) }
    if ($busy.Count) { return @{ Ok = $false; Code = 2401; User = $User } }

    # 2) Sign in to the shared folder(s)
    $rc = [SncNet]::Connect($LoginShares[0], $null, $User, $Password, $false)
    if ($rc -ne 0) { return @{ Ok = $false; Code = $rc; User = $User } }
    foreach ($sh in ($LoginShares | Select-Object -Skip 1)) { $null = [SncNet]::Connect($sh, $null, $User, $Password, $false) }

    # 3) Re-map the drive letters (kept after restart)
    $mapped = @(); $notes = @()
    foreach ($k in $driveKeys) {
        $letter = ([string]$k).TrimEnd('\').ToUpper(); if ($letter -notmatch ':$') { $letter += ':' }
        $want = [string]$ExpectedDrives[$k]
        $null = [SncNet]::Disconnect($letter, $true)
        $rc = [SncNet]::Connect($want, $letter, $User, $Password, $true)
        if ($rc -eq 0) { $mapped += $letter }
        elseif ($rc -eq 85) { $notes += "drive $letter is already used by something else on this PC" }
        else { $notes += "drive $letter could not be mapped (error $rc)" }
    }

    # 4) Remember the login (Windows Credential Manager) so it reconnects after a restart
    $saved = $false
    if ($Remember) {
        $saved = $true
        foreach ($h in $hosts) { if ([SncNet]::SaveCredential($h, $User, $Password) -ne 0) { $saved = $false } }
    }
    return @{ Ok = $true; Code = 0; User = $User; Mapped = $mapped; Notes = $notes; Saved = $saved }
}

function Show-LoginDialog {
    param([string]$User, [bool]$Remember, [string]$ErrorText, [string]$Note)
    function New-Ctl([string]$Type, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H) {
        $c = New-Object ("System.Windows.Forms.$Type")
        $c.Text = $Text
        $c.Location = New-Object System.Drawing.Point($X, $Y)
        $c.Size = New-Object System.Drawing.Size($W, $H)
        return $c
    }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Sage connection check'
    $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.TopMost = $true; $f.ShowInTaskbar = $true
    $f.ClientSize = New-Object System.Drawing.Size(440, 350)
    $f.BackColor = [System.Drawing.Color]::White
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 10)

    $title = New-Ctl 'Label' 'Sign in to the Sage server' 26 20 390 32
    $title.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 15)
    $sub = New-Ctl 'Label' 'Type the server password you were given, then click Connect.' 26 56 390 40
    $sub.ForeColor = [System.Drawing.Color]::FromArgb(90, 98, 110)
    $lu = New-Ctl 'Label' 'User name' 26 100 390 22
    $tu = New-Ctl 'TextBox' $User 26 122 388 28
    $lp = New-Ctl 'Label' 'Password' 26 158 390 22
    $tp = New-Ctl 'TextBox' '' 26 180 388 28
    $tp.UseSystemPasswordChar = $true
    $cb = New-Ctl 'CheckBox' 'Remember on this computer' 26 214 300 26
    $cb.Checked = $Remember
    $msg = New-Ctl 'Label' '' 26 244 390 50
    if ($ErrorText) { $msg.Text = $ErrorText; $msg.ForeColor = [System.Drawing.Color]::FromArgb(200, 55, 45) }
    elseif ($Note)  { $msg.Text = $Note;      $msg.ForeColor = [System.Drawing.Color]::FromArgb(182, 106, 0) }
    $ok = New-Ctl 'Button' 'Connect' 208 300 110 34
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.BackColor = [System.Drawing.Color]::FromArgb(31, 92, 74); $ok.ForeColor = [System.Drawing.Color]::White; $ok.FlatStyle = 'Flat'
    $skip = New-Ctl 'Button' 'Skip' 326 300 88 34
    $skip.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $f.Controls.AddRange(@($title, $sub, $lu, $tu, $lp, $tp, $cb, $msg, $ok, $skip))
    $f.AcceptButton = $ok; $f.CancelButton = $skip
    $f.Add_Shown({ $f.Activate(); if ($tu.Text) { $tp.Select() } else { $tu.Select() } })

    $res = $f.ShowDialog()
    $out = $null
    if ($res -eq [System.Windows.Forms.DialogResult]::OK) {
        $out = @{ User = $tu.Text.Trim(); Password = $tp.Text; Remember = $cb.Checked }
    }
    $tp.Text = ''
    $f.Dispose()
    return $out
}

# ----------------------------------------------------------------------------
#  Banner
# ----------------------------------------------------------------------------
Clear-Host
Write-Host ''
Write-Host '   SAGE CONNECTION CHECK' -ForegroundColor Cyan
Write-Host ''
Write-Host '   Please wait about one minute. Do not close this window.' -ForegroundColor White
Write-Host '   Your result will open by itself when the check is finished.' -ForegroundColor Gray
Write-Host ''

# ============================================================================
#  0. SIGN IN TO THE SERVER (pop-up) - re-establishes the connection first
# ============================================================================
$S.Login = 'off'
$loginShares = @($Shares)
if (-not $loginShares.Count -and $SageDataPath) { $loginShares = @($SageDataPath) }
if ($LoginPrompt -ne 'Never' -and $loginShares.Count) {
    Write-Host '   Connecting to the Sage server...' -ForegroundColor Gray
    $loginHost = Get-UncHost $loginShares[0]
    $reach = Test-TcpPort $loginHost 445 2500
    if (-not $reach.Open -and $ServerIP -and $ServerIP -ne $loginHost) { $reach = Test-TcpPort $ServerIP 445 2500 }
    $needed = $true
    if ($LoginPrompt -eq 'IfNeeded' -and $reach.Open) {
        try { $needed = -not [System.IO.Directory]::Exists($loginShares[0]) } catch { $needed = $true }
    }
    if (-not $reach.Open) { $S.Login = 'unreachable' }
    elseif (-not $needed) { $S.Login = 'notneeded' }
    else {
        try {
            if (-not ('SncNet' -as [type])) { Add-Type -TypeDefinition $NetSource -ErrorAction Stop }
            Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop
            [System.Windows.Forms.Application]::EnableVisualStyles()
        } catch { $S.Login = 'unavailable'; $S.LoginTech = Get-InnerMessage $_ }

        if ($S.Login -ne 'unavailable') {
            $note = ''
            if ($SageProcs.Count -and @(Get-Process -Name $SageProcs -ErrorAction SilentlyContinue).Count) {
                $note = "Please close $SageName before you click Connect."
            }
            $err = ''; $user = $ServerUser; $remember = $RememberLogin; $attempt = 0
            while ($attempt -lt 3) {
                $ans = Show-LoginDialog $user $remember $err $note
                if (-not $ans) { $S.Login = 'skipped'; break }
                $user = $ans.User; $remember = $ans.Remember
                if (-not $ans.Password -or -not $ans.User) { $err = 'Please type the user name and password.'; continue }
                $attempt++
                Write-Host '   Signing in...' -ForegroundColor Gray
                $r = Invoke-ServerLogin -User $ans.User -Password $ans.Password -Remember $ans.Remember -LoginShares $loginShares
                $ans.Password = $null; $ans = $null
                $S.LoginResult = $r
                if ($r.Ok) { $S.Login = 'ok'; break }
                $S.Login = 'failed'
                $info = Get-LoginErrorInfo $r.Code
                $S.LoginUser = $info.User; $S.LoginTips = $info.Tips; $S.LoginTech = $info.Tech; $S.LoginCode = $r.Code
                $err = $info.User + ' Please try again.'
                if ($attempt -ge 3) { break }
            }
            [GC]::Collect()
        }
    }

    switch ($S.Login) {
        'ok' {
            $r = $S.LoginResult
            $d = "Signed in as $($r.User) - connection re-established."
            if ($r.Mapped.Count) { $d += ' Drive(s) ' + ($r.Mapped -join ', ') + ' reconnected.' }
            if ($r.Saved) { $d += ' Login saved in Windows Credential Manager.' }
            Add-Result 'login' 'Share' 'Sign in to the server' 'pass' $d
            if ($r.Notes.Count) {
                Add-Result 'login-drives' 'Share' 'Reconnect drive letters' 'warn' (($r.Notes -join '; ') + '.') 'IT: free the drive letter on this PC or change ExpectedDrives in config.psd1.'
            }
        }
        'failed'      { Add-Result 'login' 'Share' 'Sign in to the server' 'fail' "Sign-in as $($S.LoginResult.User) failed: $($S.LoginTech)" ($S.LoginTips -join ' ') }
        'skipped'     { Add-Result 'login' 'Share' 'Sign in to the server' 'info' 'The user clicked Skip - the check used the existing connection.' }
        'unreachable' { Add-Result 'login' 'Share' 'Sign in to the server' 'skip' 'Sign-in not attempted - the server could not be reached (see Server connection).' }
        'notneeded'   { Add-Result 'login' 'Share' 'Sign in to the server' 'info' 'Already connected - no sign-in needed.' }
        'unavailable' { Add-Result 'login' 'Share' 'Sign in to the server' 'info' "The sign-in window could not be shown: $($S.LoginTech)" }
    }
    Write-Host ''
}

# ============================================================================
#  1. THIS PC
# ============================================================================
Write-Section 'your computer'

Invoke-Check 'PC' 'Windows version' {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $ver = $cv.DisplayVersion; if (-not $ver) { $ver = $cv.ReleaseId }
    $S.OsName   = $os.Caption
    $S.OsVer    = $ver
    $S.OsBuild  = "$($cv.CurrentBuild).$($cv.UBR)"
    $S.BuildNum = [int]$cv.CurrentBuild
    $S.Domain   = if ($cs.PartOfDomain) { "Domain: $($cs.Domain)" } else { "Workgroup: $($cs.Workgroup)" }
    $S.Model    = "$($cs.Manufacturer) $($cs.Model)".Trim()
    Add-Result 'pc-os' 'PC' 'Windows version' 'info' "$($os.Caption) $ver (build $($S.OsBuild)) - $($S.Domain)"

    $up = (Get-Date) - $os.LastBootUpTime
    $S.Uptime = '{0} days {1} hours' -f $up.Days, $up.Hours
    if ($up.TotalDays -ge 14) {
        Add-Result 'pc-uptime' 'PC' 'Last restart' 'warn' "PC has been on for $($S.Uptime) without a restart." 'Restart the PC (Start > Power > Restart). Many network problems clear after a restart.'
    } else {
        Add-Result 'pc-uptime' 'PC' 'Last restart' 'pass' "Restarted $($S.Uptime) ago."
    }

    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    if ($disk) {
        $freeGB = [math]::Round($disk.FreeSpace / 1GB, 1)
        if ($freeGB -lt 1) { Add-Result 'pc-disk' 'PC' 'Free disk space (C:)' 'fail' "Only $freeGB GB free." 'The C: drive is almost full - Sage and Windows will misbehave. Delete old downloads/temp files or ask IT.' }
        elseif ($freeGB -lt 5) { Add-Result 'pc-disk' 'PC' 'Free disk space (C:)' 'warn' "$freeGB GB free." 'Disk space is getting low. Clear Downloads / empty the Recycle Bin.' }
        else { Add-Result 'pc-disk' 'PC' 'Free disk space (C:)' 'pass' "$freeGB GB free." }
    }
}

# ============================================================================
#  2. NETWORK
# ============================================================================
Write-Section 'the network connection'

Invoke-Check 'Network' 'Network adapter' {
    $ad = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
    if ($ad.Count -eq 0) {
        $S.NoNetwork = $true
        Add-Result 'net-adapter' 'Network' 'Network adapter' 'fail' 'No network connection - cable unplugged or Wi-Fi off.' 'Push the network cable in firmly at both ends (PC and wall/switch), or connect to the office Wi-Fi. Then run this check again.'
        return
    }
    $desc = ($ad | ForEach-Object { "$($_.Name) ($($_.LinkSpeed))" }) -join ', '
    $wifi = @($ad | Where-Object { "$($_.PhysicalMediaType) $($_.InterfaceDescription)" -match '802\.11|Wireless|Wi-?Fi|WLAN' })
    if (@($ad | Where-Object { $_.LinkSpeed -match '^10 Mbps' }).Count -gt 0) {
        Add-Result 'net-adapter' 'Network' 'Network adapter' 'warn' "Connected: $desc" 'Link speed is only 10 Mbps - usually a damaged cable or bad switch port. Try a different cable or port.'
    } elseif ($wifi.Count -eq $ad.Count) {
        Add-Result 'net-adapter' 'Network' 'Network adapter' 'warn' "Connected over Wi-Fi only: $desc" 'Sage works best on a network cable. Wi-Fi drop-outs cause Sage errors and can damage data files. Use a cable if possible.'
    } else {
        Add-Result 'net-adapter' 'Network' 'Network adapter' 'pass' "Connected: $desc"
    }
}

Invoke-Check 'Network' 'IP address' {
    if ($S.NoNetwork) { Add-Result 'net-ip' 'Network' 'IP address' 'skip' 'Skipped - no network connection.'; return }
    $cfgs = @(Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address })
    $primary = $cfgs | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
    if (-not $primary) { $primary = $cfgs | Select-Object -First 1 }
    if (-not $primary) {
        $S.NoNetwork = $true
        Add-Result 'net-ip' 'Network' 'IP address' 'fail' 'This PC has no IPv4 address.' 'Restart the PC. If it continues, the router/DHCP server may be down - IT should check it.'
        return
    }
    $ipObj       = @($primary.IPv4Address)[0]
    $S.LocalIP   = $ipObj.IPAddress
    $S.Prefix    = [int]$ipObj.PrefixLength
    $S.Adapter   = $primary.InterfaceAlias
    $gw          = @($primary.IPv4DefaultGateway) | Select-Object -First 1
    if ($gw) { $S.Gateway = $gw.NextHop }
    $S.Dns       = (@($primary.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ', ')

    if ($S.LocalIP -like '169.254.*') {
        $S.NoNetwork = $true
        Add-Result 'net-ip' 'Network' 'IP address' 'fail' "Invalid address $($S.LocalIP) - the PC did not get an IP from the router." 'Unplug the network cable for 10 seconds and plug it back, or restart the PC. If other PCs have the same problem, the router/DHCP server is down.'
    } elseif (-not $S.Gateway) {
        Add-Result 'net-ip' 'Network' 'IP address' 'warn' "IP $($S.LocalIP)/$($S.Prefix) but NO default gateway." 'IT: check the IP settings on this PC (static IP without gateway?).'
    } else {
        Add-Result 'net-ip' 'Network' 'IP address' 'pass' "IP $($S.LocalIP)/$($S.Prefix) on '$($S.Adapter)', gateway $($S.Gateway), DNS $($S.Dns)"
    }
}

Invoke-Check 'Network' 'Router / gateway' {
    if (-not $S.Gateway) { return }
    $p = Test-Ping $S.Gateway 4 1000
    if ($p.Received -eq 0) {
        $S.GatewayDown = $true
        Add-Result 'net-gateway' 'Network' 'Router / gateway reachable' 'fail' "Router $($S.Gateway) did not reply ($($p.Error))." 'The PC cannot reach the office router/switch. Check the cable and that the switch/router has power. If other PCs are also affected, the network equipment is the problem.'
    } elseif ($p.LossPct -gt 0) {
        Add-Result 'net-gateway' 'Network' 'Router / gateway reachable' 'warn' "Router replied to $($p.Received)/$($p.Sent) pings ($($p.LossPct)% lost), avg $($p.AvgMs) ms." 'Some packets are being lost on the local network - check the cable, switch port or Wi-Fi signal.'
    } else {
        Add-Result 'net-gateway' 'Network' 'Router / gateway reachable' 'pass' "Router $($S.Gateway) replied, avg $($p.AvgMs) ms."
    }
}

Invoke-Check 'Network' 'Network type' {
    $profiles = @(Get-NetConnectionProfile -ErrorAction Stop)
    foreach ($pr in $profiles) {
        $cat = [string]$pr.NetworkCategory
        $S.NetCategory = $cat
        if ($cat -eq 'Public') {
            Add-Result 'net-profile' 'Network' 'Network type' 'warn' "'$($pr.Name)' is set as a PUBLIC network." 'Windows treats this office network as public (like a cafe), which restricts file sharing and discovery. Set it to Private: Settings > Network & Internet > your connection > Network profile type > Private. (Domain PCs: IT should check the domain connection.)'
        } else {
            Add-Result 'net-profile' 'Network' 'Network type' 'pass' "'$($pr.Name)' is $cat."
        }
    }
}

Invoke-Check 'Network' 'Server location' {
    if ($S.LocalIP -and $ServerIP -and $S.Prefix) {
        $same = Test-SameSubnet $S.LocalIP $ServerIP $S.Prefix
        if ($same -eq $true) { Add-Result 'net-subnet' 'Network' 'Server location' 'info' "Server $ServerIP is on the same local network as this PC." }
        elseif ($same -eq $false) { Add-Result 'net-subnet' 'Network' 'Server location' 'info' "Server $ServerIP is on a DIFFERENT network from this PC ($($S.LocalIP)/$($S.Prefix)) - traffic goes through the router. If this is unexpected, the PC may be on the wrong network/VLAN or Wi-Fi." }
    }
}

# ============================================================================
#  3. FIREWALL & SECURITY
# ============================================================================
Write-Section 'firewall and security'

Invoke-Check 'Firewall' 'Windows Firewall' {
    $fw = $null
    try { $fw = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop) } catch { $fw = @(Get-NetFirewallProfile -ErrorAction Stop) }
    $active = switch ($S.NetCategory) { 'DomainAuthenticated' { 'Domain' } 'Private' { 'Private' } 'Public' { 'Public' } default { '' } }
    foreach ($p in $fw) {
        $isActive = ($p.Name -eq $active)
        $label = "Firewall - $($p.Name) profile" + $(if ($isActive) { ' (in use now)' } else { '' })
        $on = ("$($p.Enabled)" -eq 'True')
        $id = 'fw-' + $p.Name.ToLower()
        if ("$($p.DefaultOutboundAction)" -eq 'Block') {
            Add-Result $id 'Firewall' $label 'warn' 'ON, and OUTGOING connections are blocked by default.' 'Outgoing traffic is blocked unless allowed by a rule - this can block Sage and file sharing. IT: review outbound firewall rules / group policy.'
        } elseif ($on) {
            Add-Result $id 'Firewall' $label 'pass' 'ON (outgoing connections allowed).'
        } else {
            $st = if ($isActive) { 'warn' } else { 'info' }
            Add-Result $id 'Firewall' $label $st 'OFF.' 'The Windows Firewall is switched off - not the cause of connection problems, but the PC is less protected. IT should switch it back on.'
        }
    }
}

Invoke-Check 'Firewall' 'Blocking firewall rules' {
    $ports = @('445') + @($SagePorts | ForEach-Object { [string]$_.Port })
    $blk = @(Get-NetFirewallRule -PolicyStore ActiveStore -Direction Outbound -Action Block -Enabled True -ErrorAction SilentlyContinue)
    $hits = @()
    foreach ($r in $blk) {
        $pf = $r | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
        foreach ($rp in @($pf.RemotePort)) { if ($ports -contains [string]$rp) { $hits += "$($r.DisplayName) (port $rp)" } }
    }
    if ($hits.Count) {
        Add-Result 'fw-blockrules' 'Firewall' 'Rules blocking Sage / file sharing' 'fail' ("Blocking rule(s): " + ($hits -join '; ')) 'A Windows Firewall rule is blocking the ports Sage/file sharing need. IT: disable or remove these rules.'
    } else {
        Add-Result 'fw-blockrules' 'Firewall' 'Rules blocking Sage / file sharing' 'pass' 'No Windows Firewall rule blocks port 445 or the Sage ports.'
    }
}

Invoke-Check 'Firewall' 'Antivirus' {
    $av = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)
    if ($av.Count -eq 0) {
        Add-Result 'sec-av' 'Firewall' 'Antivirus' 'warn' 'No antivirus reported by Windows Security Center.' 'IT: make sure antivirus is installed and running.'
    } else {
        $list = foreach ($a in $av) {
            $hex = '{0:X6}' -f [int]$a.productState
            $on  = $hex.Substring(2, 2) -in @('10', '11')
            $cur = $hex.Substring(4, 2) -eq '00'
            '{0} ({1}{2})' -f $a.displayName, $(if ($on) { 'on' } else { 'off' }), $(if ($cur) { ', up to date' } else { ', OUT OF DATE' })
        }
        $st = if ((@($list) -join ' ') -match 'OUT OF DATE') { 'warn' } else { 'info' }
        Add-Result 'sec-av' 'Firewall' 'Antivirus' $st ($list -join '; ') $(if ($st -eq 'warn') { 'Antivirus definitions are out of date - update them.' } else { '' })
    }
    $tp = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName FirewallProduct -ErrorAction SilentlyContinue)
    if ($tp.Count) {
        Add-Result 'sec-3pfw' 'Firewall' 'Other firewall software' 'info' (($tp | ForEach-Object { $_.displayName }) -join '; ') 'Third-party firewall/security software is active. If server checks below fail, check its rules - it can block file sharing (port 445) and Sage.'
    }
}

# ============================================================================
#  4. WINDOWS SERVICES
# ============================================================================
Write-Section 'Windows services'

$svcList = @(
    @{ Name = 'LanmanWorkstation'; Label = 'Workstation (opens shared folders)';  Level = 'fail' },
    @{ Name = 'Dnscache';          Label = 'DNS Client (finds server by name)';   Level = 'fail' },
    @{ Name = 'Dhcp';              Label = 'DHCP Client (gets IP address)';        Level = 'warn' },
    @{ Name = 'NlaSvc';            Label = 'Network Location Awareness';           Level = 'warn' },
    @{ Name = 'lmhosts';           Label = 'TCP/IP NetBIOS Helper';                Level = 'warn' },
    @{ Name = 'mpssvc';            Label = 'Windows Defender Firewall service';    Level = 'warn' }
)
foreach ($n in $SageLocalSvcs) { $svcList += @{ Name = [string]$n; Label = "$SageName service: $n"; Level = 'fail' } }
foreach ($n in $ExtraServices) {
    if ($n -is [hashtable]) { $svcList += @{ Name = [string]$n.Name; Label = [string]$n.Name; Level = $(if ($n.Required) { 'fail' } else { 'warn' }) } }
    else { $svcList += @{ Name = [string]$n; Label = [string]$n; Level = 'fail' } }
}
foreach ($sv in $svcList) {
    Invoke-Check 'Services' $sv.Label { Get-ServiceLevelResult -SvcName $sv.Name -Label $sv.Label -Level $sv.Level }
}

# ============================================================================
#  5. SERVER CONNECTION
# ============================================================================
Write-Section 'the Sage server'

Invoke-Check 'Server' 'Find server by name' {
    if (-not $ServerName) { Add-Result 'srv-dns' 'Server' 'Find server by name' 'skip' 'No server name set in config.psd1.'; return }
    $addrs = @()
    try {
        $addrs = @([System.Net.Dns]::GetHostAddresses($ServerName) |
            Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
            ForEach-Object { $_.IPAddressToString })
    } catch { $S.DnsError = Get-InnerMessage $_ }
    $S.ResolvedIPs = $addrs
    if ($addrs.Count -eq 0) {
        $S.DnsProblem = $true
        $st = if ($ServerIP) { 'warn' } else { 'fail' }
        Add-Result 'srv-dns' 'Server' 'Find server by name' $st "Cannot find '$ServerName' by name. $($S.DnsError)" "Windows cannot turn the server name into an address. Try: open Command Prompt and run  ipconfig /flushdns . IT: check DNS (or the server's network discovery), or connect using the IP $ServerIP."
    } elseif ($ServerIP -and ($addrs -notcontains $ServerIP)) {
        $S.DnsProblem = $true
        Add-Result 'srv-dns' 'Server' 'Find server by name' 'warn' "'$ServerName' points to $($addrs -join ', ') but the server should be $ServerIP." "The server's address may have changed, or DNS is out of date. Run  ipconfig /flushdns . IT: give the server a fixed IP / DHCP reservation and update DNS."
    } else {
        Add-Result 'srv-dns' 'Server' 'Find server by name' 'pass' "'$ServerName' = $($addrs -join ', ')"
    }
}

$targets = New-Object System.Collections.Generic.List[string]
if ($ServerIP) { $targets.Add($ServerIP) }
foreach ($a in @($S.ResolvedIPs)) { if ($a -and -not $targets.Contains($a)) { $targets.Add($a) } }
if ($targets.Count -eq 0 -and $ServerName) { $targets.Add($ServerName) }
$S.Targets = @($targets)
$S.SmbOpen = $false

Invoke-Check 'Server' 'File sharing port 445' {
    foreach ($t in $S.Targets) {
        $r = Test-TcpPort $t 445 3000
        if ($r.Open) {
            $S.SmbOpen = $true
            if (-not $S.SmbHost) { $S.SmbHost = $t }
            Add-Result ('srv-445-' + $t) 'Server' "File sharing port 445 on $t" 'pass' "Server accepted the connection in $($r.Ms) ms."
        } elseif ($r.Refused) {
            Add-Result ('srv-445-' + $t) 'Server' "File sharing port 445 on $t" 'fail' "Connection refused: $($r.Error)" "Something at $t answered but refused file sharing. IT: make sure the 'Server' (LanmanServer) service is running on the server and its firewall allows File and Printer Sharing. If $t is not the server any more, the IP has changed."
        } else {
            Add-Result ('srv-445-' + $t) 'Server' "File sharing port 445 on $t" 'fail' "No reply: $($r.Error)" "No answer from $t on port 445. The server may be off/asleep/disconnected, its IP has changed, or a firewall is blocking file sharing."
        }
    }
}

Invoke-Check 'Server' 'Ping server' {
    if ($S.Targets.Count -eq 0) { Add-Result 'srv-ping' 'Server' 'Ping server' 'skip' 'No server name or IP set in config.psd1.'; return }
    $t = $S.Targets[0]
    $p = Test-Ping $t 6 1000
    $S.ServerPingOK = ($p.Received -gt 0)
    $lat = ''
    if ($null -ne $p.AvgMs) { $lat = " avg $($p.AvgMs) ms, max $($p.MaxMs) ms." }
    if ($p.Received -eq 0) {
        if ($S.SmbOpen) {
            Add-Result 'srv-ping' 'Server' "Ping server ($t)" 'info' "Server does not answer ping, but file sharing is open - ping is just blocked by its firewall (normal)."
        } else {
            Add-Result 'srv-ping' 'Server' "Ping server ($t)" 'fail' "No reply to $($p.Sent) pings ($($p.Error))." 'The server is not answering at all. Check it is switched on and connected. If other PCs can reach it, the problem is between this PC and the server (cable / switch / VLAN).'
        }
    } elseif ($p.LossPct -gt 0) {
        $S.Slow = $true
        Add-Result 'srv-ping' 'Server' "Ping server ($t)" 'warn' "$($p.Received)/$($p.Sent) replies ($($p.LossPct)% lost),$lat" 'Some packets are being lost between this PC and the server - Sage may freeze or show "file in use"/"connection lost" errors. Check cable, switch port and Wi-Fi.'
    } elseif ($p.AvgMs -gt 15 -or $p.MaxMs -gt 100) {
        $S.Slow = $true
        Add-Result 'srv-ping' 'Server' "Ping server ($t)" 'warn' "All replies received, but slow:$lat" 'Response time is high for an office network - Sage will feel slow. Check for Wi-Fi, an overloaded switch, or heavy downloads on the network.'
    } else {
        Add-Result 'srv-ping' 'Server' "Ping server ($t)" 'pass' "All $($p.Sent) replies received,$lat"
    }
}

Invoke-Check 'Server' 'Clock in sync with server' {
    if (-not $S.SmbOpen) { return }
    $h = if ($ServerName -and -not $S.DnsProblem) { $ServerName } else { $S.SmbHost }
    $out = & net.exe time "\\$h" 2>&1 | Out-String
    $line = ($out -split "`r?`n") | Where-Object { $_ -match '^Current time at \\\\\S+ is (.+)$' } | Select-Object -First 1
    if ($line -and ($line -match '^Current time at \\\\\S+ is (.+)$')) {
        $srvTime = $null
        try { $srvTime = [datetime]::Parse($Matches[1].Trim(), [Globalization.CultureInfo]::CurrentCulture) } catch { }
        if ($srvTime) {
            $diff = [math]::Abs(((Get-Date) - $srvTime).TotalMinutes)
            if ($diff -gt 5) {
                Add-Result 'srv-time' 'Server' 'Clock in sync with server' 'warn' ("PC clock differs from server by {0:N0} minutes." -f $diff) 'Large clock differences break logins to the server (especially on a domain) and confuse Sage dates. Fix the date/time on this PC (Settings > Time & language > Sync now).'
            } else {
                Add-Result 'srv-time' 'Server' 'Clock in sync with server' 'pass' ("PC and server clocks match (within {0:N1} min)." -f $diff)
            }
        }
    }
}

# ============================================================================
#  6. SHARED FOLDERS (SMB)
# ============================================================================
Write-Section 'the Sage shared folder'

Invoke-Check 'Share' 'SMB client settings' {
    $mrx20 = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb20' -ErrorAction SilentlyContinue
    if ($mrx20 -and $mrx20.Start -eq 4) {
        Add-Result 'smb-v2' 'Share' 'SMB 2/3 file-sharing driver' 'fail' 'The SMB 2/3 client driver is DISABLED on this PC.' 'IT (as admin): sc.exe config mrxsmb20 start= auto  then restart the PC.'
    } else {
        Add-Result 'smb-v2' 'Share' 'SMB 2/3 file-sharing driver' 'pass' 'Enabled.'
    }
    $mrx10 = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10' -ErrorAction SilentlyContinue
    if ($mrx10 -and $mrx10.Start -ne 4) {
        Add-Result 'smb-v1' 'Share' 'SMB 1 (old protocol)' 'info' 'SMB1 is enabled on this PC (old and insecure - only needed for very old servers/NAS).'
    } else {
        Add-Result 'smb-v1' 'Share' 'SMB 1 (old protocol)' 'info' 'SMB1 is off (good) - only a problem if the server is a very old NAS or Windows Server 2003.'
    }

    $lw  = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' -ErrorAction SilentlyContinue
    $lwp = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LanmanWorkstation' -ErrorAction SilentlyContinue
    $is24H2 = ($S.BuildNum -ge 26100)

    $sign = $lw.RequireSecuritySignature
    if ($sign -eq 1 -or ($null -eq $sign -and $is24H2)) {
        Add-Result 'smb-signing' 'Share' 'SMB signing' 'info' 'This PC REQUIRES SMB signing (Windows 11 24H2 default).' 'Fine for Windows servers. If the server is an older NAS that cannot sign, connections will fail with "not authorized to log in from this station" - IT must enable signing on the NAS.'
    } else {
        Add-Result 'smb-signing' 'Share' 'SMB signing' 'info' 'SMB signing not required by this PC.'
    }

    $guest = $null
    if ($lwp -and $null -ne $lwp.AllowInsecureGuestAuth) { $guest = $lwp.AllowInsecureGuestAuth } elseif ($null -ne $lw.AllowInsecureGuestAuth) { $guest = $lw.AllowInsecureGuestAuth }
    $guestBlocked = ($guest -eq 0) -or ($null -eq $guest -and $is24H2)
    if ($UsesGuest -and $guestBlocked) {
        Add-Result 'smb-guest' 'Share' 'Guest (no-password) access' 'fail' 'Windows is blocking guest access, but this share uses guest access.' 'Best fix: create a username/password on the NAS/server and save it in Credential Manager. Alternative (less secure): Group Policy > Lanman Workstation > "Enable insecure guest logons".'
    } elseif ($guestBlocked) {
        Add-Result 'smb-guest' 'Share' 'Guest (no-password) access' 'info' 'Guest access is blocked (secure default).'
    } else {
        Add-Result 'smb-guest' 'Share' 'Guest (no-password) access' 'info' 'Guest access is allowed by this PC.'
    }
}

$smbHosts = @($ServerName) + @($S.Targets) | Where-Object { $_ }
foreach ($share in $Shares) {
    Invoke-Check 'Share' "Open $share" {
        $h = Get-UncHost $share
        if (($smbHosts -contains $h) -and -not $S.SmbOpen) {
            Add-Result ('share-open-' + $share) 'Share' "Open $share" 'skip' 'Skipped - the server is not reachable on port 445 (see Server connection).'
            $S.ShareSkipped = $true
            return
        }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try {
            $entries = [System.IO.Directory]::GetFileSystemEntries($share)
            $ms = $sw.ElapsedMilliseconds
            if ($ms -gt 3000) {
                $S.Slow = $true
                Add-Result ('share-open-' + $share) 'Share' "Open $share" 'warn' "Opened, but slowly ($ms ms, $($entries.Count) items)." 'The folder opens slowly - Sage will be slow too. Check network speed, and that antivirus is not scanning the network folder.'
            } else {
                Add-Result ('share-open-' + $share) 'Share' "Open $share" 'pass' "Opened in $ms ms ($($entries.Count) items)."
            }
        } catch {
            $m = Get-InnerMessage $_
            $hint = Get-SmbErrorHint $m
            if (-not $S.ShareFailHint) { $S.ShareFailHint = $hint; $S.ShareFailPath = $share }
            Add-Result ('share-open-' + $share) 'Share' "Open $share" 'fail' "Cannot open: $m" $hint
            return
        }

        if (-not $WriteTest) { return }
        $tf = Join-Path $share ('_netcheck_{0}_{1}.tmp' -f $env:COMPUTERNAME, (Get-Random -Maximum 99999))
        $mb = [math]::Max($SpeedTestMB, 1)
        $buf = New-Object byte[] (1MB)
        (New-Object System.Random).NextBytes($buf)
        try {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $fs = New-Object System.IO.FileStream($tf, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None, 65536, [IO.FileOptions]::WriteThrough)
            for ($i = 0; $i -lt $mb; $i++) { $fs.Write($buf, 0, $buf.Length) }
            $fs.Flush(); $fs.Close()
            $wSec = [math]::Max($sw.Elapsed.TotalSeconds, 0.001)
            Add-Result ('share-write-' + $share) 'Share' 'Write permission' 'pass' 'Created and saved a test file successfully.'

            if ($SpeedTestMB -gt 0) {
                $mbps = [math]::Round($mb / $wSec, 1)
                if ($mbps -lt 2) {
                    $S.Slow = $true
                    Add-Result ('share-speed-' + $share) 'Share' 'Transfer speed to server' 'warn' "$mbps MB/s - very slow." 'Saving to the server is very slow. Typical office cable networks give 30+ MB/s. Check for Wi-Fi, a 10/100 switch, a bad cable, or a busy server.'
                } elseif ($mbps -lt 8) {
                    Add-Result ('share-speed-' + $share) 'Share' 'Transfer speed to server' 'warn' "$mbps MB/s - slower than expected." 'Acceptable, but slower than a healthy wired network (30+ MB/s). Sage may be sluggish with large reports.'
                } else {
                    Add-Result ('share-speed-' + $share) 'Share' 'Transfer speed to server' 'pass' "$mbps MB/s."
                }
            }

            # Many small open/read/close operations - this is how Sage data files are used.
            $sw = [Diagnostics.Stopwatch]::StartNew()
            for ($i = 0; $i -lt 20; $i++) {
                $r = [IO.File]::Open($tf, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                $null = $r.ReadByte(); $r.Close()
            }
            $op = [math]::Round($sw.Elapsed.TotalMilliseconds / 20, 1)
            if ($op -gt 25) {
                $S.Slow = $true
                Add-Result ('share-resp-' + $share) 'Share' 'File response time' 'warn' "$op ms per file operation." 'Each file operation is slow. Sage does thousands of these, so it will feel very slow. Check network quality and server load; exclude the Sage data folder from real-time antivirus scanning (on PC and server).'
            } else {
                Add-Result ('share-resp-' + $share) 'Share' 'File response time' 'pass' "$op ms per file operation."
            }
        } catch {
            $m = Get-InnerMessage $_
            $S.ShareWriteFail = $true
            Add-Result ('share-write-' + $share) 'Share' 'Write permission' 'fail' "Can open the folder but cannot save to it: $m" 'Sage needs Modify permission on its data folder. IT: give this user (or group) Modify rights on the share AND the folder security (NTFS) settings.'
        } finally {
            try { if ($fs) { $fs.Dispose() } } catch { }
            try { if (Test-Path -LiteralPath $tf) { Remove-Item -LiteralPath $tf -Force -ErrorAction Stop } } catch { Add-Result ('share-clean-' + $share) 'Share' 'Clean-up' 'info' "Could not delete test file $tf - safe to delete manually." }
        }
    }
}

Invoke-Check 'Share' 'SMB connection details' {
    $hosts = @($smbHosts) + @($Shares | ForEach-Object { Get-UncHost $_ }) | Where-Object { $_ } | Select-Object -Unique
    $conns = @(Get-SmbConnection -ErrorAction Stop | Where-Object { $hosts -contains $_.ServerName })
    foreach ($c in $conns) {
        $d = [string]$c.Dialect
        if ($d -like '1*') {
            Add-Result ('smb-conn-' + $c.ShareName) 'Share' "Connection to \\$($c.ServerName)\$($c.ShareName)" 'warn' "Using old SMB $d as $($c.UserName)." 'The server only speaks the old SMB1 protocol - slow and insecure. IT: upgrade/enable SMB2+ on the server or NAS.'
        } else {
            Add-Result ('smb-conn-' + $c.ShareName) 'Share' "Connection to \\$($c.ServerName)\$($c.ShareName)" 'pass' "SMB $d, logged in as $($c.UserName)."
        }
    }
}

Invoke-Check 'Share' 'Mapped drives' {
    $nc = @(Get-CimInstance Win32_NetworkConnection -ErrorAction SilentlyContinue)
    $keys = @()
    if ($ExpectedDrives -is [hashtable]) { $keys = @($ExpectedDrives.Keys) }
    foreach ($k in $keys) {
        $letter = ([string]$k).TrimEnd('\').ToUpper()
        if ($letter -notmatch ':$') { $letter += ':' }
        $want = [string]$ExpectedDrives[$k]
        $d = $nc | Where-Object { $_.LocalName -eq $letter } | Select-Object -First 1
        if (-not $d) {
            $S.DriveProblem = $true
            Add-Result ('drive-' + $letter) 'Share' "Drive $letter" 'fail' "Drive $letter is not mapped (should be $want)." "Re-create it: File Explorer > This PC > Map network drive > $letter > $want > tick 'Reconnect at sign-in'. Or in Command Prompt:  net use $letter $want /persistent:yes"
        } elseif ($d.RemoteName -ne $want) {
            $S.DriveProblem = $true
            Add-Result ('drive-' + $letter) 'Share' "Drive $letter" 'warn' "Drive $letter points to $($d.RemoteName) instead of $want." "Disconnect it (net use $letter /delete) and map it again to $want."
        } else {
            $live = $false
            try { $live = [System.IO.Directory]::Exists("$letter\") } catch { }
            if ($live) {
                Add-Result ('drive-' + $letter) 'Share' "Drive $letter" 'pass' "Connected to $want."
            } else {
                $S.DriveProblem = $true
                Add-Result ('drive-' + $letter) 'Share' "Drive $letter" 'fail' "Mapped to $want but NOT working (status: $($d.Status) $($d.ConnectionState))." "Open File Explorer and double-click drive $letter to reconnect. If it shows an error, fix the shared-folder problem above first."
            }
        }
    }
    $others = @($nc | Where-Object { $keys -notcontains $_.LocalName -and $_.LocalName })
    if ($others.Count) {
        Add-Result 'drive-others' 'Share' 'Other mapped drives' 'info' (($others | ForEach-Object { "$($_.LocalName) = $($_.RemoteName) [$($_.Status)]" }) -join '; ')
    }
}

Invoke-Check 'Share' 'Saved server logins' {
    $raw = (& cmdkey.exe /list 2>$null) -join "`n"
    $hosts = @($ServerName) + @($S.Targets) | Where-Object { $_ } | Select-Object -Unique
    $found = @()
    foreach ($blk in ($raw -split "`n\s*`n")) {
        foreach ($h in $hosts) {
            if ($blk -match ('target=' + [regex]::Escape($h) + '\b') -or $blk -match ('Target:.*\b' + [regex]::Escape($h) + '\b')) {
                $u = if ($blk -match 'User:\s*(.+)') { $Matches[1].Trim() } else { '?' }
                $found += "$h (user $u)"
            }
        }
    }
    if ($found.Count) { Add-Result 'smb-creds' 'Share' 'Saved logins for the server' 'info' (($found | Select-Object -Unique) -join '; ') 'If you get "access denied" or "password incorrect", these saved logins may be old - remove them in Credential Manager > Windows Credentials.' }
    else { Add-Result 'smb-creds' 'Share' 'Saved logins for the server' 'info' 'None - Windows uses the signed-in account to connect.' }
}

Invoke-Check 'Share' 'Offline Files' {
    $oc = Get-CimInstance Win32_OfflineFilesCache -ErrorAction Stop
    if ($oc.Enabled) {
        Add-Result 'smb-offline' 'Share' 'Offline Files (sync)' 'warn' 'Windows Offline Files is ON.' 'Offline Files can keep old copies of Sage data and cause sync conflicts or data damage. IT: turn it off (Control Panel > Sync Center > Manage offline files > Disable).'
    } else {
        Add-Result 'smb-offline' 'Share' 'Offline Files (sync)' 'pass' 'Off (recommended for Sage).'
    }
}

# ============================================================================
#  7. SAGE
# ============================================================================
Write-Section $SageName

Invoke-Check 'Sage' 'Installed Sage software' {
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $apps = @(Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and $_.DisplayName -match $SageAppPattern } |
        ForEach-Object { if ($_.DisplayVersion) { "$($_.DisplayName) $($_.DisplayVersion)" } else { $_.DisplayName } } |
        Sort-Object -Unique)
    if ($apps.Count) {
        Add-Result 'sage-installed' 'Sage' "$SageName installed" 'pass' (($apps | Select-Object -First 8) -join '; ')
    } else {
        Add-Result 'sage-installed' 'Sage' "$SageName installed" 'warn' "No $SageName software found in the installed programs list." "IT: check $SageName is installed on this PC (or adjust SageAppPattern in config.psd1)."
    }
    if ($SageExePaths.Count) {
        $exe = $SageExePaths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($exe) {
            $v = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion
            Add-Result 'sage-exe' 'Sage' "$SageName program file" 'pass' "$exe (version $v)"
        } else {
            Add-Result 'sage-exe' 'Sage' "$SageName program file" 'warn' 'None of the expected program files were found.' "IT: $SageName may be installed somewhere else (update SageExePaths in config.psd1) or may need repairing."
        }
    }
}

Invoke-Check 'Sage' 'Sage running' {
    if (-not $SageProcs.Count) { return }
    $running = @(Get-Process -Name $SageProcs -ErrorAction SilentlyContinue)
    if ($running.Count) {
        $notResp = @($running | Where-Object { -not $_.Responding })
        $list = ($running | ForEach-Object { "$($_.ProcessName) (PID $($_.Id))" }) -join ', '
        if ($notResp.Count) {
            Add-Result 'sage-proc' 'Sage' "$SageName running" 'warn' "Running but NOT RESPONDING: $list" "$SageName is frozen. Wait a minute; if it stays frozen, close it (Task Manager > End task) and open it again."
        } else {
            Add-Result 'sage-proc' 'Sage' "$SageName running" 'info' "Open now: $list"
        }
    } else {
        Add-Result 'sage-proc' 'Sage' "$SageName running" 'info' "$SageName is not open at the moment."
    }
}

Invoke-Check 'Sage' 'Sage data folder' {
    if (-not $SageDataPath) { return }
    $h = Get-UncHost $SageDataPath
    if ($h -and ($smbHosts -contains $h) -and -not $S.SmbOpen) {
        $S.SageDataFail = $true
        Add-Result 'sage-data' 'Sage' "$SageName data folder" 'skip' 'Skipped - the server is not reachable.'
        return
    }
    try {
        $exists = [System.IO.Directory]::Exists($SageDataPath)
        if (-not $exists) { $null = [System.IO.Directory]::GetFileSystemEntries($SageDataPath) }
        Add-Result 'sage-data' 'Sage' "$SageName data folder" 'pass' "$SageDataPath is reachable."
    } catch {
        $S.SageDataFail = $true
        $m = Get-InnerMessage $_
        Add-Result 'sage-data' 'Sage' "$SageName data folder" 'fail' "$SageDataPath cannot be opened: $m" (Get-SmbErrorHint $m)
        return
    }
    if ($SageMarker) {
        $f = Join-Path $SageDataPath $SageMarker
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try {
            $fs = [IO.File]::Open($f, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            $null = $fs.ReadByte(); $fs.Close()
            Add-Result 'sage-marker' 'Sage' "$SageName data file handshake" 'pass' "Read $SageMarker in $($sw.ElapsedMilliseconds) ms."
        } catch {
            $m = Get-InnerMessage $_
            $S.SageDataFail = $true
            if ($m -match 'being used by another process|locked') {
                Add-Result 'sage-marker' 'Sage' "$SageName data file handshake" 'warn' "$SageMarker is locked: $m" "Another user or a stuck $SageName session is holding the data file. Ask everyone to close $SageName. IT: check Computer Management > Shared Folders > Open Files on the server."
            } elseif ($m -match 'could not find|not find file|does not exist') {
                Add-Result 'sage-marker' 'Sage' "$SageName data file handshake" 'fail' "$SageMarker not found in $SageDataPath." 'The company data file is missing or the data folder has moved. IT: check the data location.'
            } else {
                Add-Result 'sage-marker' 'Sage' "$SageName data file handshake" 'fail' "Cannot read $SageMarker`: $m" (Get-SmbErrorHint $m)
            }
        }
    }
}

Invoke-Check 'Sage' 'Sage data path setting' {
    if (-not $SageIniFolder) { return }
    $nm = "$SageName data path setting"
    if (-not (Test-Path -LiteralPath $SageIniFolder)) {
        Add-Result 'sage-ini' 'Sage' $nm 'warn' "The $SageName settings folder $SageIniFolder was not found on this PC." "$SageName may not be installed on this PC, or it is installed in a different place. IT: check the $SageName installation."
        return
    }
    $files = @(Get-ChildItem -LiteralPath $SageIniFolder -File -ErrorAction SilentlyContinue |
               Where-Object { $_.Name -like $SageIniPattern -and $_.Extension -match '^(\.ini|)$' })
    if (-not $files.Count) {
        Add-Result 'sage-ini' 'Sage' $nm 'warn' "No $SageName settings file ($SageIniPattern) found in $SageIniFolder." "Open $SageName once on this PC so it creates its settings file, then run this check again."
        return
    }

    # Normalise a path so \\SERVER1\Peachtree\Company\ and \\server1.local\peachtree\company match
    function Format-SagePath([string]$P) {
        $P = ([string]$P).Trim().Trim('"').TrimEnd('\')
        if ($P -match '^\\\\([^\\.]+)\.[^\\]+(\\.*)?$') { $P = '\\' + $Matches[1] + $Matches[2] }
        return $P.ToLowerInvariant()
    }
    # Turn a mapped drive letter (Z:\...) into the server path behind it
    function Resolve-DrivePath([string]$P) {
        if ($P -match '^([A-Za-z]:)(\\.*)?$') {
            $drv = $Matches[1].ToUpper(); $rest = $Matches[2]
            try {
                $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$drv'" -ErrorAction Stop
                if ($ld -and $ld.ProviderName) { return @{ Path = ($ld.ProviderName.TrimEnd('\') + $rest); Drive = $drv } }
            } catch { }
            try {
                $m = Get-SmbMapping -LocalPath $drv -ErrorAction Stop | Select-Object -First 1
                if ($m) { return @{ Path = ($m.RemotePath.TrimEnd('\') + $rest); Drive = $drv } }
            } catch { }
            return @{ Path = $P; Drive = $drv; Local = $true }
        }
        return @{ Path = $P }
    }

    $want = Format-SagePath $SageExpectedPath
    foreach ($f in $files) {
        $lines = @(Get-Content -LiteralPath $f.FullName -Encoding Default -ErrorAction Stop)
        $data = $null; $local = $null; $prog = $null; $year = $null
        foreach ($ln in $lines) {
            $t = $ln.Trim()
            if ($t.StartsWith(';')) { continue }
            if ($t -match '^DATAPATH\s*=\s*(.*)$')      { $data  = $Matches[1].Trim() }
            elseif ($t -match '^LOCALDATAPATH\s*=\s*(.*)$') { $local = $Matches[1].Trim() }
            elseif ($t -match '^PROGRAMGROUP\s*=\s*(.*)$')  { $prog  = $Matches[1].Trim() }
            elseif ($t -match '^RELEASEYEAR\s*=\s*(.*)$')   { $year  = $Matches[1].Trim() }
        }
        $label = if ($prog) { $prog } elseif ($year) { "$SageName $year" } else { $SageName }
        $where = "($($f.Name) in $SageIniFolder)"

        if (-not $data) {
            Add-Result 'sage-ini' 'Sage' $nm 'fail' "$label has no DATAPATH line in its settings file $where." "IT: open $($f.FullName) in Notepad and set  DATAPATH=$SageExpectedPath\  under [Lib], or run the $SageName Data Path Repair utility."
            continue
        }

        $r = Resolve-DrivePath $data
        $actual = Format-SagePath $r.Path
        $shown = if ($r.Drive -and -not $r.Local) { "$data (drive $($r.Drive) = $($r.Path))" } else { $data }
        $hostPart = Get-UncHost $r.Path
        $usesIp = $hostPart -match '^\d{1,3}(\.\d{1,3}){3}$'

        if ($r.Local -and -not ($r.Drive -and (Test-Path -LiteralPath ($r.Drive + '\')))) {
            Add-Result 'sage-ini' 'Sage' $nm 'fail' "$label points to $data, but drive $($r.Drive) is not connected on this PC $where." "Reconnect drive $($r.Drive) to $SageExpectedPath, or IT: change DATAPATH in $($f.FullName) to  $SageExpectedPath\"
        } elseif ($r.Local -and $data -match '^[A-Za-z]:') {
            Add-Result 'sage-ini' 'Sage' $nm 'fail' "$label is using data on THIS PC ($data), not the server $where." "This PC is not sharing the company data with the others. IT: change DATAPATH in $($f.FullName) to  $SageExpectedPath\  (close $SageName first)."
        } elseif ($want -and $actual -ne $want) {
            Add-Result 'sage-ini' 'Sage' $nm 'fail' "$label points to $shown, but it should be $SageExpectedPath $where." "IT: close $SageName, open $($f.FullName) in Notepad and change the DATAPATH line to  DATAPATH=$SageExpectedPath\  then save. Or run the $SageName Data Path Repair utility."
        } elseif ($usesIp) {
            Add-Result 'sage-ini' 'Sage' $nm 'warn' "$label points to $shown - this uses the server's IP address, which can change $where." "IT: change DATAPATH in $($f.FullName) to use the server name: $SageExpectedPath\"
        } else {
            $reach = $true
            try { $null = [System.IO.Directory]::GetFileSystemEntries($r.Path) } catch { $reach = $false; $em = Get-InnerMessage $_ }
            if ($reach) {
                Add-Result 'sage-ini' 'Sage' $nm 'pass' "$label points to $shown - correct, and the folder opens."
            } else {
                Add-Result 'sage-ini' 'Sage' $nm 'fail' "$label points to the right place ($shown) but this PC cannot open it: $em" (Get-SmbErrorHint $em)
            }
        }

        if ($local -and -not (Test-Path -LiteralPath $local)) {
            Add-Result 'sage-ini-local' 'Sage' "$SageName local folder" 'warn' "$label local folder $local does not exist on this PC $where." "Close and re-open $SageName once. If it still fails, IT: repair the $SageName installation."
        }
    }
}

Invoke-Check 'Sage' 'Sage database ports' {
    if (-not $SagePorts.Count) {
        Add-Result 'sage-ports' 'Sage' "$SageName database service" 'skip' 'No Sage database ports set in config.psd1 (SagePorts).'
        return
    }
    $t = if ($S.SmbHost) { $S.SmbHost } elseif ($S.Targets.Count) { $S.Targets[0] } else { $null }
    if (-not $t) { return }
    foreach ($sp in $SagePorts) {
        $r = Test-TcpPort $t ([int]$sp.Port) 3000
        $nm = "$($sp.Name) - port $($sp.Port)"
        if ($r.Open) {
            Add-Result ('sage-port-' + $sp.Port) 'Sage' $nm 'pass' "Database service on $t answered in $($r.Ms) ms."
        } else {
            $S.SagePortFail = $true
            $why = if ($r.Refused) { 'refused - the service is probably stopped' } else { 'no reply - service stopped or blocked by the server firewall' }
            Add-Result ('sage-port-' + $sp.Port) 'Sage' $nm 'fail' "No connection to $t`:$($sp.Port) ($why)." "IT: on the server, check the $($sp.Name) service is running (services.msc) and the server firewall allows TCP port $($sp.Port)."
        }
    }
}

# ============================================================================
#  8. INTERNET
# ============================================================================
Write-Section 'the internet'
$netFail = if ($InternetRequired) { 'fail' } else { 'warn' }

Invoke-Check 'Internet' 'Internet name lookup' {
    try {
        $null = [System.Net.Dns]::GetHostAddresses($InternetHost)
        Add-Result 'inet-dns' 'Internet' 'Internet name lookup (DNS)' 'pass' "Found $InternetHost."
    } catch {
        $S.InternetDown = $true
        Add-Result 'inet-dns' 'Internet' 'Internet name lookup (DNS)' $netFail "Cannot look up $InternetHost`: $(Get-InnerMessage $_)" 'Internet names cannot be found - DNS or internet link is down. IT: check the router / internet connection.'
    }
}

Invoke-Check 'Internet' 'Internet access' {
    try {
        $r = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 8 -ErrorAction Stop
        if ($r.Content -match 'Microsoft Connect Test') {
            Add-Result 'inet-http' 'Internet' 'Internet access' 'pass' 'Internet is reachable.'
        } else {
            Add-Result 'inet-http' 'Internet' 'Internet access' 'warn' 'Got an unexpected page - a login page/proxy is in the way.' 'The network may need a browser sign-in (hotspot/captive portal) or a proxy is interfering.'
        }
    } catch {
        $S.InternetDown = $true
        Add-Result 'inet-http' 'Internet' 'Internet access' $netFail "No internet: $(Get-InnerMessage $_)" 'The internet is not reachable from this PC. Sage on the local server can still work; check the router/internet link if you need online features.'
    }
    try {
        $r2 = Invoke-WebRequest -Uri 'https://www.google.com/generate_204' -UseBasicParsing -TimeoutSec 8 -ErrorAction Stop
        Add-Result 'inet-https' 'Internet' 'Secure websites (HTTPS)' 'pass' "OK (HTTP $($r2.StatusCode))."
    } catch {
        if (-not $S.InternetDown) {
            Add-Result 'inet-https' 'Internet' 'Secure websites (HTTPS)' 'warn' "HTTPS failed: $(Get-InnerMessage $_)" 'Normal websites load but secure ones fail - check the PC date/time, proxy or web-filter settings.'
        }
    }
}

# ============================================================================
#  VERDICT
# ============================================================================
Write-Section 'results and preparing your report'

$failList = @($Results | Where-Object { $_.status -eq 'fail' })
$warnList = @($Results | Where-Object { $_.status -eq 'warn' })
$level = if ($failList.Count) { 'problem' } elseif ($warnList.Count) { 'attention' } else { 'ok' }
$serverDesc = if ($ServerName) { $ServerName } else { 'the server' }

$headline = ''; $explain = ''
if ($S.NoNetwork) {
    $headline = 'This PC is not connected to the network'
    $explain  = 'No working network connection was found, so the PC cannot reach the server. Check the network cable or Wi-Fi, then restart the PC.'
} elseif ($S.GatewayDown) {
    $headline = 'This PC cannot reach the office network'
    $explain  = 'The PC has a network address but the office router/switch is not answering. Check the cable and the switch. If several PCs are affected, the network equipment is at fault.'
} elseif ($S.WorkstationDown) {
    $headline = 'A Windows service needed for shared folders is stopped'
    $explain  = 'The "Workstation" service is not running, so this PC cannot open any shared folder. Restart the PC; if it continues, IT must re-enable the service.'
} elseif ($S.Targets.Count -and -not $S.SmbOpen -and -not $S.ServerPingOK) {
    $headline = "The server ($serverDesc) cannot be reached"
    $explain  = 'The server did not answer at all. It may be switched off, asleep, unplugged, or its IP address has changed. Check the server first - if other PCs also cannot connect, the problem is the server.'
} elseif ($S.Targets.Count -and -not $S.SmbOpen) {
    $headline = 'The server is on, but file sharing is blocked'
    $explain  = 'The server answers ping but refuses file-sharing connections (port 445). Usually the server firewall, a stopped "Server" service, or security software on the server.'
} elseif ($S.Login -eq 'failed') {
    $headline = 'Signing in to the server failed'
    $explain  = $S.LoginTech
} elseif ($S.ShareFailHint) {
    $headline = 'The shared Sage folder cannot be opened'
    $explain  = $S.ShareFailHint
} elseif ($S.SagePortFail) {
    $headline = "The $SageName database service is not responding"
    $explain  = "The server is reachable, but the $SageName database service on it did not answer. IT should check that service is running on the server."
} elseif ($S.SageDataFail) {
    $headline = "There is a problem with the $SageName data files"
    $explain  = "The server is reachable but the $SageName data folder/file could not be used. See the $SageName section below."
} elseif ($S.ShareWriteFail) {
    $headline = 'You can read the Sage folder but cannot save to it'
    $explain  = 'Sage needs permission to change files in its data folder. IT must give this user Modify permission.'
} elseif ($S.DriveProblem) {
    $headline = 'The Sage network drive is missing or disconnected'
    $explain  = 'The server and shared folder work, but the drive letter Sage uses is not connected. Re-map it (see "Shared folders" below).'
} elseif ($level -eq 'problem') {
    $f = $failList[0]
    $headline = "Problem found: $($f.name)"
    $explain  = if ($f.fix) { $f.fix } else { $f.detail }
} elseif ($S.InternetDown) {
    $headline = "$SageName connection is OK - but there is no internet"
    $explain  = "This PC can reach the server and $SageName. Only the internet is down, which matters only for email, updates or online features."
} elseif ($S.DnsProblem) {
    $headline = 'Working, but the server name is not set up correctly'
    $explain  = 'The server works by IP address but not by name, or the name points to the wrong address. This can cause intermittent problems.'
} elseif ($S.Slow) {
    $headline = 'Connected - but the network is slow or unstable'
    $explain  = "$SageName will work but may be slow, freeze, or show connection errors. See the warnings below."
} elseif ($level -eq 'attention') {
    $headline = 'Connected - with some warnings'
    $explain  = "$SageName should work, but the items marked Warning may cause slowness or occasional errors."
} else {
    $headline = 'Everything looks good'
    $explain  = "This PC can reach the server, open the shared folder and talk to $SageName. If $SageName still shows an error, send this report to IT together with a screenshot of the error."
}

# Plain-language version for the person at the PC (no technical words)
$tipRestart = 'Restart your computer, then run this check again.'
$tipCable   = 'Check the network cable is pushed in firmly at both ends (or that Wi-Fi is on).'
$tipAsk     = "Ask a colleague if $SageName works on their computer. If it doesn't work for them either, the problem is the server, not your computer."
$userTitle  = switch ($level) { 'ok' { 'All good!' } 'attention' { 'Working, with small issues' } default { 'Something needs fixing' } }
$userTips   = @()
if ($S.NoNetwork) {
    $userMessage = 'Your computer is not connected to the network.'
    $userTips = @($tipCable, $tipRestart)
} elseif ($S.GatewayDown) {
    $userMessage = "Your computer can't reach the office network."
    $userTips = @($tipCable, $tipAsk)
} elseif ($S.WorkstationDown) {
    $userMessage = "A part of Windows that's needed to reach the server isn't running."
    $userTips = @($tipRestart)
} elseif ($S.Targets.Count -and -not $S.SmbOpen -and -not $S.ServerPingOK) {
    $userMessage = "Your computer can't reach the $SageName server."
    $userTips = @($tipAsk, $tipRestart)
} elseif ($S.Targets.Count -and -not $S.SmbOpen) {
    $userMessage = "The $SageName server is on, but it isn't letting your computer in. IT needs to fix this."
    $userTips = @($tipAsk)
} elseif ($S.Login -eq 'failed') {
    $userMessage = $S.LoginUser
    $userTips = @($S.LoginTips)
} elseif ($S.ShareFailHint) {
    $userMessage = "Your computer can't open the $SageName folder on the server."
    $userTips = @($tipRestart)
} elseif ($S.SagePortFail) {
    $userMessage = "The $SageName server isn't answering $SageName. IT needs to check the server."
    $userTips = @($tipAsk)
} elseif ($S.SageDataFail) {
    $userMessage = "There's a problem opening the $SageName company data."
    $userTips = @("Close $SageName, wait one minute and open it again.", $tipAsk)
} elseif ($S.ShareWriteFail) {
    $userMessage = "You can open $SageName files, but your computer isn't allowed to save changes. IT needs to fix this."
} elseif ($S.DriveProblem) {
    $userMessage = "The $SageName drive on your computer is disconnected."
    $userTips = @("Open File Explorer, click 'This PC', and double-click the $SageName drive. Then try $SageName again.", $tipRestart)
} elseif ($level -eq 'problem' -and @($failList | Where-Object { $_.category -ne 'Internet' }).Count) {
    $userMessage = 'Something on this computer needs attention from IT.'
    $userTips = @($tipRestart)
} elseif ($S.InternetDown) {
    $userMessage = "Your $SageName connection is fine, but the internet isn't working."
    $userTips = @($tipCable)
} elseif ($S.Slow) {
    $userMessage = "$SageName should work, but the network is slow, so $SageName may freeze or be slow."
    $userTips = @($tipRestart)
} elseif ($level -eq 'attention') {
    $userMessage = "$SageName should work normally. A few small things could be improved - IT can look at the report."
    if (@($warnList | Where-Object { $_.id -eq 'pc-uptime' }).Count) { $userTips = @($tipRestart) }
} else {
    $userMessage = "Your computer is connected to $SageName properly."
    $userTips = @("If $SageName still shows an error, take a photo or screenshot of the error and send it to IT with this report.")
}

$advice = @(@($failList) + @($warnList) | Where-Object { $_.fix } | Select-Object -First 5 | ForEach-Object { [pscustomobject]@{ name = $_.name; fix = $_.fix; status = $_.status } })

$counts = [ordered]@{
    pass = @($Results | Where-Object { $_.status -eq 'pass' }).Count
    warn = $warnList.Count
    fail = $failList.Count
    info = @($Results | Where-Object { $_.status -eq 'info' }).Count
    skip = @($Results | Where-Object { $_.status -eq 'skip' }).Count
}

# ----------------------------------------------------------------------------
#  Summary text (for clipboard / WhatsApp / email) - plain ASCII
# ----------------------------------------------------------------------------
$levelWord = switch ($level) { 'ok' { 'ALL OK' } 'attention' { 'WARNINGS' } default { 'PROBLEM FOUND' } }
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("*Sage Network Check* - $env:COMPUTERNAME ($env:USERDOMAIN\$env:USERNAME)")
[void]$sb.AppendLine(("{0} | Server: {1} {2}" -f (Get-Date -Format 'dd-MMM-yyyy HH:mm'), $ServerName, $(if ($ServerIP) { "($ServerIP)" } else { '' })).Trim())
[void]$sb.AppendLine("PC IP: $($S.LocalIP) | $($S.OsName) $($S.OsVer)")
[void]$sb.AppendLine('')
[void]$sb.AppendLine("RESULT: $levelWord - $headline")
if ($failList.Count -or $warnList.Count) {
    [void]$sb.AppendLine('')
    foreach ($r in (@($failList) + @($warnList) | Select-Object -First 12)) {
        [void]$sb.AppendLine(('[{0}] {1}: {2}' -f $r.status.ToUpper(), $r.name, $r.detail))
    }
}
[void]$sb.AppendLine('')
[void]$sb.AppendLine(("Passed {0} | Warnings {1} | Failed {2}" -f $counts.pass, $counts.warn, $counts.fail))
$summaryCore = $sb.ToString().TrimEnd()

# ----------------------------------------------------------------------------
#  Write the report
# ----------------------------------------------------------------------------
$reportDir = Join-Path $Here 'Reports'
try {
    if (-not (Test-Path $reportDir)) { New-Item -ItemType Directory -Path $reportDir -Force -ErrorAction Stop | Out-Null }
    $probe = Join-Path $reportDir '.write-test'
    Set-Content -Path $probe -Value 'x' -ErrorAction Stop; Remove-Item $probe -Force
} catch {
    $reportDir = Join-Path $env:LOCALAPPDATA 'SageNetCheck\Reports'
    New-Item -ItemType Directory -Path $reportDir -Force | Out-Null
}
$stamp      = Get-Date -Format 'yyyyMMdd-HHmmss'
$baseName   = "{0}_{1}" -f $env:COMPUTERNAME, $stamp
$pagePath   = Join-Path $reportDir ($baseName + '.html')     # simple page the user sees
$pdfPath    = Join-Path $reportDir ($baseName + '.pdf')      # full report for IT
$pdfName    = 'Sage-Check_{0}_{1}.pdf' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HHmm')

$templatePath = Join-Path $Here 'report-template.html'
if (-not (Test-Path $templatePath)) {
    Write-Host "   report-template.html is missing from $Here" -ForegroundColor Red
    if (-not $NoPause) { Read-Host 'Press Enter to close' }
    exit 1
}
$template = [IO.File]::ReadAllText($templatePath, [Text.Encoding]::UTF8)

# Build the report data step by step (avoids a Windows PowerShell 5.1 bug
# "Argument types do not match" with large nested hashtable literals).
function Get-S([string]$Key) { if ($S.ContainsKey($Key) -and $null -ne $S[$Key]) { return [string]$S[$Key] } return '' }
function New-ReportData {
    $sup = [ordered]@{}
    $sup['name'] = [string]$SupportName; $sup['email'] = [string]$SupportEmail; $sup['whatsapp'] = [string]$SupportWhatsApp

    $srv = [ordered]@{}
    $srv['name'] = [string]$ServerName; $srv['ip'] = [string]$ServerIP
    $srv['targets'] = [string[]]@(@($S['Targets']) | Where-Object { $_ } | ForEach-Object { [string]$_ })

    $osText = ('{0} {1}' -f (Get-S 'OsName'), (Get-S 'OsVer')).Trim()
    $sys = [ordered]@{}
    $sys['os'] = $osText; $sys['build'] = Get-S 'OsBuild'; $sys['model'] = Get-S 'Model'; $sys['domain'] = Get-S 'Domain'
    $sys['ip'] = Get-S 'LocalIP'; $sys['prefix'] = Get-S 'Prefix'; $sys['gateway'] = Get-S 'Gateway'
    $sys['dns'] = Get-S 'Dns'; $sys['adapter'] = Get-S 'Adapter'; $sys['uptime'] = Get-S 'Uptime'

    $ver = [ordered]@{}
    $ver['level'] = [string]$level; $ver['headline'] = [string]$headline; $ver['explain'] = [string]$explain
    $ver['advice'] = @($advice)
    $ver['userTitle'] = [string]$userTitle; $ver['userMessage'] = [string]$userMessage
    $ver['userTips'] = [string[]]@(@($userTips) | Where-Object { $_ } | ForEach-Object { [string]$_ })

    $d = [ordered]@{}
    $d['tool']         = 'Sage Network Check'
    $d['version']      = [string]$ScriptVersion
    $d['generated']    = (Get-Date).ToString('dddd dd MMMM yyyy, HH:mm')
    $d['generatedIso'] = (Get-Date).ToString('s')
    $d['durationSec']  = [int][math]::Round(((Get-Date) - $StartTime).TotalSeconds, 0)
    $d['computer']     = [string]$env:COMPUTERNAME
    $d['user']         = ('{0}\{1}' -f $env:USERDOMAIN, $env:USERNAME)
    $d['company']      = [string]$CompanyName
    $d['sageName']     = [string]$SageName
    $d['support']      = $sup
    $d['server']       = $srv
    $d['system']       = $sys
    $d['verdict']      = $ver
    $d['counts']       = $counts
    $d['results']      = @($Results)
    $d['summaryText']  = [string]$summaryCore
    $d['pdfName']      = [string]$pdfName
    return $d
}

$json = $null
try {
    $reportData = New-ReportData
    $json = $reportData | ConvertTo-Json -Depth 6 -Compress
} catch {
    Write-Host "   (Report detail problem: $($_.Exception.Message) - using a simpler report.)" -ForegroundColor DarkYellow
}
if (-not $json -or $json -eq 'null') {
    # Safety net: never leave the report empty
    $fb = [ordered]@{}
    $fb['tool'] = 'Sage Network Check'; $fb['version'] = [string]$ScriptVersion
    $fb['generated'] = (Get-Date).ToString('dddd dd MMMM yyyy, HH:mm'); $fb['generatedIso'] = (Get-Date).ToString('s')
    $fb['durationSec'] = 0; $fb['computer'] = [string]$env:COMPUTERNAME; $fb['user'] = ('{0}\{1}' -f $env:USERDOMAIN, $env:USERNAME)
    $fb['company'] = [string]$CompanyName; $fb['sageName'] = [string]$SageName
    $fb['support'] = [ordered]@{}; $fb['support']['name'] = [string]$SupportName; $fb['support']['email'] = [string]$SupportEmail; $fb['support']['whatsapp'] = [string]$SupportWhatsApp
    $fb['server'] = [ordered]@{}; $fb['server']['name'] = [string]$ServerName; $fb['server']['ip'] = [string]$ServerIP; $fb['server']['targets'] = @()
    $fb['system'] = [ordered]@{}
    $fb['verdict'] = [ordered]@{}; $fb['verdict']['level'] = [string]$level; $fb['verdict']['headline'] = [string]$headline; $fb['verdict']['explain'] = [string]$explain; $fb['verdict']['advice'] = @()
    $fb['verdict']['userTitle'] = [string]$userTitle; $fb['verdict']['userMessage'] = [string]$userMessage; $fb['verdict']['userTips'] = @()
    $fb['counts'] = $counts
    $fb['results'] = @($Results | ForEach-Object { $o = [ordered]@{}; foreach ($pp in $_.PSObject.Properties) { $o[$pp.Name] = [string]$pp.Value }; $o })
    $fb['summaryText'] = [string]$summaryCore; $fb['pdfName'] = [string]$pdfName
    $json = $fb | ConvertTo-Json -Depth 6 -Compress
}
$json = $json -replace '</', '<\/'

function New-ReportHtml([string]$Mode, [string]$PdfBase64) {
    return $template.Replace('__MODE__', $Mode).Replace('__PDF_B64__', $PdfBase64).Replace('__REPORT_JSON__', $json)
}
$utf8 = New-Object System.Text.UTF8Encoding($false)

# Find Microsoft Edge (built into Windows 10/11) or Chrome - used to turn the full report into a PDF
function Find-Browser {
    $c = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    foreach ($p in $c) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}

function Convert-HtmlToPdf([string]$Browser, [string]$HtmlFile, [string]$PdfFile) {
    foreach ($hl in @('--headless=new', '--headless')) {
        $profileDir = Join-Path $env:TEMP ('snc_' + [guid]::NewGuid().ToString('N'))
        $argList = @(
            $hl, '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-extensions',
            "--user-data-dir=`"$profileDir`"", '--no-pdf-header-footer', '--print-to-pdf-no-header',
            '--virtual-time-budget=5000', "--print-to-pdf=`"$PdfFile`"", ('"' + ([Uri]$HtmlFile).AbsoluteUri + '"')
        )
        try {
            $proc = Start-Process -FilePath $Browser -ArgumentList $argList -PassThru -WindowStyle Hidden
            if (-not $proc.WaitForExit(60000)) { try { $proc.Kill() } catch { } }
        } catch { }
        Start-Sleep -Milliseconds 500
        Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction SilentlyContinue
        if ((Test-Path -LiteralPath $PdfFile) -and (Get-Item -LiteralPath $PdfFile).Length -gt 2000) { return $true }
    }
    return $false
}

# 1) full report -> PDF
$browser = Find-Browser
$pdfB64  = ''
if ($browser) {
    $tmpHtml = Join-Path $env:TEMP ($baseName + '_full.html')
    [IO.File]::WriteAllText($tmpHtml, (New-ReportHtml 'pdf' ''), $utf8)
    if (Convert-HtmlToPdf $browser $tmpHtml $pdfPath) {
        $pdfB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($pdfPath))
    } else {
        Write-Host '   (Could not create the PDF automatically - the Save button will use Print > Save as PDF.)' -ForegroundColor DarkYellow
    }
    Remove-Item -LiteralPath $tmpHtml -Force -ErrorAction SilentlyContinue
}

# 2) simple page for the user (with the PDF inside it for the Save button)
[IO.File]::WriteAllText($pagePath, (New-ReportHtml 'simple' $pdfB64), $utf8)

# 3) optional automatic copy to the IT folder
if ($ReportUpload) {
    try {
        if ($pdfB64) { Copy-Item -LiteralPath $pdfPath -Destination (Join-Path $ReportUpload $pdfName) -Force -ErrorAction Stop }
        else {
            $fullCopy = Join-Path $ReportUpload ($baseName + '_full.html')
            [IO.File]::WriteAllText($fullCopy, (New-ReportHtml 'pdf' ''), $utf8)
        }
    } catch {
        if ($Detailed) { Write-Host "   Could not copy the report to $ReportUpload : $(Get-InnerMessage $_)" -ForegroundColor DarkYellow }
    }
}

# Keep only the newest N reports
try {
    foreach ($ext in @('*.html', '*.pdf')) {
        Get-ChildItem -Path $reportDir -Filter $ext | Sort-Object LastWriteTime -Descending |
            Select-Object -Skip ([math]::Max($KeepReports, 1)) | Remove-Item -Force -ErrorAction SilentlyContinue
    }
} catch { }

$colour = switch ($level) { 'ok' { 'Green' } 'attention' { 'Yellow' } default { 'Red' } }
Write-Host ''
Write-Host "   $userTitle  $userMessage" -ForegroundColor $colour
Write-Host ''
Write-Host '   Your result is opening now...' -ForegroundColor Gray

if (-not $NoBrowser) {
    $opened = $false
    if ($browser -and $browser -match 'msedge') {
        # Open in Edge so "Save report" lets the user pick a name and folder
        try { Start-Process -FilePath $browser -ArgumentList ('"' + ([Uri]$pagePath).AbsoluteUri + '"'); $opened = $true } catch { }
    }
    if (-not $opened) {
        try { Start-Process -FilePath $pagePath } catch { Write-Host "   Please open: $pagePath" -ForegroundColor Yellow }
    }
}

if (-not $NoPause) { Start-Sleep -Seconds 4 }
exit 0
