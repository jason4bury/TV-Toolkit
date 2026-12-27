# ---------- events: utilities ----------
function New-Backup([string]$Reason = '') {
    $stage = Join-Path $env:TEMP ("tvt-backup-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    foreach ($f in 'settings.json', 'matches.tsv', 'series-index.tsv', 'new-dismissed.tsv') {
        $p = Join-Path $DataDir $f; if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $stage }
    }
    $zip = Join-Path $DataDir ("Backups\TVToolkit-backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + $Reason + '.zip')
    [IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip)
    Remove-Item -LiteralPath $stage -Recurse -Force
    Get-ChildItem -LiteralPath (Join-Path $DataDir 'Backups') -Filter '*.zip' | Sort-Object Name -Descending | Select-Object -Skip 15 | Remove-Item -Force -ErrorAction SilentlyContinue
    return $zip
}
function Import-DataZip([string]$zipPath) {
    $tmp = Join-Path $env:TEMP ("tvt-restore-" + [guid]::NewGuid().ToString('N'))
    [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $tmp)
    $n = 0
    foreach ($f in 'settings.json', 'matches.tsv', 'series-index.tsv', 'new-dismissed.tsv') {
        $p = Join-Path $tmp $f; if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $DataDir $f) -Force; $n++ }
    }
    Remove-Item -LiteralPath $tmp -Recurse -Force
    return $n
}
function Import-SavedData {
    Import-Settings
    Set-SettingsForm
    $script:MatchMap = Import-Matches
    $script:Dismissed = @{}
    foreach ($kv in (Read-TsvMap (Join-Path $DataDir 'new-dismissed.tsv')).GetEnumerator()) { $script:Dismissed[$kv.Key] = $true }
    $script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
    Update-LibraryView
}
function Update-BackupInfo {
    $last = Get-ChildItem -LiteralPath (Join-Path $DataDir 'Backups') -Filter '*.zip' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
    $ui.txtBackupInfo.Text = $(if ($last) { "Last backup: $($last.LastWriteTime.ToString('d MMM yyyy HH:mm'))" } else { 'No backups yet' })
}
$ui.btnBackup.Add_Click({ try { $z = New-Backup; Update-BackupInfo; Set-Status "Backup saved: $z" } catch { Show-Msg "Backup failed:`n$($_.Exception.Message)" 'TV Toolkit' 'Warning' } })
$ui.btnRestore.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'TV Toolkit backup (*.zip)|*.zip'; $dlg.InitialDirectory = (Join-Path $DataDir 'Backups')
    if (-not $dlg.ShowDialog($Win)) { return }
    if (-not (Confirm-Action "Restore from $([IO.Path]::GetFileName($dlg.FileName))?`n`nYour current settings and matches will be replaced. A backup of them is made first." $AppName 'Restore' 'Cancel')) { return }
    try { New-Backup '-before-restore' | Out-Null; $n = Import-DataZip $dlg.FileName; Import-SavedData; Update-BackupInfo; Show-Msg "Restored $n file(s)." } catch { Show-Msg "Restore failed:`n$($_.Exception.Message)" 'TV Toolkit' 'Warning' }
})
$ui.btnExportSettings.Add_Click({
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'TV Toolkit settings (*.zip)|*.zip'; $dlg.FileName = "TV Toolkit settings $(Get-Date -Format 'yyyy-MM-dd').zip"
    if (-not $dlg.ShowDialog($Win)) { return }
    try {
        $z = New-Backup '-export'
        Copy-Item -LiteralPath $z -Destination $dlg.FileName -Force
        Remove-Item -LiteralPath $z -Force
        Show-Msg "Saved to:`n$($dlg.FileName)`n`nCopy it to the other PC and use Import settings there."
    } catch { Show-Msg "Export failed:`n$($_.Exception.Message)" 'TV Toolkit' 'Warning' }
})
$ui.btnImportSettings.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'TV Toolkit settings (*.zip)|*.zip'
    if (-not $dlg.ShowDialog($Win)) { return }
    if (-not (Confirm-Action "Import settings and matches from this file? What's here now is backed up first." $AppName 'Import' 'Cancel')) { return }
    try { New-Backup '-before-import' | Out-Null; Import-DataZip $dlg.FileName | Out-Null; Import-SavedData; Show-Msg 'Imported. Rescanning the library now.'; Start-Scan } catch { Show-Msg "Import failed:`n$($_.Exception.Message)" 'TV Toolkit' 'Warning' }
})
$ui.btnPrintList.Add_Click({
    if ($script:Lib.Count -eq 0) { Show-Msg 'Scan your library first.'; return }
    $html = New-ShowListHtml $script:Lib $script:MatchMap $script:Index -Episodes:([bool]$ui.chkPrintEps.IsChecked)
    $p = Join-Path $DataDir 'Exports\TV Shows.html'
    [IO.File]::WriteAllText($p, $html, (New-Object Text.UTF8Encoding($false)))
    Start-Process $p
})
$ui.btnOpenData.Add_Click({ Open-InExplorer $DataDir })
$ui.btnRematchAll.Add_Click({ Start-MatchJob })
$ui.btnReadMedia.Add_Click({ Start-MediaProbe -All; Set-Status 'Reading video details from every episode file...' })
$ui.btnRefreshAll.Add_Click({ if (Confirm-Action 'Fetch fresh info for every matched show from TVmaze? This takes a minute or two.' $AppName 'Refresh all' 'Cancel') { Start-MatchJob -RefreshAll } })
$ui.btnClearImages.Add_Click({
    if (-not (Confirm-Action 'Delete the cached posters and cast photos? They download again as needed.' $AppName 'Delete cache' 'Cancel')) { return }
    Get-ChildItem -LiteralPath (Join-Path $DataDir 'Cache\posters') -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath (Join-Path $DataDir 'Cache\people') -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath (Join-Path $DataDir 'Cache\people-large') -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    foreach ($sub in 'backdrops', 'epthumbs') { Get-ChildItem -LiteralPath (Join-Path $DataDir "Cache\$sub") -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue }
    $script:BackdropAsked = @{}; $script:ThumbAsked = @{}
    $script:CastPhotosAsked = @{}
    $script:BitmapCache = @{}
    Update-LibraryView
    Start-MatchJob
})

