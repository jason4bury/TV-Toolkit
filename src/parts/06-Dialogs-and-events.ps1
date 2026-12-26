# ---------- dialogs ----------
$MatchXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Choose the show" Width="760" Height="560" WindowStartupLocation="CenterOwner" Background="#101318" Foreground="#E9ECF2" FontFamily="Segoe UI" FontSize="13" ResizeMode="CanResizeWithGrip">
    <Window.Resources>
<!--THEME-->
    </Window.Resources>
    <Grid Margin="20">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <TextBlock x:Name="txtHead" Style="{StaticResource H2}" TextWrapping="Wrap"/>
        <DockPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnGo" DockPanel.Dock="Right" Content="Search" Style="{StaticResource AccentButton}" Margin="8,0,0,0" IsDefault="True"/>
            <Button x:Name="btnClearQuery" DockPanel.Dock="Right" Content="Clear" Margin="8,0,0,0" ToolTip="Empty the search box"/>
            <TextBox x:Name="txtQuery"/>
        </DockPanel>
        <DataGrid Grid.Row="2" x:Name="dgRes" SelectionMode="Single">
            <DataGrid.Columns>
                <DataGridTextColumn Header="Name" Binding="{Binding Name}" Width="2*"/>
                <DataGridTextColumn Header="Year" Binding="{Binding Year}" Width="60"/>
                <DataGridTextColumn Header="Network" Binding="{Binding Network}" Width="*"/>
                <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="90"/>
            </DataGrid.Columns>
        </DataGrid>
        <Grid Grid.Row="3" Margin="0,12,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="txtOverview" Style="{StaticResource Hint}" MaxHeight="64" Margin="0,0,12,0"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
                <Button x:Name="btnOk" Content="Use this show" Style="{StaticResource AccentButton}" IsEnabled="False"/>
                <Button x:Name="btnCancel" Content="Cancel" Margin="0" IsCancel="True"/>
            </StackPanel>
        </Grid>
    </Grid>
</Window>
'@
function Show-ShowPicker([string]$Heading, [string]$Query, [string]$OkText = 'Use this show') {
    $d = New-Window $MatchXaml
    $w = $d.Window; $u = $d.UI
    $w.Owner = $Win
    $u.txtHead.Text = $Heading
    $u.txtQuery.Text = $Query
    $u.btnOk.Content = $OkText
    $script:PickerResult = $null
    $doSearch = {
        $u.txtOverview.Text = 'Searching TVmaze...'
        $w.Cursor = [Windows.Input.Cursors]::Wait
        try { $u.dgRes.ItemsSource = @(Search-Shows $u.txtQuery.Text.Trim()); $u.txtOverview.Text = "$(@($u.dgRes.ItemsSource).Count) result(s)" }
        catch { $u.txtOverview.Text = "Search failed: $($_.Exception.Message)" }
        $w.Cursor = $null
    }
    $u.btnGo.Add_Click($doSearch)
    $u.btnClearQuery.Add_Click({ $u.txtQuery.Clear(); [void]$u.txtQuery.Focus() })
    $u.dgRes.Add_SelectionChanged({ $r = $u.dgRes.SelectedItem; $u.btnOk.IsEnabled = [bool]$r; if ($r) { $u.txtOverview.Text = $r.Overview } })
    $u.dgRes.Add_MouseDoubleClick({ if ($u.dgRes.SelectedItem) { $script:PickerResult = $u.dgRes.SelectedItem; $w.DialogResult = $true } })
    $u.btnOk.Add_Click({ $script:PickerResult = $u.dgRes.SelectedItem; $w.DialogResult = $true })
    $w.Add_ContentRendered({ & $doSearch })
    [void]$w.ShowDialog()
    return $script:PickerResult
}

function Repair-ShowMatch($show) {
    $r = Show-ShowPicker "Which show is the folder '$($show.Folder)'?" $show.Name
    if (-not $r) { return }
    $script:MatchMap[$show.Folder] = [pscustomobject]@{ Id = [int]$r.Id; How = 'manual'; Tvdb = [int]$r.Tvdb }
    Save-Matches $script:MatchMap
    Start-Work 'Fetching show info' { param($id) Get-SeriesInfo $id -Force | Out-Null } @([int]$r.Id) {
        param($res, $err, $folder)
        $script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
        $script:BitmapCache = @{}
        Update-LibraryView
        if ($script:CurrentShow -and $script:CurrentShow.Folder -eq $folder) { Open-Show $folder }
        if ($err) { Set-Status "Show info: $err" }
    } 'info' $show.Folder | Out-Null
}

