# ---------- helpers ----------
# Message and question boxes in TV Toolkit's own "Test Card" look (they replace Windows' plain grey MessageBox).
# $Kind: Information, Warning, Error or Question; it sets the badge colour and the heading.
# $Buttons: the first is the main (cyan) button and is pressed by Enter; the last is pressed by Esc or the window's X.
# Returns the text of the button pressed.
$script:MsgKinds = @{
    Information = @{ Glyph = 'i';               Color = '#35C2D6'; Heading = 'Good to know' }
    Warning     = @{ Glyph = '!';               Color = '#F0A04B'; Heading = 'Heads up' }
    Error       = @{ Glyph = [string][char]0xD7; Color = '#E5566B'; Heading = 'Something went wrong' }
    Question    = @{ Glyph = '?';               Color = '#F4C542'; Heading = 'Just checking' }
}
$MsgXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="TV Toolkit" Width="460" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize" ShowInTaskbar="False"
        Background="#101318" Foreground="#E9ECF2" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
    <Window.Resources>
<!--THEME-->
    </Window.Resources>
    <DockPanel Background="#101318">
        <UniformGrid DockPanel.Dock="Top" Rows="1" Height="4">
            <Rectangle Fill="#C9CBCF"/><Rectangle Fill="#F4C542"/><Rectangle Fill="#35C2D6"/><Rectangle Fill="#5CC98A"/>
            <Rectangle Fill="#C55BC9"/><Rectangle Fill="#E5566B"/><Rectangle Fill="#4A79E0"/>
        </UniformGrid>
        <Border DockPanel.Dock="Top" Background="#13171D" BorderBrush="{StaticResource Line}" BorderThickness="0,0,0,1" Padding="20,12">
            <StackPanel Orientation="Horizontal">
                <Border x:Name="mBadge" Width="28" Height="28" CornerRadius="14" VerticalAlignment="Center">
                    <TextBlock x:Name="mGlyph" FontFamily="Bahnschrift SemiBold, Segoe UI" FontSize="16" Foreground="#111418" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <TextBlock x:Name="mHeading" Style="{StaticResource H2}" Margin="12,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
        </Border>
        <StackPanel Margin="20,16,20,18">
            <ScrollViewer MaxHeight="420" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
                <TextBox x:Name="mText" Style="{StaticResource BareText}" IsReadOnly="True" IsTabStop="False" TextWrapping="Wrap" FontSize="13.5" VerticalContentAlignment="Top"/>
            </ScrollViewer>
            <StackPanel x:Name="mButtons" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0"/>
        </StackPanel>
    </DockPanel>