# ---------- events: settings ----------
function Set-SettingsForm {
    $s = $TVT.Settings
    $ui.txtRoots.Text = (@($s.Roots) -join "`r`n")
    $ui.txtHold.Text = "$($s.HoldFolder)"
    $ui.txtRefreshDays.Text = "$($s.RefreshDays)"
    $ui.txtNewDays.Text = "$($s.NewDays)"
    switch ([string]$s.Theme) { 'Light' { $ui.rbThemeLight.IsChecked = $true } 'System' { $ui.rbThemeSystem.IsChecked = $true } default { $ui.rbThemeDark.IsChecked = $true } }
}
function Read-SettingsForm {
    $s = $TVT.Settings
    $oldRoots = (@($s.Roots) -join '|')
    $s.Roots = @($ui.txtRoots.Text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $s.HoldFolder = $ui.txtHold.Text.Trim()
    $d = 3; [void][int]::TryParse($ui.txtRefreshDays.Text, [ref]$d); if ($d -lt 1) { $d = 1 }; $s.RefreshDays = $d
    $nd = 14; [void][int]::TryParse($ui.txtNewDays.Text, [ref]$nd); if ($nd -lt 1) { $nd = 1 }; $s.NewDays = $nd
    $s.Theme = if ($ui.rbThemeLight.IsChecked) { 'Light' } elseif ($ui.rbThemeSystem.IsChecked) { 'System' } else { 'Dark' }
    return ($oldRoots -ne (@($s.Roots) -join '|'))
}
$ui.btnSaveSettings.Add_Click({
    $lookWas = $script:LightLook
    $rootsChanged = Read-SettingsForm
    Save-Settings
    $ui.txtSettingsSaved.Text = "Saved at $(Get-Date -Format 'HH:mm')"
    if ((Test-LightLook) -ne $lookWas) { $ui.txtSettingsSaved.Text += '. The new look is used the next time TV Toolkit starts.' }
    Update-LibraryView
    Update-NewTabHeader
    if ($rootsChanged -and (Confirm-Action 'Your TV folders changed. Rescan now?' $AppName 'Rescan now' 'Later')) { Start-Scan }
})
$ui.btnTestMaze.Add_Click({
    Read-SettingsForm | Out-Null
    $ui.txtMazeTest.Text = 'Testing...'
    Start-Work 'Testing TVmaze' {
        $r = @(Search-Shows 'Doctor Who')
        $first = ''; if ($r.Count) { $first = " (first: $($r[0].Name) $($r[0].Year))" }
        Write-InfoLog "Test: search 'Doctor Who' -> $($r.Count) result(s)$first"
        "Connected to TVmaze. Test search for Doctor Who found $($r.Count) show(s)$first"
    } @() {
        param($res, $err)
        if ($err) { $ui.txtMazeTest.Text = "Failed: $err" } else { $ui.txtMazeTest.Text = "$($res[0])" }
    } | Out-Null
})

# ---------- tab switching ----------
$ui.tabMain.Add_SelectionChanged({
    param($eventSource, $e)
    if ($e.OriginalSource -ne $ui.tabMain) { return }
    $t = $ui.tabMain.SelectedItem
    if ($t -eq $ui.tNew) { Update-NewPage }
    elseif ($t -eq $ui.tCast) { if (-not $script:SkipCastRefresh) { Update-CastPage } }
    elseif ($t -eq $ui.tStats) { Update-StatsPage }
    elseif ($t -eq $ui.tProblems) { if (-not $script:ProblemsChecked) { Update-ProblemGrid; Start-ProblemCheck } }
    elseif ($t -eq $ui.tCalendar) { Update-CalendarView; if (-not $script:CalLoaded -or $script:CalDirty) { $script:CalDirty = $false; Start-CalendarLoad } }
    elseif ($t -eq $ui.tDupes) { Update-DupesPage }
    elseif ($t -eq $ui.tMissing) { if (-not $script:MissingChecked -and -not $script:BusyGroups['info'] -and $script:Lib.Count) { $script:MissingChecked = $true; Start-MissingCheck } }
    elseif ($t -eq $ui.tUtils) { Update-BackupInfo }
})

# ---------- Help (the Help tab: topic buttons along the top, like Download Queue Board's) ----------
$script:HelpText = @'
=== Getting started
## What it does
TV Toolkit reads your TV folders, matches each show with TVmaze and keeps an eye on what you have. It never renames, moves or deletes anything without asking, and files you move out go to a holding folder rather than being deleted.
## Getting started
1. Settings: put in your TV folders, one per line. Each folder inside is a show (Show\S01\Show - 1x01 - Title.mkv). Season folders can be S01, Season 1 or Specials.
2. Save settings, then scan (F5). The first scan matches every show with TVmaze, which takes a minute or two.
3. A show marked NO MATCH or CHECK MATCH needs its match checking: open it and choose Confirm match if it's right, or Fix match... to pick the show (Clear empties its search box).

=== Library
## Library
A poster wall or a sortable list. Badges show new episodes, episodes airing this week, ended shows and matches to check; a green tick means you have every aired episode of the latest season. Click a show for its overview, cast, seasons and episode list.
## Finding a show
- Search by name, channel, genre, status or year with Ctrl+F (Esc clears).
- Type a letter to jump to shows starting with it.

=== Keeping up
## Keeping up
- New: episodes that arrived on the drive recently, newest first.
- Calendar: the week ahead with UK air times and channels, and anything that aired in the last 7 days that you don't have. Save the next 3 months as an .ics file for Outlook, Google Calendar or your phone.
- Missing episodes: aired episodes that aren't on disk, with options for specials, owned seasons only and continuing shows only. Filter by show narrows the list; Clear (or Esc) empties it.

=== Tidying up
## Tidying up
- Filename checker: files that don't follow Show - 1x01 - Title, have the wrong title or sit in the wrong season folder. Preview, rename (subtitles, .nfo files and artwork go with the video) and undo.
- Duplicates & quality: more than one file for the same episode, and picture quality per show. Move the copies you don't want to the holding folder (set it in Settings).
- Problem files: tiny or unreadable episodes, unfinished downloads, samples, episodes outside a season folder, junk and orphan files, and empty folders.

=== More
## Everything else
- Cast: everyone in your shows, with photos, biographies and their other TV work. Search cast or character narrows it; Clear (or Esc) empties it.
- Stats: shows, episodes, space used, viewing time, free space per drive and charts.
- Utilities: backup and restore, moving settings to another PC, a printable show list, refreshing all show info and clearing the picture cache.
- Settings > Look: the dark Test Card look, a light version, or follow Windows.
## Keys
- F5: rescan the library.
- Ctrl+F: search.
- Esc: clear the search.
- F1: this page.
'@
function Show-Help {
    <# Fills the Help tab with one page (-Topic, such as More) and its topic buttons. #>
    param([string]$Topic = 'Getting started')
    $pages = [ordered]@{}
    $name = ''
    foreach ($line in ($script:HelpText -split "`r?`n")) {
        if ($line -match '^=== (.+)$') { $name = $Matches[1]; $pages[$name] = New-Object System.Collections.Generic.List[string]; continue }
        if ($name) { $pages[$name].Add($line) }
    }
    if (-not $pages.Contains($Topic)) { $Topic = @($pages.Keys)[0] }
    $tabs = $ui.HelpTabs
    if ($tabs.Children.Count -eq 0) {
        foreach ($p in $pages.Keys) {
            $b = New-Object Windows.Controls.Button
            $b.Content = $p; $b.Margin = '0,0,8,8'; $b.MinWidth = 90; $b.Padding = '14,6'; $b.Tag = $p
            $b.Add_Click({ Show-Help -Topic $this.Tag })
            [void]$tabs.Children.Add($b)
        }
    }
    foreach ($b in $tabs.Children) {
        if ([string]$b.Tag -eq $Topic) { $b.Style = $Win.FindResource('AccentButton') } else { $b.Style = $Win.FindResource([Windows.Controls.Button]) }
    }
    $accent = $Win.FindResource('Accent')
    $panel = $ui.HelpHost
    $panel.Children.Clear()
    $title = New-Object Windows.Controls.TextBlock
    $title.Text = $Topic; $title.Style = $Win.FindResource('H1'); $title.Margin = '0,0,0,4'
    [void]$panel.Children.Add($title)
    foreach ($line in $pages[$Topic]) {
        if (-not $line.Trim()) { continue }
        $tb = New-Object Windows.Controls.TextBlock
        $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 22
        if ($line -match '^## (.+)$') {
            $tb.Text = $Matches[1]; $tb.FontWeight = 'SemiBold'; $tb.FontSize = 16; $tb.Foreground = $accent; $tb.Margin = '0,16,0,6'
            [void]$panel.Children.Add($tb); continue
        }
        $mark = ''
        if ($line -match '^(\d+)\. (.+)$') { $mark = "$($Matches[1])."; $line = $Matches[2] }
        elseif ($line -match '^- (.+)$') { $mark = [string][char]0x2022; $line = $Matches[1] }
        if ($mark) {
            $row = New-Object Windows.Controls.DockPanel
            $row.Margin = '6,2,0,4'
            $m = New-Object Windows.Controls.TextBlock
            $m.Text = $mark; $m.Width = 26; $m.Foreground = $accent; $m.FontWeight = 'SemiBold'; $m.LineHeight = 22
            [Windows.Controls.DockPanel]::SetDock($m, 'Left')
            $tb.Text = $line
            [void]$row.Children.Add($m); [void]$row.Children.Add($tb)
            [void]$panel.Children.Add($row); continue
        }
        $tb.Text = $line; $tb.Margin = '0,0,0,6'
        [void]$panel.Children.Add($tb)
    }
    $ui.HelpScroll.ScrollToTop()
}
Show-Help

# ---------- keyboard ----------
$Win.Add_PreviewKeyDown({
    param($eventSource, $e)
    if ($e.Key -eq 'F5') { Start-Scan; $e.Handled = $true }
    if ($e.Key -eq 'F1') { $ui.tabMain.SelectedItem = $ui.tHelp; $e.Handled = $true }
    elseif ($e.Key -eq 'F' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') { $ui.txtSearch.Focus() | Out-Null; $ui.txtSearch.SelectAll(); $e.Handled = $true }
    elseif ($e.Key -eq 'Escape' -and -not $ui.txtSearch.IsKeyboardFocused -and $ui.tabMain.SelectedItem -eq $ui.tLibrary -and $script:CurrentShow) { Close-Show; $e.Handled = $true }
})

# ---------- about ----------
$ui.txtAboutVersion.Text = "v$AppVersion  $DOT  $Copyright  $DOT  MIT licence  $DOT  PowerShell $($PSVersionTable.PSVersion)"
$ui.txtHeaderVersion.Text = "v$AppVersion"
$Win.Title = "$AppName v$AppVersion"
$ui.txtAboutNew.Text = @"
1.07
$DOT  Help has a new look, like Download Queue Board's: buttons along the top for each topic (Getting started, Library, Keeping up, Tidying up and More), a big title for the page, headings in the app's colour, and lists with bullets and numbers. The wording is the same, just grouped into pages.

1.06
$DOT  Easier-to-see scrollbars in the light look: the scrollbar handle is darker, so it stands out from the page.

1.05
$DOT  If something goes wrong while saving your settings on closing, or putting back renamed files, TV Toolkit now notes it in its log instead of carrying on without a word.
$DOT  Behind the scenes: the script is now split into smaller parts, which makes it easier to look after. Nothing changes in how it works.

1.04
$DOT  A Clear button beside the cast search, the missing-episodes show filter and the Fix match search box (Esc does the same in the first two).

1.03
$DOT  A light look: Settings > Look chooses the dark Test Card look (as before), a light version, or follow Windows.
$DOT  Help: a new Help page (or F1) on getting started, the library, keeping up, tidying up and the keys.

1.02
$DOT  Messages and questions now come up in TV Toolkit's own look (dark window, test-card colour bars, coloured badge, cyan main button) instead of Windows' plain grey box. They sit over whichever TV Toolkit window is open, and you can select and copy their text.
$DOT  Questions before renaming, moving, removing, restoring or importing have plainly named buttons, such as Rename or Move them, and Cancel.
$DOT  Export settings says where it saved the file.

1.01
$DOT  No exe any more: antivirus programs kept flagging it by mistake. TV Toolkit.cmd in the release makes a TV Toolkit shortcut (there and in the Start menu) that starts it without a console window. Settings and data are unchanged.
$DOT  The taskbar button shows TV Toolkit's own icon, and pinning it pins TV Toolkit.

1.00
$DOT  First release in the house style. Version numbers restart here; the changes from 1.0.0 to 1.9.1 are in docs\HISTORY-before-1.00.md.
$DOT  Settings and data now live in %APPDATA%\TV Toolkit, so rebuilding or moving the app never touches them. The old Data folder is copied across the first time this version starts.
$DOT  Rescan keeps your last scan if a TV folder can't be reached (NAS off or drive not mapped) instead of showing an empty library.
$DOT  Moving a duplicate or problem file to the holding folder moves only that copy and its subtitles and artwork, never another copy of the episode with a different extension. Renaming works the same way.
$DOT  New installs start with no TV folder filled in, instead of assuming T:\.
$DOT  About shows the copyright and licence.
"@
$ui.txtAboutData.Text = "Everything TV Toolkit keeps (settings, show matches, the image cache, logs and backups) is in:`n$DataDir`n`nUtilities > Open data folder opens it. Nothing is stored next to the app, so updating or moving it keeps your settings."

# ---------- start ----------
Set-SettingsForm
$Win.Add_ContentRendered({
    Write-StartLog 'Main window on screen'
    if ($Splash) { try { $Splash.Close() } catch { Write-Verbose $_.Exception.Message }; $Splash = $null }
    try { $Win.Activate() | Out-Null; $Win.Topmost = $true; $Win.Topmost = $false } catch { Write-Verbose $_.Exception.Message }
    if ($script:MigratedFrom) {
        Show-Msg "TV Toolkit now keeps its settings and data in:`n$DataDir`n`nYour old Data folder was copied there from:`n$($script:MigratedFrom)`n`nOnce you've checked everything looks right, you can delete the old folder."
    }
    if (Test-Path -LiteralPath (Join-Path $DataDir 'shows.tsv')) {
        Start-LoadLibrary
        $script:AfterLoad = {
            # Fill in anything new since last time (unmatched shows, missing info/posters)
            $need = @($script:Lib.Values | Where-Object { $m = $script:MatchMap[$_.Folder]; -not $m -or ($m.Id -gt 0 -and -not (Test-Path -LiteralPath (Get-SeriesCachePath $m.Id))) }).Count
            if ($need -gt 0) { Start-MatchJob }
        }
    } elseif (@($TVT.Settings.Roots | Where-Object { Test-Path -LiteralPath $_ }).Count -gt 0) {
        Set-Status 'First run: scanning your TV folders...'
        Start-Scan
    } else {
        $ui.spEmpty.Visibility = 'Visible'
        $ui.txtEmpty.Text = $(if (@($TVT.Settings.Roots).Count) { "Couldn't reach $(@($TVT.Settings.Roots) -join ', '). Check the drive or NAS is on, or change your TV folder in Settings, then press Rescan." } else { 'Add your TV folder in Settings (for example T:\ or \\NAS\TV), press Save settings, then Rescan.' })
        $ui.tabMain.SelectedItem = $ui.tSettings
    }
})
# ---------- jump by letter (Library) ----------
$script:JumpLast = ''; $script:JumpIdx = -1
$Win.Add_PreviewTextInput({
    param($eventSource, $e)
    if ($ui.tabMain.SelectedItem -ne $ui.tLibrary) { return }
    $f = [Windows.Input.Keyboard]::FocusedElement
    if ($f -is [Windows.Controls.Primitives.TextBoxBase] -or $f -is [Windows.Controls.ComboBox] -or $f -is [Windows.Controls.ComboBoxItem]) { return }
    $ch = "$($e.Text)"; if ($ch.Length -ne 1 -or $ch -notmatch '[A-Za-z0-9]') { return }
    $items = $(if ($ui.dgLibList.Visibility -eq 'Visible') { $ui.dgLibList.ItemsSource } else { $ui.icShows.ItemsSource })
    if (-not $items) { return }
    $list = New-Object System.Collections.Generic.List[object]; foreach ($it in $items) { $list.Add($it) }
    $hits = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $list.Count; $i++) { if ("$($list[$i].Title)".StartsWith($ch, [StringComparison]::OrdinalIgnoreCase)) { $hits.Add($i) } }
    if ($hits.Count -eq 0) { Set-Status "No show starting with '$($ch.ToUpper())'"; $e.Handled = $true; return }
    # pressing the same letter again moves on to the next show with that letter
    if ($script:JumpLast -eq $ch.ToUpper()) { $pos = $hits.IndexOf($script:JumpIdx) + 1; if ($pos -ge $hits.Count) { $pos = 0 } } else { $pos = 0 }
    $idx = $hits[$pos]; $script:JumpLast = $ch.ToUpper(); $script:JumpIdx = $idx
    $item = $list[$idx]
    if ($ui.dgLibList.Visibility -eq 'Visible') {
        $ui.dgLibList.ScrollIntoView($item)
    } else {
        $cp = $ui.icShows.ItemContainerGenerator.ContainerFromIndex($idx)
        if ($cp) {
            $pt = [Windows.Point]::new(0, 0); try { $pt = $cp.TransformToAncestor($ui.svShows).Transform([Windows.Point]::new(0, 0)) } catch { Write-Verbose $_.Exception.Message }
            $ui.svShows.ScrollToVerticalOffset([math]::Max(0, $ui.svShows.VerticalOffset + $pt.Y - 8))
            if ([Windows.Media.VisualTreeHelper]::GetChildrenCount($cp) -gt 0) { $btn = [Windows.Media.VisualTreeHelper]::GetChild($cp, 0); try { [void]$btn.Focus() } catch { Write-Verbose $_.Exception.Message } }
        }
    }
    Set-Status "$($item.Title)  ($($pos + 1) of $($hits.Count) starting with '$($ch.ToUpper())' - press it again for the next, Enter to open)"
    $e.Handled = $true
})

# ---------- since you last opened it ----------
$script:SessionPath = Join-Path $DataDir 'last-session.json'
$script:PrevSession = $null
try { if (Test-Path -LiteralPath $script:SessionPath) { $script:PrevSession = Get-Content -LiteralPath $script:SessionPath -Raw | ConvertFrom-Json } } catch { Write-Verbose $_.Exception.Message }
$script:SinceClosed = $false
function Get-MissingKeySet {
    # Same rules as the Missing episodes page, from saved show info only (no downloads)
    $set = @{}
    $today = Get-Today
    $ignore = @($TVT.Settings.IgnoreMissing)
    foreach ($show in $script:Lib.Values) {
        if ($ignore -contains $show.Folder) { continue }
        $id = Get-ShowInfoId $show; if ($id -le 0) { continue }
        $info = Get-SeriesInfo $id -CacheOnly; if (-not $info -or -not $info.Episodes) { continue }
        if ($TVT.Settings.MissContinuing -and "$($info.Status)" -match 'Ended') { continue }
        foreach ($e in $info.Episodes) {
            if (-not $e) { continue }
            if ([int]$e.S -eq 0 -and -not $TVT.Settings.MissSpecials) { continue }
            if (-not $e.Aired -or "$($e.Aired)" -gt $today) { continue }
            if ($TVT.Settings.MissOwned -and ($show.Seasons -notcontains [int]$e.S)) { continue }
            if (-not $show.EpKeys.ContainsKey("$($e.S)|$($e.E)")) { $set["$($show.Folder)|$($e.S)|$($e.E)"] = $true }
        }
    }
    return $set
}
function Update-SinceCard {
    if ($script:SinceClosed -or -not $script:PrevSession -or -not $script:PrevSession.Time) { return }
    $prev = [datetime]::new([int64]$script:PrevSession.Time, [DateTimeKind]::Utc)
    $prevTicks = $prev.Ticks
    $now = (Get-Date).ToUniversalTime()
    $lines = New-Object System.Collections.Generic.List[object]
    $dot = @{ Good = [Windows.Media.Brush]$Win.FindResource('Good'); Accent = [Windows.Media.Brush]$Win.FindResource('Accent'); Bad = [Windows.Media.Brush]$Win.FindResource('Bad') }
    # 1. episodes that arrived on disk
    $arr = @{}; $nArr = 0
    foreach ($show in $script:Lib.Values) { foreach ($f in $show.Files) { if ($f.Added -gt $prevTicks) { $arr[$show.Folder] = [int]$arr[$show.Folder] + 1; $nArr++ } } }
    if ($nArr -gt 0) {
        $names = @($arr.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { if ($_.Value -gt 1) { "$($_.Key) ($($_.Value))" } else { $_.Key } })
        $more = $(if ($names.Count -gt 4) { ", +$($names.Count - 4) more" } else { '' })
        $lines.Add([pscustomobject]@{ Head = "$nArr new episode$(if ($nArr -ne 1) { 's' }) arrived"; Detail = (($names | Select-Object -First 4) -join ', ') + $more; Dot = $dot.Good })
    }
    # 2. shows that came back (a season premiere aired since last time)
    $back = New-Object System.Collections.Generic.List[string]
    foreach ($show in $script:Lib.Values) {
        $id = Get-ShowInfoId $show; if ($id -le 0) { continue }
        $info = Get-SeriesInfo $id -CacheOnly; if (-not $info -or -not $info.Episodes) { continue }
        foreach ($e in $info.Episodes) {
            if (-not $e -or [int]$e.E -ne 1 -or [int]$e.S -le 0) { continue }
            $lt = Get-LocalAirTime $e
            $when = $null
            if ($lt) { $when = $lt.ToUniversalTime() } elseif ($e.Aired) { try { $when = [datetime]::ParseExact("$($e.Aired)", 'yyyy-MM-dd', $null).ToUniversalTime() } catch { Write-Verbose $_.Exception.Message } }
            if ($when -and $when -gt $prev -and $when -le $now) {
                $back.Add($(if ([int]$e.S -eq 1) { "$($show.Folder) started" } else { "$($show.Folder) - season $($e.S) started" }) + " $($when.ToLocalTime().ToString('ddd d MMM'))")
            }
        }
    }
    if ($back.Count) { $lines.Add([pscustomobject]@{ Head = "Back on TV"; Detail = ($back -join "`n"); Dot = $dot.Accent }) }
    # 3. newly missing (aired but not on disk, and not missing last time)
    if ($script:PrevSession.Missing) {
        $old = @{}; foreach ($k in $script:PrevSession.Missing) { $old["$k"] = $true }
        $nowSet = Get-MissingKeySet
        $newMiss = New-Object System.Collections.Generic.List[string]
        foreach ($k in $nowSet.Keys) { if (-not $old.ContainsKey($k)) { $newMiss.Add($k) } }
        if ($newMiss.Count) {
            $txt = @($newMiss | Sort-Object | Select-Object -First 5 | ForEach-Object { $p = $_.Split('|'); "$($p[0]) $(Format-Ep ([int]$p[1]) ([int]$p[2]))" })
            $more = $(if ($newMiss.Count -gt 5) { ", +$($newMiss.Count - 5) more" } else { '' })
            $lines.Add([pscustomobject]@{ Head = "$($newMiss.Count) episode$(if ($newMiss.Count -ne 1) { 's' }) aired that you don't have"; Detail = ($txt -join ', ') + $more; Dot = $dot.Bad })
        }
    }
    if ($lines.Count -eq 0) { $ui.bdSince.Visibility = 'Collapsed'; return }
    $ui.txtSinceWhen.Text = "Last opened $($prev.ToLocalTime().ToString('dddd d MMM, HH:mm'))"
    $ui.icSince.ItemsSource = $lines.ToArray()
    $ui.btnSinceNew.Visibility = $(if ($nArr -gt 0) { 'Visible' } else { 'Collapsed' })
    $ui.bdSince.Visibility = 'Visible'
}
function Save-Session {
    try {
        $miss = @(); if ($script:Lib.Count) { $miss = @((Get-MissingKeySet).Keys) }
        $o = [ordered]@{ Time = (Get-Date).ToUniversalTime().Ticks; Missing = $miss }
        [IO.File]::WriteAllText($script:SessionPath, ($o | ConvertTo-Json -Depth 3 -Compress), [Text.Encoding]::UTF8)
    } catch { Write-StartLog "Couldn't save last-session.json: $($_.Exception.Message)" }
}
$ui.btnSinceClose.Add_Click({ $script:SinceClosed = $true; $ui.bdSince.Visibility = 'Collapsed' })
$ui.btnSinceNew.Add_Click({ $script:SinceClosed = $true; $ui.bdSince.Visibility = 'Collapsed'; $ui.tabMain.SelectedItem = $ui.tNew })
$ui.btnSinceMissing.Add_Click({ $script:SinceClosed = $true; $ui.bdSince.Visibility = 'Collapsed'; $ui.tabMain.SelectedItem = $ui.tMissing })
$ui.btnSinceCal.Add_Click({ $script:SinceClosed = $true; $ui.bdSince.Visibility = 'Collapsed'; $ui.tabMain.SelectedItem = $ui.tCalendar })