# ---------- events: header / library ----------
$SearchAccent = $Win.FindResource('Accent'); $SearchLine = $Win.FindResource('Line'); $SearchSub = $Win.FindResource('Sub')
function Update-SearchBox {
    $has = [bool]$ui.txtSearch.Text
    $focused = $ui.txtSearch.IsKeyboardFocused
    $ui.txtSearchHint.Visibility = $(if ($has) { 'Collapsed' } else { 'Visible' })
    $ui.btnSearchClear.Visibility = $(if ($has) { 'Visible' } else { 'Collapsed' })
    $ui.bdSearchKey.Visibility = $(if ($has -or $focused) { 'Collapsed' } else { 'Visible' })
    $ui.bdSearch.BorderBrush = $(if ($focused) { $SearchAccent } else { $SearchLine })
    $ib = $(if ($focused -or $has) { $SearchAccent } else { $SearchSub })
    $ui.elSearchIcon.Stroke = $ib; $ui.lnSearchIcon.Stroke = $ib
    if ($has) {
        $n = @($ui.icShows.ItemsSource).Count
        $ui.txtSearchCount.Text = "$n match$(if ($n -ne 1) { 'es' })"; $ui.txtSearchCount.Visibility = 'Visible'
    } else { $ui.txtSearchCount.Visibility = 'Collapsed' }
}
$ui.txtSearch.Add_TextChanged({
    if ($ui.tabMain.SelectedItem -ne $ui.tLibrary -and $ui.txtSearch.Text) { $ui.tabMain.SelectedItem = $ui.tLibrary }
    Update-LibraryView
    Update-SearchBox
})
$ui.txtSearch.Add_GotKeyboardFocus({ Update-SearchBox })
$ui.txtSearch.Add_LostKeyboardFocus({ Update-SearchBox })
$ui.txtSearch.Add_PreviewKeyDown({
    param($eventSource, $e)
    if ($e.Key -eq 'Escape') { if ($ui.txtSearch.Text) { $ui.txtSearch.Clear() } else { [void]$ui.svShows.Focus() }; $e.Handled = $true }
    elseif ($e.Key -eq 'Return') {
        $first = @($ui.icShows.ItemsSource | Select-Object -First 1)
        if ($first -and @($ui.icShows.ItemsSource).Count -eq 1) { Open-Show $first[0].Folder }
        $e.Handled = $true
    }
})
$ui.bdSearch.Add_MouseLeftButtonDown({ [void]$ui.txtSearch.Focus() })
$ui.btnSearchClear.Add_Click({ $ui.txtSearch.Clear(); [void]$ui.txtSearch.Focus() })
$ui.btnScan.Add_Click({ Start-Scan })
$ui.btnCalIcs.Add_Click({ Export-CalendarIcs })
$ui.icHeadStats.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
    param($eventSource, $e)
    $b = $e.OriginalSource; if ($b -isnot [Windows.Controls.Button] -or -not $b.Tag) { return }
    $tab = $ui[[string]$b.Tag]; if ($tab) { $ui.tabMain.SelectedItem = $tab }
})
$ui.btnViewPosters.Add_Click({ Set-LibView 'posters' })
$ui.btnViewList.Add_Click({ Set-LibView 'list' })
$script:LibSortKey = ''; $script:LibSortDesc = $false
function Set-LibListSort([string]$key, [bool]$desc) {
    $items = $ui.dgLibList.ItemsSource
    if (-not $key -or -not $items) { return }
    $sorted = @($items | Sort-Object -Property @{ Expression = { $_.$key }; Descending = $desc }, @{ Expression = { $_.SortName }; Descending = $false })
    $ui.dgLibList.ItemsSource = $sorted
    foreach ($c in $ui.dgLibList.Columns) {
        if ($c.SortMemberPath -eq $key) { $c.SortDirection = $(if ($desc) { [ComponentModel.ListSortDirection]::Descending } else { [ComponentModel.ListSortDirection]::Ascending }) } else { $c.SortDirection = $null }
    }
}
$ui.dgLibList.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
    param($eventSource, $e)
    $h = $e.OriginalSource
    if ($h -isnot [Windows.Controls.Primitives.DataGridColumnHeader] -or -not $h.Column) { return }
    $key = $h.Column.SortMemberPath; if (-not $key) { return }
    # first click: biggest/newest first for numbers and dates, A-Z for text
    if ($script:LibSortKey -eq $key) { $script:LibSortDesc = -not $script:LibSortDesc } else { $script:LibSortKey = $key; $script:LibSortDesc = ($key -in @('Size', 'Eps', 'SeasonsN', 'Newest', 'NewCount')) }
    Set-LibListSort $script:LibSortKey $script:LibSortDesc
    $e.Handled = $true
})
$ui.dgLibList.Add_Sorting({ param($eventSource, $e) $e.Handled = $true })
$ui.dgLibList.Add_SelectionChanged({ $r = $ui.dgLibList.SelectedItem; if ($r) { Open-Show $r.Folder } })
Set-LibView $(if ("$($TVT.Settings.LibView)" -eq 'list') { 'list' } else { 'posters' })
$ui.cmbLibFilter.Add_SelectionChanged({ $TVT.Settings.LibFilter = $ui.cmbLibFilter.SelectedIndex; Update-LibraryView })
$ui.cmbLibSort.Add_SelectionChanged({ $TVT.Settings.LibSort = $ui.cmbLibSort.SelectedIndex; Update-LibraryView })
$ui.icShows.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
    param($eventSource, $e)
    $b = $e.OriginalSource
    if ($b -and $b.Tag) { Open-Show ([string]$b.Tag) }
})
$ui.btnCloseDetail.Add_Click({ Close-Show })
$ui.lbSeasons.Add_SelectionChanged({ Update-EpisodeList })
$ui.dgEpisodes.Add_SelectionChanged({ $r = $ui.dgEpisodes.SelectedItem; if ($r) { $ui.txtEpOverview.Text = $r.Overview } })
$ui.dgEpisodes.Add_MouseDoubleClick({ $r = $ui.dgEpisodes.SelectedItem; if ($r -and $r.Path) { Start-EpisodeFile $r.Path; Update-ShowViews } })
$ui.btnShowFolder.Add_Click({ if ($script:CurrentShow) { Open-InExplorer $script:CurrentShow.Path } })
$ui.btnShowMatch.Add_Click({ if ($script:CurrentShow) { Repair-ShowMatch $script:CurrentShow } })
$ui.btnShowConfirm.Add_Click({
    $show = $script:CurrentShow; if (-not $show) { return }
    $m = $script:MatchMap[$show.Folder]; if (-not $m) { return }
    $script:MatchMap[$show.Folder] = [pscustomobject]@{ Id = [int]$m.Id; How = 'confirmed'; Tvdb = [int]$m.Tvdb }
    Save-Matches $script:MatchMap
    Set-Status "Match confirmed for $($show.Folder)."
    Open-Show $show.Folder -Keep
    Update-LibraryView
})
$ui.btnShowRefresh.Add_Click({
    $show = $script:CurrentShow; if (-not $show) { return }
    $id = Get-ShowInfoId $show; if ($id -le 0) { Repair-ShowMatch $show; return }
    Start-Work 'Refreshing show info' { param($id) Get-SeriesInfo $id -Force | Out-Null } @($id) {
        param($res, $err, $folder)
        $script:BitmapCache = @{}
        $script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
        if ($err) { Set-Status "Show info: $err" } else { Set-Status 'Show info refreshed.' }
        if ($script:CurrentShow -and $script:CurrentShow.Folder -eq $folder) { Open-Show $folder }
        Update-LibraryView
    } 'info' $show.Folder | Out-Null
})
$ui.btnEpPlay.Add_Click({ $r = $ui.dgEpisodes.SelectedItem; if ($r -and $r.Path) { Start-EpisodeFile $r.Path; Update-ShowViews } elseif ($r) { Show-Msg "That episode isn't on disk." } })
$ui.btnEpOpen.Add_Click({ $r = $ui.dgEpisodes.SelectedItem; if ($r -and $r.Path) { Open-InExplorer $r.Path } elseif ($script:CurrentShow) { Open-InExplorer $script:CurrentShow.Path } })

