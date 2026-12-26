<#
.SYNOPSIS
    TV Toolkit - browse, track and tidy the TV programmes on your NAS or media drive.

.DESCRIPTION
    A Windows PowerShell 5.1 + WPF desktop app. It scans your TV folders, matches each
    show with TVmaze (free, no API key) and shows a poster wall with show info, cast,
    episode pictures and air dates. It finds new, missing and badly named episodes,
    duplicates and problem files, and never renames, moves or deletes anything without
    asking first.

    From a release, double-click "TV Toolkit.cmd" once; it makes a TV Toolkit shortcut (there and in
    the Start menu) that starts this script without a console window. From the repo, use
    "Start TV Toolkit.cmd". There is no exe (see README.md, "Why no exe").

.NOTES
    Version:   see $AppVersion below (matches the newest CHANGELOG.md entry)
    Author:    Jason Rhodes
    Licence:   MIT (see LICENSE)
    Settings:  %APPDATA%\TV Toolkit\ (settings, show matches, cache, logs, backups)
    Show data: TVmaze (https://www.tvmaze.com), CC BY-SA 4.0
#>
$AppName    = 'TV Toolkit'
$AppVersion = '1.05'
$Copyright  = 'Copyright (c) 2026 Jason Rhodes'
$AppId      = 'jason4bury.TV-Toolkit'   # taskbar ID; the shortcut made by New-TVToolkitShortcut.ps1 uses the same one

# TV Toolkit is split into parts, kept in parts\ beside this script (src\parts in the repo). They
# are loaded here, in this order, into this script's own scope, so they work exactly as one script.
. (Join-Path $PSScriptRoot 'parts\01-Core.ps1')
# ===================== UI =====================
$ErrorActionPreference = 'Continue'
# Runs from a release folder (Builds\TV Toolkit v<version>\, started by the TV Toolkit shortcut) or
# from the repo as src\TV-Toolkit.ps1 (started by 'Start TV Toolkit.cmd'). Either way, settings and
# data live in %APPDATA%\TV Toolkit.
$AppDir = $PSScriptRoot
if (-not $AppDir) { $AppDir = Split-Path -Parent $PSCommandPath }
if (-not $AppDir) { $AppDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
# Icon and logo: assets\ beside the script in a release, Source\assets\ (beside src\) in the repo.
$AssetsDir = @((Join-Path $AppDir 'assets'), (Join-Path (Split-Path -Parent $AppDir) 'assets')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
$DataDir = Join-Path ([Environment]::GetFolderPath('ApplicationData')) $AppName
# Before v1.00 everything was kept in a 'Data' folder beside the old App folder (or beside the exe).
# These are the places it could be, so it can be copied across the first time it starts with no
# settings in %APPDATA%. From a release folder they point into Builds\ and are simply not found.
$OldDataDirs = @(
    (Join-Path (Split-Path -Parent $AppDir) 'Data')                      # Source\Data, beside src\ (was beside App\)
    (Join-Path $AppDir 'Data')                                           # beside an old pre-1.00 exe
    (Join-Path (Split-Path -Parent $AppDir) 'Source\Data')               # old exe in Builds\, data in Source\Data
) | Select-Object -Unique
$StartLog = Join-Path $DataDir 'Logs\startup.log'
$StartClock = [Diagnostics.Stopwatch]::StartNew()
function Write-StartLog([string]$Text) {
    try {
        $dir = Split-Path -Parent $StartLog
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::AppendAllText($StartLog, ("[{0}] +{1,5:N1}s  pid {2}  {3}`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $StartClock.Elapsed.TotalSeconds, $PID, $Text))
    } catch { Write-Verbose $_.Exception.Message }
}
try { if ((Test-Path -LiteralPath $StartLog) -and (Get-Item -LiteralPath $StartLog).Length -gt 200KB) { Remove-Item -LiteralPath $StartLog -Force } } catch { Write-Verbose $_.Exception.Message }
Write-StartLog "Starting v$AppVersion (PowerShell $($PSVersionTable.PSVersion), STA=$([Threading.Thread]::CurrentThread.ApartmentState -eq 'STA'))"

trap {
    $msg = ($_ | Out-String) + "`n" + $_.Exception.ToString() + "`nScript stack:`n" + $_.ScriptStackTrace
    Write-StartLog "CRASH: $($_.Exception.Message)"
    try { Add-Content -LiteralPath (Join-Path $DataDir 'Logs\crash.log') -Value ("[{0}] {1}" -f (Get-Date), $msg) } catch { Write-Verbose $_.Exception.Message }
    try { [void][Windows.MessageBox]::Show("TV Toolkit hit a problem and has to close:`n`n$($_.Exception.Message)`n`nDetails were saved to:`n$(Join-Path $DataDir 'Logs\crash.log')", 'TV Toolkit', 'OK', 'Error') } catch { Write-Verbose $_.Exception.Message }
    break
}
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.IO.Compression.FileSystem

# One taskbar button with TV Toolkit's own icon (not PowerShell's), and pinning it pins TV Toolkit.
# Set before any window opens, and the same ID as the shortcut.
try {
    Add-Type -Namespace 'HomeTool' -Name 'Shell' -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
    [void][HomeTool.Shell]::SetCurrentProcessExplicitAppUserModelID($AppId)
} catch { Write-StartLog "No taskbar ID: $($_.Exception.Message)" }

# ---------- one copy at a time ----------
# A second launch asks the running copy to come to the front, then quits. If the running copy
# doesn't answer within a few seconds (stuck), this launch carries on and starts normally.
$script:ShowEvent = $null; $script:AckEvent = $null; $script:Mutex = $null
try {
    $created = $false
    $script:Mutex = New-Object Threading.Mutex($true, 'Local\TVToolkit_Running', [ref]$created)
    $script:ShowEvent = New-Object Threading.EventWaitHandle($false, 'AutoReset', 'Local\TVToolkit_Show')
    $script:AckEvent = New-Object Threading.EventWaitHandle($false, 'AutoReset', 'Local\TVToolkit_Ack')
    if (-not $created) {
        Write-StartLog 'Another copy is already running - asking it to come to the front'
        [void]$script:AckEvent.Reset()
        [void]$script:ShowEvent.Set()
        if ($script:AckEvent.WaitOne(6000)) { Write-StartLog 'Running copy answered - exiting'; exit }
        Write-StartLog 'Running copy did not answer - starting anyway'
    }
} catch { Write-StartLog "Single-instance check skipped: $($_.Exception.Message)" }

# ---------- splash while the main window is built ----------
$Splash = $null
try {
    $splashXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent"
        Width="360" Height="150" WindowStartupLocation="CenterScreen" ShowInTaskbar="True" Topmost="True" Title="TV Toolkit">
    <Border Background="#171B22" BorderBrush="#2C333F" BorderThickness="1" CornerRadius="8">
        <Grid>
            <UniformGrid Rows="1" VerticalAlignment="Top" Height="4">
                <Rectangle Fill="#C9CBCF"/><Rectangle Fill="#F4C542"/><Rectangle Fill="#35C2D6"/><Rectangle Fill="#5CC98A"/><Rectangle Fill="#C55BC9"/><Rectangle Fill="#E5566B"/><Rectangle Fill="#4A79E0"/>
            </UniformGrid>
            <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
                    <Border Background="#F4C542" CornerRadius="5" Padding="7,1" Margin="0,0,9,0"><TextBlock Text="TV" FontFamily="Bahnschrift SemiBold, Segoe UI" FontSize="20" Foreground="#111418"/></Border>
                    <TextBlock Text="Toolkit" FontFamily="Bahnschrift SemiLight, Segoe UI" FontSize="22" Foreground="#E9ECF2" VerticalAlignment="Center"/>
                </StackPanel>
                <TextBlock Name="SplashText" Text="Starting..." Foreground="#98A2B3" FontFamily="Segoe UI" FontSize="12" HorizontalAlignment="Center" Margin="0,14,0,0"/>
            </StackPanel>
        </Grid>
    </Border>
</Window>
'@
    $Splash = [Windows.Markup.XamlReader]::Parse($splashXaml.Replace('Starting...', "Starting version $AppVersion..."))
    $Splash.Show()
    [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Background)
    Write-StartLog 'Splash shown'
} catch { Write-StartLog "Splash skipped: $($_.Exception.Message)" }

# ---------- first run of v1.00: copy the old portable Data folder to %APPDATA% ----------
function Copy-OldDataFolder([string]$From, [string]$To) {
    # Copies every file across, keeping the folder structure, without overwriting anything already there
    $fromRoot = (Get-Item -LiteralPath $From).FullName.TrimEnd('\')
    $n = 0
    foreach ($f in [IO.Directory]::GetFiles($fromRoot, '*', [IO.SearchOption]::AllDirectories)) {
        $target = Join-Path $To $f.Substring($fromRoot.Length + 1)
        if (Test-Path -LiteralPath $target) { continue }
        $dir = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::Copy($f, $target)
        $n++
    }
    return $n
}
$script:MigratedFrom = $null
if (-not (Test-Path -LiteralPath (Join-Path $DataDir 'settings.json'))) {
    $old = @($OldDataDirs | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $_ 'settings.json')) } | Select-Object -First 1)
    if ($old) {
        try {
            Write-StartLog "Copying old data from $($old[0]) to $DataDir"
            if ($Splash) { try { $Splash.FindName('SplashText').Text = 'Moving your data to its new home (first start only)...'; [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Background) } catch { Write-Verbose $_.Exception.Message } }
            $copied = Copy-OldDataFolder $old[0] $DataDir
            $note = "TV Toolkit v1.00 and later keep their settings and data in:`r`n$DataDir`r`n`r`nEverything in this folder was copied there on $(Get-Date -Format 'd MMMM yyyy HH:mm'). Once you've checked TV Toolkit looks right, you can delete this Data folder."
            try { [IO.File]::WriteAllText((Join-Path $old[0] 'MOVED - read me.txt'), $note) } catch { Write-Verbose $_.Exception.Message }
            Write-StartLog "Copied $copied file(s)"
            $script:MigratedFrom = $old[0]
        } catch { Write-StartLog "Couldn't copy the old data: $($_.Exception.Message)" }
    }
}

foreach ($d in @($DataDir, (Join-Path $DataDir 'Cache\series'), (Join-Path $DataDir 'Cache\posters'), (Join-Path $DataDir 'Cache\people'), (Join-Path $DataDir 'Cache\people-large'), (Join-Path $DataDir 'Cache\people-info'), (Join-Path $DataDir 'Cache\backdrops'), (Join-Path $DataDir 'Cache\epthumbs'), (Join-Path $DataDir 'Backups'), (Join-Path $DataDir 'Logs'), (Join-Path $DataDir 'Exports'))) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

$Sync = [hashtable]::Synchronized(@{ Status = ''; Pct = -1 })
$TVT = @{ DataDir = $DataDir; Settings = @{}; Sync = $Sync }
. $CoreScript
$CoreText = $CoreScript.ToString()
Initialize-Net

$DOT = [string][char]0x00B7

. (Join-Path $PSScriptRoot 'parts\02-Settings-look-and-window.ps1')
. (Join-Path $PSScriptRoot 'parts\03-Helpers-and-background-work.ps1')
. (Join-Path $PSScriptRoot 'parts\04-Library-and-show-details.ps1')
. (Join-Path $PSScriptRoot 'parts\05-Pages.ps1')
. (Join-Path $PSScriptRoot 'parts\06-Dialogs-and-events.ps1')
. (Join-Path $PSScriptRoot 'parts\07-Utilities-settings-and-start.ps1')
$Win.Add_Closing({
    try { Save-Settings } catch { Write-StartLog "Couldn't save the settings on closing: $($_.Exception.Message)" }
    if ($script:Lib.Count) { Save-Session }
    # Ask any background work (downloads, checks) to stop so closing doesn't wait for it
    foreach ($j in @($script:Jobs)) { try { [void]$j.PS.BeginStop($null, $null) } catch { Write-Verbose $_.Exception.Message } }
})
Write-StartLog 'Showing main window'
# A display problem in one page shouldn't close the whole app: log it and carry on
$Win.Dispatcher.Add_UnhandledException({
    param($eventSource, $e)
    try { Add-Content -LiteralPath (Join-Path $DataDir 'Logs\crash.log') -Value ("[{0}] (handled) {1}`n{2}`n" -f (Get-Date), $e.Exception.ToString(), $(if ($e.Exception.ErrorRecord) { $e.Exception.ErrorRecord.ScriptStackTrace })) } catch { Write-Verbose $_.Exception.Message }
    try { Set-Status "Something went wrong (details in Logs\crash.log in the data folder): $($e.Exception.Message)" } catch { Write-Verbose $_.Exception.Message }
    $e.Handled = $true
})
[void]$Win.ShowDialog()
$timer.Stop()
Write-StartLog 'Closed'
try { if ($script:Mutex) { $script:Mutex.ReleaseMutex(); $script:Mutex.Dispose() } } catch { Write-Verbose $_.Exception.Message }