</Window>
'@
function Show-TVMessage([string]$Text, [string]$Kind = 'Information', [string[]]$Buttons = @('OK'), [string]$Heading = '') {
    if (-not $script:MsgKinds.ContainsKey($Kind)) { $Kind = 'Information' }
    $k = $script:MsgKinds[$Kind]
    if (-not $Heading) { $Heading = $k.Heading }
    if (-not $Buttons -or $Buttons.Count -eq 0) { $Buttons = @('OK') }
    $cancel = $Buttons[-1]
    # sit on top of whichever TV Toolkit window is in front (the main window, or a dialog that's open)
    $owner = $null
    try {
        if ($Win -and $Win.IsVisible) {
            $owner = $Win
            foreach ($o in $Win.OwnedWindows) { if ($o.IsVisible -and $o.IsActive) { $owner = $o } }
        }
    } catch { $owner = $null }   # no main window to sit over yet: the box centres on the screen instead
    $d = New-Window $MsgXaml
    $w = $d.Window; $u = $d.UI
    # wide enough for the buttons in one row (about 7.5 px a letter plus padding), and wider for a long message
    $need = 48; foreach ($bt in $Buttons) { $need += [int]($bt.Length * 7.5) + 38 }
    $width = 460; if ($Text.Length -gt 380) { $width = 560 }; if ($need -gt $width) { $width = [math]::Min(720, $need) }
    $w.Width = $width
    try { if ($Win -and $Win.Icon) { $w.Icon = $Win.Icon } } catch { Write-Verbose $_.Exception.Message }
    if ($owner) { try { $w.Owner = $owner } catch { $owner = $null } }   # owner window already closing: centre on the screen instead
    if (-not $owner) { $w.WindowStartupLocation = 'CenterScreen'; $w.Topmost = $true; $w.ShowInTaskbar = $true }
    $u.mBadge.Background = (New-Object Windows.Media.BrushConverter).ConvertFromString($k.Color)   # bright in both looks, like the badges
    $u.mGlyph.Text = $k.Glyph
    $u.mHeading.Text = $Heading
    $u.mText.Text = $Text
    # main button first, as in TV Toolkit's other windows ("Use this show", then Cancel)
    for ($i = 0; $i -lt $Buttons.Count; $i++) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $Buttons[$i]; $b.Tag = $Buttons[$i]
        if ($i -eq 0) { $b.Style = $w.FindResource('AccentButton'); $b.IsDefault = $true }
        if ($i -eq $Buttons.Count - 1) { $b.IsCancel = $true; $b.Margin = New-Object Windows.Thickness 0 }
        $b.Add_Click({ param($s, $e) $bw = [Windows.Window]::GetWindow($s); $bw.Tag = [string]$s.Tag; $bw.Close() })
        [void]$u.mButtons.Children.Add($b)
    }
    # focus the safe (last) button, so a stray Space doesn't confirm; Enter still presses the main one
    $w.Add_ContentRendered({ param($s, $e) try { $bp = $s.FindName('mButtons'); [void]$bp.Children[$bp.Children.Count - 1].Focus() } catch { Write-Verbose $_.Exception.Message } })
    [void]$w.ShowDialog()
    if ($w.Tag) { return [string]$w.Tag }
    return $cancel
}
# Tell something with an OK button, or ask Yes/No. $Title is kept for older calls; anything other than the app name becomes the heading.
function Show-Msg([string]$Text, [string]$Title = 'TV Toolkit', [string]$Icon = 'Information') {
    $h = ''; if ($Title -and $Title -ne $AppName) { $h = $Title }
    [void](Show-TVMessage $Text $Icon @('OK') $h)
}
function Confirm-Action([string]$Text, [string]$Title = 'TV Toolkit', [string]$YesText = 'Yes', [string]$NoText = 'No') {
    $h = ''; if ($Title -and $Title -ne $AppName) { $h = $Title }
    return ((Show-TVMessage $Text 'Question' @($YesText, $NoText) $h) -eq $YesText)
}
function Set-Status([string]$t) { $ui.txtStatus.Text = $t }
function Get-Bitmap([string]$Path, [int]$Width = 0) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
    $fs = $null
    try {
        $fs = [IO.File]::OpenRead($Path)
        $b = New-Object Windows.Media.Imaging.BitmapImage
        $b.BeginInit()
        $b.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $b.CreateOptions = [Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile
        if ($Width -gt 0) { $b.DecodePixelWidth = $Width }
        $b.StreamSource = $fs
        $b.EndInit()
        $b.Freeze()
        return $b
    } catch { return $null } finally { if ($fs) { $fs.Dispose() } }   # a missing or damaged picture just isn't shown (called for every poster, so not logged)
}
function Get-HashName([string]$s) {
    $md5 = [Security.Cryptography.MD5]::Create()
    return (($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($s)) | ForEach-Object { $_.ToString('x2') }) -join '')
}
function Get-ShowPosterPath($show) {
    $m = $script:MatchMap[$show.Folder]
    if ($m -and $m.Id -gt 0) { $p = Get-PosterCachePath $m.Id; if (Test-Path -LiteralPath $p) { return $p } }
    $lp = Join-Path $DataDir ("Cache\posters\local-" + (Get-HashName $show.Folder) + '.jpg')
    if (Test-Path -LiteralPath $lp) { return $lp }
    return $null
}
function Format-SizeWhole([double]$bytes) {
    if ($bytes -ge 1TB) { return ('{0:N0} GB' -f [math]::Round($bytes / 1GB)) }
    if ($bytes -ge 1GB) { return ('{0:N0} GB' -f [math]::Round($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N0} MB' -f [math]::Round($bytes / 1MB)) }
    return (Format-Size $bytes)
}
function Get-ShowQuality($show) {
    $c = @{}; foreach ($f in $show.Files) { if ($f.Res -ne '?') { $c[$f.Res] = [int]$c[$f.Res] + 1 } }
    if ($c.Count -eq 0) { return '' }
    $top = $c.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
    if ($c.Count -gt 1) { return "$($top.Key)+" }
    return $top.Key
}
function Set-LibView([string]$v) {
    $TVT.Settings.LibView = $v
    if ($v -eq 'list') {
        $ui.svShows.Visibility = 'Collapsed'; $ui.dgLibList.Visibility = 'Visible'; $ui.dgLibList.ItemsSource = $ui.icShows.ItemsSource
        $ui.btnViewList.Background = $Win.FindResource('AccentDim'); $ui.btnViewPosters.ClearValue([Windows.Controls.Control]::BackgroundProperty)
    } else {
        $ui.dgLibList.Visibility = 'Collapsed'; $ui.svShows.Visibility = 'Visible'
        $ui.btnViewPosters.Background = $Win.FindResource('AccentDim'); $ui.btnViewList.ClearValue([Windows.Controls.Control]::BackgroundProperty)
    }
}
function Update-HeadStats {
    $eps = 0; $size = [int64]0; foreach ($s in $script:Lib.Values) { $eps += $s.EpisodeCount; $size += $s.Size }
    # The little numbers in the top bar - each one is a shortcut to the page that explains it
    $sub = [Windows.Media.Brush]$Win.FindResource('Text')
    $items = New-Object System.Collections.Generic.List[object]
    $nNew = 0; $cutoff = Get-NewCutoff; foreach ($sh in $script:Lib.Values) { $nNew += (Get-ShowCounts $sh $cutoff).New }
    if ($nNew -gt 0) { $items.Add([pscustomobject]@{ Value = "$nNew"; Label = 'new'; Go = 'tNew'; Tip = "$nNew episode(s) arrived recently - click to see them"; Brush = [Windows.Media.Brush]$Win.FindResource('Good') }) }
    $items.Add([pscustomobject]@{ Value = "$($script:Lib.Count)"; Label = 'shows'; Go = 'tLibrary'; Tip = 'Show the library'; Brush = $sub })
    $items.Add([pscustomobject]@{ Value = "$eps"; Label = 'episodes'; Go = 'tStats'; Tip = 'Library stats'; Brush = $sub })
    $items.Add([pscustomobject]@{ Value = (Format-SizeWhole $size); Label = 'used'; Go = 'tStats'; Tip = 'Space your TV takes up - click for stats'; Brush = $sub })
    $free = [double]0; $total = [double]0; $letters = @{}
    foreach ($r in @($TVT.Settings.Roots)) { if ("$r" -match '^([A-Za-z]):') { $letters[$Matches[1].ToUpper()] = $true } }
    foreach ($l in $letters.Keys) { try { $di = [IO.DriveInfo]::new($l); if ($di.IsReady) { $free += $di.AvailableFreeSpace; $total += $di.TotalSize } } catch { Write-Verbose $_.Exception.Message } }
    if ($total -gt 0) {
        $pct = ($total - $free) / $total * 100
        $fb = $(if ($pct -ge 90) { 'Bad' } elseif ($pct -ge 75) { 'Warn' } else { 'Text' })
        $ft = $(if ($free -ge 1TB) { '{0:N1} TB' -f ($free / 1TB) } else { '{0:N0} GB' -f ($free / 1GB) })
        $items.Add([pscustomobject]@{ Value = $ft; Label = 'free'; Go = 'tStats'; Tip = ("Free space on {0} ({1:N0}% used) - click for the drive details on Stats" -f (($letters.Keys | Sort-Object | ForEach-Object { "$($_):" }) -join ' '), $pct); Brush = [Windows.Media.Brush]$Win.FindResource($fb) })
    }
    $ui.icHeadStats.ItemsSource = $items.ToArray()
    $lib = Join-Path $DataDir 'library.tsv'
    if (Test-Path -LiteralPath $lib) {
        $t = (Get-Item -LiteralPath $lib).LastWriteTime
        $ui.txtLastScan.Text = $(if ($t.Date -eq (Get-Date).Date) { "today $($t.ToString('HH:mm'))" } elseif ($t.Date -eq (Get-Date).Date.AddDays(-1)) { "yesterday $($t.ToString('HH:mm'))" } else { $t.ToString('d MMM HH:mm') })
        $ui.btnScan.ToolTip = "Read the TV folders again (F5)`nLast scanned $($t.ToString('dddd d MMM, HH:mm'))"
    } else { $ui.txtLastScan.Text = 'never scanned' }
}
function Get-Today { return (Get-Date).ToString('yyyy-MM-dd') }
function Get-Initials([string]$name) {
    $ini = (($name -split '\s+' | Where-Object { $_ -match '^\w' } | ForEach-Object { $_.Substring(0, 1).ToUpper() }) -join '')
    if ($ini.Length -gt 2) { $ini = $ini.Substring(0, 1) + $ini.Substring($ini.Length - 1) }
    return $ini
}
function Get-PersonKey($c) { $perId = 0; try { $perId = [int]$c.PersonId } catch { Write-Verbose $_.Exception.Message }; if ($perId -gt 0) { return "p$perId" }; return "n:" + "$($c.Name)".ToLowerInvariant() }
function Get-PersonPhotoPath([string]$url) { if (-not $url) { return '' }; return (Join-Path $DataDir ("Cache\people\" + (Get-HashName $url) + '.jpg')) }
function Get-CachedBitmap([string]$path, [int]$width) {
    if (-not $path) { return $null }
    $k = "$width|$path"
    if (-not $script:BitmapCache.ContainsKey($k)) {
        if (-not (Test-Path -LiteralPath $path)) { return $null }
        $script:BitmapCache[$k] = [Windows.Media.ImageSource](Get-Bitmap $path $width)
    }
    return $script:BitmapCache[$k]
}
function Format-Date([string]$d) { try { return ([datetime]::ParseExact($d.Substring(0, 10), 'yyyy-MM-dd', $null)).ToString('d MMM yyyy') } catch { return $d } }   # not a yyyy-MM-dd date: shown as it is
function Open-InExplorer([string]$path) {
    if (-not $path) { return }
    if (Test-Path -LiteralPath $path -PathType Leaf) { Start-Process explorer.exe "/select,`"$path`"" }
    elseif (Test-Path -LiteralPath $path) { Start-Process explorer.exe "`"$path`"" }
    else { Show-Msg "Can't find:`n$path" 'TV Toolkit' 'Warning' }
}

# ---------- background work ----------
$script:Jobs = New-Object System.Collections.ArrayList
$script:BusyGroups = @{}
function Start-Work([string]$Label, [scriptblock]$Work, [object[]]$ArgList = @(), [scriptblock]$OnDone = $null, [string]$Group = '', $Context = $null, [switch]$Sta) {
    if ($Group -and $script:BusyGroups[$Group]) {
        Show-Msg "Still busy with: $($script:BusyGroups[$Group])`n`nTry again when it has finished." 'TV Toolkit' 'Information'
        return $false
    }
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = $(if ($Sta) { 'STA' } else { 'MTA' })
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($core, $dataDir, $settings, $sync, $work, $argv)
        $ErrorActionPreference = 'Stop'
        $script:TVT = @{ DataDir = $dataDir; Settings = $settings; Sync = $sync }
        . ([scriptblock]::Create($core))
        Initialize-Net
        & ([scriptblock]::Create($work)) @argv
    })
    [void]$ps.AddArgument($CoreText).AddArgument($DataDir).AddArgument($TVT.Settings.Clone()).AddArgument($Sync).AddArgument($Work.ToString()).AddArgument($ArgList)
    $Sync.Status = "$Label..."; $Sync.Pct = -1
    $h = $ps.BeginInvoke()
    [void]$script:Jobs.Add(@{ PS = $ps; RS = $rs; H = $h; OnDone = $OnDone; Label = $Label; Group = $Group; Context = $Context })
    if ($Group) { $script:BusyGroups[$Group] = $Label }
    $ui.pbStatus.Visibility = 'Visible'
    return $true
}
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    if ($script:ShowEvent -and $script:ShowEvent.WaitOne(0)) {
        try {
            if ($Win.WindowState -eq 'Minimized') { $Win.WindowState = 'Maximized' }
            $Win.Show(); $Win.Activate() | Out-Null
            $Win.Topmost = $true; $Win.Topmost = $false
            [void]$Win.Focus()
        } catch { Write-Verbose $_.Exception.Message }
        try { [void]$script:AckEvent.Set() } catch { Write-Verbose $_.Exception.Message }
    }
    if ($script:Jobs.Count -gt 0) {
        $ui.txtStatus.Text = $Sync.Status
        if ($Sync.Pct -ge 0) { $ui.pbStatus.IsIndeterminate = $false; $ui.pbStatus.Value = $Sync.Pct } else { $ui.pbStatus.IsIndeterminate = $true }
    }
    foreach ($j in @($script:Jobs)) {
        if (-not $j.H.IsCompleted) { continue }
        [void]$script:Jobs.Remove($j)
        if ($j.Group) { $script:BusyGroups.Remove($j.Group) }
        $res = $null; $err = $null
        try { $res = $j.PS.EndInvoke($j.H) } catch { $err = $_.Exception.InnerException; if (-not $err) { $err = $_.Exception } }
        $errText = $null
        if ($err) { $errText = $err.Message }
        elseif ((-not $res -or $res.Count -eq 0) -and $j.PS.Streams.Error.Count -gt 0) { $errText = ($j.PS.Streams.Error | Select-Object -First 2 | ForEach-Object { $_.ToString() }) -join "`n" }
        try { $j.PS.Dispose(); $j.RS.Close(); $j.RS.Dispose() } catch { Write-Verbose $_.Exception.Message }
        if ($script:Jobs.Count -eq 0) { $ui.pbStatus.Visibility = 'Hidden'; $ui.txtStatus.Text = $Sync.Status }
        if ($j.OnDone) {
            try { & $j.OnDone $res $errText $j.Context } catch { Show-Msg "Something went wrong after '$($j.Label)':`n$($_.Exception.Message)" 'TV Toolkit' 'Warning' }
        } elseif ($errText) { Set-Status "$($j.Label): $errText" }
    }
})
$timer.Start()