# ---------- events: new page ----------
$ui.cmbNewRange.Add_SelectionChanged({ Update-NewPage })
$ui.btnNewPlay.Add_Click({ $r = $ui.dgNew.SelectedItem; if ($r) { Start-EpisodeFile $r.Path; Update-ShowViews } })
$ui.dgNew.Add_MouseDoubleClick({ $r = $ui.dgNew.SelectedItem; if ($r) { Start-EpisodeFile $r.Path; Update-ShowViews } })
$ui.btnNewDismiss.Add_Click({
    $rows = @($ui.dgNew.SelectedItems); if (-not $rows) { Show-Msg 'Select one or more episodes first.'; return }
    foreach ($r in $rows) { $script:Dismissed["$($r.Folder)|$($r.S)|$($r.E)"] = $true }
    Save-Dismissed
    Update-ShowViews
})
$ui.btnNewGo.Add_Click({ $r = $ui.dgNew.SelectedItem; if ($r) { $ui.tabMain.SelectedItem = $ui.tLibrary; Open-Show $r.Folder } })
$ui.btnNewOpen.Add_Click({ $r = $ui.dgNew.SelectedItem; if ($r) { Open-InExplorer $r.Path } })

# ---------- events: stats / about ----------
$ui.btnStatsRefresh.Add_Click({ Update-StatsPage })
$Win.AddHandler([Windows.Documents.Hyperlink]::RequestNavigateEvent, [Windows.Navigation.RequestNavigateEventHandler]{
    param($eventSource, $e)
    $u = "$($e.Uri)"
    if ($u -match '^https://') { try { Start-Process $u } catch { Write-Verbose $_.Exception.Message } }
    $e.Handled = $true
})

# ---------- events: calendar ----------
$ui.btnCalPrev.Add_Click({ $script:CalOffset--; Update-CalendarView })
$ui.btnCalNext.Add_Click({ $script:CalOffset++; Update-CalendarView })
$ui.btnCalToday.Add_Click({ $script:CalOffset = 0; Update-CalendarView })
$ui.btnCalRefresh.Add_Click({ Start-CalendarLoad -Refresh })
$ui.chkCalHideHave.Add_Click({ Update-CalendarView })
foreach ($ic in @($ui.icCalendar, $ui.icCalMissed)) {
    $ic.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($eventSource, $e)
        $b = $e.OriginalSource
        if ($b -and $b.Tag -and $script:Lib.Contains([string]$b.Tag)) { $ui.tabMain.SelectedItem = $ui.tLibrary; Open-Show ([string]$b.Tag) }
    })
}

# ---------- events: cast ----------
$ui.icCast.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
    param($eventSource, $e)
    $b = $e.OriginalSource
    if ($b -and $b.Tag) {
        $it = $b.DataContext
        $from = $null; if ($script:CurrentShow) { $from = $script:CurrentShow.Folder }
        Open-Person ([string]$b.Tag) $from "$($it.Name)" "$($it.Url)"
    }
})
$ui.icPeople.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
    param($eventSource, $e)
    $b = $e.OriginalSource
    if ($b -and $b.Tag) { Open-Person ([string]$b.Tag) $null "$($b.DataContext.Name)" }
})
$ui.icPersonShows.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
    param($eventSource, $e)
    $b = $e.OriginalSource
    if ($b -and $b.Tag) { $ui.tabMain.SelectedItem = $ui.tLibrary; Open-Show ([string]$b.Tag) }
})
$ui.btnPersonBack.Add_Click({ if ($script:PersonReturn) { $ui.tabMain.SelectedItem = $ui.tLibrary; Open-Show $script:PersonReturn } })
$ui.btnClosePerson.Add_Click({ $ui.bdPerson.Visibility = 'Collapsed'; $script:CurrentPersonKey = $null })
$ui.btnPersonTvmaze.Add_Click({ $u = "$($ui.btnPersonTvmaze.Tag)"; if ($u -match '^https://www\.tvmaze\.com/') { Start-Process $u } else { Show-Msg 'Still getting details - try again in a moment.' } })
$ui.btnPersonRefresh.Add_Click({
    $k = $script:CurrentPersonKey; if (-not $k) { return }
    $p = $script:CurrentPersonInfo
    if ($p -and $p.Id) { Remove-Item -LiteralPath (Join-Path $DataDir "Cache\people-info\$($p.Id).json") -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath (Join-Path $DataDir "Cache\people-large\$($p.Id).jpg") -Force -ErrorAction SilentlyContinue }
    Open-Person $k $script:PersonReturn $ui.txtPersonName.Text
})
$ui.btnPersonBioMore.Add_Click({
    if ($ui.svPersonBio.MaxHeight -lt 1000) { $ui.svPersonBio.MaxHeight = 320; $ui.svPersonBio.VerticalScrollBarVisibility = 'Auto'; $ui.btnPersonBioMore.Content = 'Show less' }
    else { $ui.svPersonBio.MaxHeight = 96; $ui.svPersonBio.VerticalScrollBarVisibility = 'Disabled'; $ui.svPersonBio.ScrollToTop(); $ui.btnPersonBioMore.Content = 'Show more' }
})
$ui.dgCredits.Add_MouseDoubleClick({ $r = $ui.dgCredits.SelectedItem; if ($r -and "$($r.Url)" -match '^https://www\.tvmaze\.com/') { Start-Process $r.Url } })
$ui.txtCastSearch.Add_TextChanged({ $ui.txtCastSearchHint.Visibility = $(if ($ui.txtCastSearch.Text) { 'Collapsed' } else { 'Visible' }); Update-CastWall })
$ui.btnClearCastSearch.Add_Click({ $ui.txtCastSearch.Clear(); [void]$ui.txtCastSearch.Focus() })
$ui.txtCastSearch.Add_PreviewKeyDown({ param($eventSource, $e) if ($e.Key -eq 'Escape' -and $ui.txtCastSearch.Text) { $e.Handled = $true; $ui.txtCastSearch.Clear() } })
$ui.cmbCastFilter.Add_SelectionChanged({ Update-CastWall })
$ui.cmbCastSort.Add_SelectionChanged({ Update-CastWall })

# ---------- events: coming / missing / names / dupes ----------

$ui.chkMissOwned.IsChecked = [bool]$TVT.Settings.MissOwned
$ui.chkMissSpecials.IsChecked = [bool]$TVT.Settings.MissSpecials
$ui.chkMissContinuing.IsChecked = [bool]$TVT.Settings.MissContinuing
$ui.btnMissRun.Add_Click({ Start-MissingCheck })
$ui.txtMissFilter.Add_TextChanged({ $ui.txtMissFilterHint.Visibility = $(if ($ui.txtMissFilter.Text) { 'Collapsed' } else { 'Visible' }); Update-MissingGrid })
$ui.btnClearMissFilter.Add_Click({ $ui.txtMissFilter.Clear(); [void]$ui.txtMissFilter.Focus() })
$ui.txtMissFilter.Add_PreviewKeyDown({ param($eventSource, $e) if ($e.Key -eq 'Escape' -and $ui.txtMissFilter.Text) { $e.Handled = $true; $ui.txtMissFilter.Clear() } })
$ui.btnMissGo.Add_Click({ $r = $ui.dgMissing.SelectedItem; if ($r) { $ui.tabMain.SelectedItem = $ui.tLibrary; Open-Show $r.Folder } })
$ui.dgMissing.Add_MouseDoubleClick({ $r = $ui.dgMissing.SelectedItem; if ($r) { $ui.tabMain.SelectedItem = $ui.tLibrary; Open-Show $r.Folder } })
$ui.btnMissIgnore.Add_Click({
    $r = $ui.dgMissing.SelectedItem; if (-not $r) { return }
    if (-not (Confirm-Action "Leave '$($r.Show)' out of missing-episode checks from now on?`n`n(You can undo this by removing it from IgnoreMissing in settings.json in the data folder.)" $AppName 'Leave it out' 'Cancel')) { return }
    $TVT.Settings.IgnoreMissing = @($TVT.Settings.IgnoreMissing) + $r.Folder
    Save-Settings
    $script:MissingRows = @($script:MissingRows | Where-Object { $_.Folder -ne $r.Folder })
    Update-MissingGrid
})
$ui.btnMissExport.Add_Click({
    if (-not $script:MissingRows) { Show-Msg 'Run a check first.'; return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'CSV file (*.csv)|*.csv'; $dlg.FileName = "Missing episodes $(Get-Date -Format 'yyyy-MM-dd').csv"
    if ($dlg.ShowDialog($Win)) {
        @($ui.dgMissing.ItemsSource) | Select-Object Show, Ep, Title, Aired | Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Encoding UTF8
        Set-Status "Saved $($dlg.FileName)"
    }
})

$ui.btnNamesRun.Add_Click({ Start-NamesCheck })
$ui.chkNamesHideFormat.Add_Click({ Update-NamesGrid })
$ui.btnNamesOpen.Add_Click({ $r = $ui.dgNames.SelectedItem; if ($r) { Open-InExplorer $r.Path } })
$ui.btnNamesApply.Add_Click({
    $rows = @($ui.dgNames.SelectedItems | Where-Object { $_.Proposed })
    if (-not $rows) { Show-Msg 'Select rows that have a Rename to name first. (Rows without one need fixing by hand.)'; return }
    $preview = ($rows | Select-Object -First 8 | ForEach-Object { "$([IO.Path]::GetFileName($_.Current))`n   -> $($_.Proposed)" }) -join "`n"
    if ($rows.Count -gt 8) { $preview += "`n...and $($rows.Count - 8) more" }
    if (-not (Confirm-Action "Rename $($rows.Count) file(s)? Subtitles and other files with the same name go with them.`n`n$preview" $AppName 'Rename' 'Cancel')) { return }
    $log = New-Object System.Collections.Generic.List[string]
    $fails = @()
    foreach ($r in $rows) {
        try { foreach ($l in (Invoke-RenameEpisode $r.Path $r.Proposed)) { $log.Add($l) } } catch { $fails += "$([IO.Path]::GetFileName($r.Path)): $($_.Exception.Message)" }
    }
    if ($log.Count) {
        $script:LastRenameLog = Join-Path $DataDir ("Logs\renames-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.tsv')
        Write-TsvLines $script:LastRenameLog $log.ToArray()
    }
    $done = $rows.Count - $fails.Count
    $msg = "Renamed $done file(s)."
    if ($fails) { $msg += "`n`nCouldn't rename:`n" + ($fails -join "`n") }
    Show-Msg $msg
    $paths = @{}; foreach ($r in $rows) { $paths[$r.Path] = $true }
    $script:NameRows = @($script:NameRows | Where-Object { -not $paths[$_.Path] })
    Update-NamesGrid
    Start-Scan
})
$ui.btnNamesUndo.Add_Click({
    $logFile = $script:LastRenameLog
    if (-not $logFile) { $logFile = Get-ChildItem -LiteralPath (Join-Path $DataDir 'Logs') -Filter 'renames-*.tsv' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName }
    if (-not $logFile -or -not (Test-Path -LiteralPath $logFile)) { Show-Msg 'There is no rename batch to undo.'; return }
    $lines = @([IO.File]::ReadAllLines($logFile))
    if (-not (Confirm-Action "Undo the rename batch from $([IO.Path]::GetFileNameWithoutExtension($logFile).Replace('renames-',''))? ($($lines.Count) file(s))" $AppName 'Undo renames' 'Cancel')) { return }
    $fails = 0
    [array]::Reverse($lines)
    foreach ($l in $lines) { $p = $l.Split("`t"); try { if (Test-Path -LiteralPath $p[1]) { [IO.File]::Move($p[1], $p[0]) } } catch { $fails++; Write-StartLog "Couldn't undo the rename of $($p[1]): $($_.Exception.Message)" } }
    Rename-Item -LiteralPath $logFile -NewName ([IO.Path]::GetFileName($logFile) + '.undone') -ErrorAction SilentlyContinue
    $script:LastRenameLog = $null
    Show-Msg $(if ($fails) { "Undone, but $fails file(s) couldn't be put back." } else { 'Rename batch undone.' })
    Start-Scan
})

$ui.btnDupesPlay.Add_Click({ $r = $ui.dgDupes.SelectedItem; if ($r) { Start-Process -FilePath $r.Path } })
$ui.btnDupesOpen.Add_Click({ $r = $ui.dgDupes.SelectedItem; if ($r) { Open-InExplorer $r.Path } })
$ui.btnDupesMove.Add_Click({
    $rows = @($ui.dgDupes.SelectedItems); if (-not $rows) { Show-Msg 'Select the copies you want to move out first.'; return }
    $hold = "$($TVT.Settings.HoldFolder)".Trim()
    if (-not $hold) { Show-Msg 'Set a holding folder in Settings first.'; return }
    if (-not (Confirm-Action "Move $($rows.Count) file(s) into:`n$hold`n`nThey're moved, not deleted - you can delete them from there when you're sure." $AppName 'Move them' 'Cancel')) { return }
    $fails = @()
    foreach ($r in $rows) { try { Move-WithSidecars $r.Path (Join-Path $hold $r.Show) } catch { $fails += "$($r.File): $($_.Exception.Message)" } }
    if ($fails) { Show-Msg ("Some files couldn't be moved:`n" + ($fails -join "`n")) 'TV Toolkit' 'Warning' }
    Start-Scan
})

# ---------- events: problem files ----------
$ui.btnProbRun.Add_Click({ Start-ProblemCheck })
$ui.cmbProbType.Add_SelectionChanged({ Update-ProblemGrid })
$ui.btnProbOpen.Add_Click({ $r = $ui.dgProblems.SelectedItem; if ($r) { Open-InExplorer $r.Path } })
$ui.btnProbPlay.Add_Click({ $r = $ui.dgProblems.SelectedItem; if ($r -and $r.Kind -eq 'file' -and $script:VideoExt -contains [IO.Path]::GetExtension($r.Path).ToLowerInvariant()) { try { Start-Process -FilePath $r.Path } catch { Write-Verbose $_.Exception.Message } } })
$ui.dgProblems.Add_MouseDoubleClick({ $r = $ui.dgProblems.SelectedItem; if ($r) { Open-InExplorer $r.Path } })
$ui.btnProbHold.Add_Click({
    $rows = @($ui.dgProblems.SelectedItems | Where-Object { $_.Kind -eq 'file' })
    if (-not $rows) { Show-Msg 'Select one or more files first (folders are handled by Remove empty folders).'; return }
    $hold = "$($TVT.Settings.HoldFolder)".Trim()
    if (-not $hold) { Show-Msg 'Set a holding folder in Settings first.'; return }
    if (-not (Confirm-Action "Move $($rows.Count) file(s) into:`n$hold`n`nThey're moved, not deleted." $AppName 'Move them' 'Cancel')) { return }
    $fails = @(); $done = 0
    foreach ($r in $rows) {
        if (-not (Test-Path -LiteralPath $r.Path)) { continue }
        try { Move-WithSidecars $r.Path (Join-Path $hold $r.Show); $done++ } catch { $fails += "$([IO.Path]::GetFileName($r.Path)): $($_.Exception.Message)" }
    }
    if ($fails) { Show-Msg ("Some files couldn't be moved:`n" + ($fails -join "`n")) 'TV Toolkit' 'Warning' } else { Set-Status "Moved $done file(s) to the holding folder." }
    Start-Scan; Start-ProblemCheck
})
$ui.btnProbSeason.Add_Click({
    $rows = @($ui.dgProblems.SelectedItems | Where-Object { $_.Type -eq 'Not in a season folder' -and $_.Target })
    if (-not $rows) { Show-Msg "Select one or more 'Not in a season folder' rows that say which season they belong in."; return }
    $preview = ($rows | Select-Object -First 8 | ForEach-Object { "$([IO.Path]::GetFileName($_.Path))`n   -> $($_.Target)\" }) -join "`n"
    if (-not (Confirm-Action "Move $($rows.Count) episode(s) into their season folders? Subtitles and other files with the same name go with them.`n`n$preview" $AppName 'Move them' 'Cancel')) { return }
    $fails = @()
    foreach ($r in $rows) {
        $show = $script:Lib[$r.Folder]; if (-not $show) { continue }
        try { Move-WithSidecars $r.Path (Join-Path $show.Path $r.Target) } catch { $fails += "$([IO.Path]::GetFileName($r.Path)): $($_.Exception.Message)" }
    }
    if ($fails) { Show-Msg ("Some files couldn't be moved:`n" + ($fails -join "`n")) 'TV Toolkit' 'Warning' }
    Start-Scan; Start-ProblemCheck
})
$ui.btnProbEmpty.Add_Click({
    $rows = @($ui.dgProblems.SelectedItems | Where-Object { $_.Kind -eq 'dir' })
    if (-not $rows) { $rows = @($script:ProblemRows | Where-Object { $_.Kind -eq 'dir' }) }
    if (-not $rows) { Show-Msg 'There are no empty folders in the list.'; return }
    if (-not (Confirm-Action "Remove $($rows.Count) empty folder(s)? Only folders that are still completely empty are removed." $AppName 'Remove folders' 'Cancel')) { return }
    $n = 0
    foreach ($r in ($rows | Sort-Object { $_.Path.Length } -Descending)) {
        try { if ((Test-Path -LiteralPath $r.Path) -and @([IO.Directory]::GetFileSystemEntries($r.Path)).Count -eq 0) { [IO.Directory]::Delete($r.Path); $n++ } } catch { Write-Verbose $_.Exception.Message }
    }
    Set-Status "Removed $n empty folder(s)."
    Start-ProblemCheck
})

