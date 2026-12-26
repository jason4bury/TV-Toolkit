# ---------- new episodes page ----------
$ui.cmbNewRange.ItemsSource = @('Arrived in the last 2 days', 'Arrived in the last 7 days', 'Arrived in the last 14 days', 'Arrived in the last 30 days', 'Using my setting')
$ui.cmbNewRange.SelectedIndex = 4
function Get-NewRangeCutoff {
    switch ($ui.cmbNewRange.SelectedIndex) {
        0 { return (Get-Date).ToUniversalTime().AddDays(-2).Ticks }
        1 { return (Get-Date).ToUniversalTime().AddDays(-7).Ticks }
        2 { return (Get-Date).ToUniversalTime().AddDays(-14).Ticks }
        3 { return (Get-Date).ToUniversalTime().AddDays(-30).Ticks }
        default { return (Get-NewCutoff) }
    }
}
function Update-NewTabHeader {
    $cutoff = Get-NewCutoff; $n = 0
    foreach ($show in $script:Lib.Values) { $n += (Get-ShowCounts $show $cutoff).New }
    $ui.tNew.Header = $(if ($n -gt 0) { "New  ($n)" } else { 'New' })
    Update-HeadStats
}
function Update-NewPage {
    $all = $false
    $cutoff = Get-NewRangeCutoff
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($show in $script:Lib.Values) {
        $info = $null; $iid = Get-ShowInfoId $show; if ($iid -gt 0) { $info = Get-SeriesInfo $iid -CacheOnly }
        $titles = @{}; $imgs = @{}; if ($info) { foreach ($e in @($info.Episodes)) { $titles["$($e.S)|$($e.E)"] = $e.Title; $imgs["$($e.S)|$($e.E)"] = "$($e.Img)" } }
        foreach ($k in $show.EpKeys.Keys) {
            if (-not $all -and -not (Test-NewKey $show $k $cutoff)) { continue }
            $f = $show.EpKeys[$k]; $p = $k.Split('|')
            $t = $titles[$k]; if (-not $t) { $t = $f.TitlePart }
            $added = [datetime]::new($f.Added, [DateTimeKind]::Utc).ToLocalTime()
            $tu = "$($imgs[$k])"
            $rows.Add([pscustomobject]@{ ThumbUrl = $tu; Thumb = [Windows.Media.ImageSource](Get-CachedBitmap (Get-ThumbPath $tu) 176); Show = $show.Folder; Folder = $show.Folder; S = [int]$p[0]; E = [int]$p[1]; Ep = (Format-Ep ([int]$p[0]) ([int]$p[1])); Title = $t
                Added = $f.Added; AddedText = $added.ToString('ddd d MMM'); Res = $f.Res; SizeText = (Format-Size $f.Size); Path = $f.Path })
        }
    }
    $sorted = @($rows | Sort-Object @{ Expression = 'Added'; Descending = $true }, Show, S, E)
    if ($all) { $sorted = @($rows | Sort-Object Show, S, E) }
    $ui.dgNew.ItemsSource = $sorted
    $shows = @($sorted | Select-Object -ExpandProperty Folder -Unique).Count
    $ui.txtNewSummary.Text = "$($sorted.Count) episode(s) in $shows show(s)"
    $ui.txtNewHint.Text = "Episodes that arrived on your TV drive recently, newest first. 'Not new' takes them off the list."
    Update-NewTabHeader
    if ($sorted.Count) {
        # shows whose saved info predates episode pictures: refresh them once, together
        $old = New-Object System.Collections.Generic.List[int]
        $seenF = @{}
        foreach ($r in $sorted) {
            if ($seenF.ContainsKey($r.Folder)) { continue }; $seenF[$r.Folder] = $true
            $iid = Get-ShowInfoId $script:Lib[$r.Folder]; if ($iid -le 0 -or $script:ThumbUpgraded.ContainsKey($iid)) { continue }
            if (-not (Test-InfoHasImg (Get-SeriesInfo $iid -CacheOnly))) { $old.Add($iid); $script:ThumbUpgraded[$iid] = $true }
        }
        if ($old.Count -and -not $script:BusyGroups['info']) {
            $al = New-Object object[] 1; $al[0] = $old.ToArray()
            Start-Work "Getting episode pictures for $($old.Count) show(s)" { param($ids) foreach ($i in $ids) { try { Get-SeriesInfo $i -Force | Out-Null } catch { Write-Verbose $_.Exception.Message } } } $al {
                param($res, $err)
                if ($ui.tabMain.SelectedItem -eq $ui.tNew) { Update-NewPage }
            } 'info' | Out-Null
        } else { Request-EpisodeThumbs $sorted $null { if ($ui.tabMain.SelectedItem -eq $ui.tNew) { Update-NewPage } } }
    }
}

# ---------- video details (resolution / length from the files) ----------
$script:MediaResult = $null
function Start-MediaProbe([switch]$All) {
    if ($script:BusyGroups['media']) { return }
    $items = foreach ($show in $script:Lib.Values) { foreach ($f in $show.Files) { , @($f.Path, $f.Size, $f.Ticks) } }
    $items = @($items)
    if (-not $All) {
        $need = @($script:Lib.Values | ForEach-Object { $_.Files } | Where-Object { $_.ResSource -ne 'file' -and $_.Seconds -le 0 })
        if ($need.Count -eq 0) { return }
    }
    Start-Work 'Reading video details' { param($items, $all) Invoke-MediaProbe $items -All:$all } @($items, [bool]$All) {
        param($res, $err)
        if ($err) { Set-Status "Video details: $err"; return }
        $r = $res[0]; $script:MediaResult = $r
        Update-MediaInfo
        if ($r.Checked -gt 0) {
            $msg = "Video details: read $($r.Ok) of $($r.Checked) file(s)."
            if ($r.Failed -gt 0 -and -not $r.FFprobe) { $msg += " $($r.Failed) couldn't be read - installing ffprobe (winget install Gyan.FFmpeg) would let TV Toolkit read them." }
            Set-Status $msg
        }
        if ($ui.tabMain.SelectedItem -eq $ui.tStats) { Update-StatsPage }
        elseif ($ui.tabMain.SelectedItem -eq $ui.tDupes) { Update-DupesPage }
        if ($script:CurrentShow) { Update-EpisodeList }
    } 'media' $null -Sta:$true | Out-Null
}
function Update-MediaInfo {
    $media = Import-MediaInfo
    foreach ($show in $script:Lib.Values) {
        foreach ($f in $show.Files) {
            $mi = $media[$f.Path]
            if ($mi -and [int64]$mi[1] -eq $f.Size) {
                $f.Width = [int]$mi[3]; $f.Height = [int]$mi[4]; $f.Seconds = [int]$mi[5]
                if ($f.Width -gt 0) { $f.Res = Get-VideoClass $f.Width $f.Height; $f.ResSource = 'file' }
            }
        }
    }
}

# ---------- problem files page ----------
$script:ProblemRows = @()
$script:ProblemsChecked = $false
$ui.cmbProbType.ItemsSource = @('Everything')
$ui.cmbProbType.SelectedIndex = 0
function Update-ProblemGrid {
    $sel = "$($ui.cmbProbType.SelectedItem)"
    $rows = @($script:ProblemRows | Where-Object { -not $sel -or $sel -eq 'Everything' -or $sel -like "$($_.Type) (*" })
    $ui.dgProblems.ItemsSource = @($rows | Sort-Object Type, Show, File)
    $ui.txtProbSummary.Text = $(if ($script:ProblemsChecked) { "$($rows.Count) item(s)$(if ($rows.Count -ne $script:ProblemRows.Count) { " of $($script:ProblemRows.Count)" })" } else { "Press Check now to look through your show folders" })
}
function Start-ProblemCheck {
    Start-Work 'Looking for problem files' { param($lib) [pscustomobject]@{ Rows = @(Get-ProblemFiles $lib) } } @(, $script:Lib) {
        param($res, $err)
        if ($err) { Set-Status "Problem files: $err"; return }
        $script:ProblemRows = @($res[0].Rows | Where-Object { $_ })
        $script:ProblemsChecked = $true
        $types = @($script:ProblemRows | Group-Object Type | Sort-Object Name | ForEach-Object { "$($_.Name) ($($_.Count))" })
        $keep = "$($ui.cmbProbType.SelectedItem)"
        $ui.cmbProbType.ItemsSource = @('Everything') + $types
        $hit = @($ui.cmbProbType.ItemsSource | Where-Object { $_ -and $keep -and $_.Split('(')[0] -eq $keep.Split('(')[0] } | Select-Object -First 1)
        $ui.cmbProbType.SelectedItem = $(if ($hit) { $hit[0] } else { 'Everything' })
        Update-ProblemGrid
        Set-Status "Problem check done: $($script:ProblemRows.Count) item(s)."
    } 'problems' | Out-Null
}
function Move-WithSidecars([string]$path, [string]$destDir) {
    # Moves a file plus anything that belongs with it (subtitles, .nfo, -thumb.jpg) into destDir.
    # Another video with the same name (e.g. the .mkv copy of a duplicate .avi) stays where it is.
    # If another copy stays behind, the subtitles and artwork stay with that copy.
    $dir = Split-Path -Parent $path; $base = [IO.Path]::GetFileNameWithoutExtension($path)
    $all = [IO.Directory]::GetFiles($dir)
    $otherCopy = @($all | Where-Object { $_ -ne $path -and [IO.Path]::GetFileNameWithoutExtension($_) -eq $base -and $script:VideoExt -contains [IO.Path]::GetExtension($_).ToLowerInvariant() }).Count -gt 0
    $files = @($all | Where-Object { $_ -eq $path -or (-not $otherCopy -and (Test-SidecarName ([IO.Path]::GetFileName($_)) $base)) })
    foreach ($f in $files) {
        $n = [IO.Path]::GetFileName($f)
        if (Test-Path -LiteralPath (Join-Path $destDir $n)) { throw "'$n' already exists in $destDir" }
    }
    if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
    foreach ($f in $files) { Move-Item -LiteralPath $f -Destination (Join-Path $destDir ([IO.Path]::GetFileName($f))) }
}

# ---------- stats page ----------
function New-BarRows($pairs, [int]$Max = 8, [string]$Unit = '', [scriptblock]$Fmt = $null) {
    # pairs: objects with Label, Value (number), optional Tip. Returns rows with Pct as pixel width (max 300)
    $top = @($pairs | Sort-Object @{ Expression = 'Value'; Descending = $true }, Label | Select-Object -First $Max)
    $peak = 0; foreach ($p in $top) { if ($p.Value -gt $peak) { $peak = $p.Value } }
    foreach ($p in $top) {
        $vt = $(if ($Fmt) { & $Fmt $p.Value } else { "$($p.Value)$Unit" })
        $frac = [double]$(if ($peak -gt 0) { [math]::Max(0.015, [double]$p.Value / $peak) } else { 0 })
        [pscustomobject]@{ Label = $p.Label; ValueText = $vt; BarStar = [Windows.GridLength]::new([double]($frac * 1000), [Windows.GridUnitType]::Star); RestStar = [Windows.GridLength]::new([double]((1 - $frac) * 1000 + 0.001), [Windows.GridUnitType]::Star); Tip = $(if ($p.Tip) { $p.Tip } else { "$($p.Label): $vt" }) }
    }
}
function New-MonthBars([hashtable]$byMonth, [string]$noun) {
    $months = @(); $now = Get-Date
    for ($i = 11; $i -ge 0; $i--) { $months += $now.AddMonths(-$i).ToString('yyyy-MM') }
    $peak = 0; foreach ($k in $months) { if ([int]$byMonth[$k] -gt $peak) { $peak = [int]$byMonth[$k] } }
    $last = $months[-1]
    foreach ($k in $months) {
        $v = [int]$byMonth[$k]
        $d = [datetime]::ParseExact($k + '-01', 'yyyy-MM-dd', $null)
        [pscustomobject]@{ Label = $d.ToString('MMM'); Top = $(if ($v -gt 0 -and ($v -eq $peak -or $k -eq $last)) { "$v" } else { '' })
            BarHeight = [double]$(if ($peak -gt 0 -and $v -gt 0) { [math]::Max(3, $v / $peak * 130) } else { 0 }); BarBrush = [Windows.Media.Brush]$(if ($k -eq $last) { $StatBr.Current } else { $StatBr.Bar })
            Tip = "$($d.ToString('MMMM yyyy')): $v $noun" }
    }
}
$StatBr = @{ Bar = $Win.FindResource('Accent'); Current = $Win.FindResource('Accent2'); Text = $Win.FindResource('Text'); Good = $Win.FindResource('Good'); Warn = $Win.FindResource('Warn'); Bad = $Win.FindResource('Bad') }
function Get-DriveTiles($shows) {
    # One tile per TV drive: free space, a used/free bar and a rough 'full in' estimate from how fast episodes arrive
    $tiles = @()
    $since = (Get-Date).ToUniversalTime().AddDays(-182).Ticks
    $drives = @{}
    foreach ($r in @($TVT.Settings.Roots)) { if ("$r" -match '^([A-Za-z]):') { $drives[$Matches[1].ToUpper()] = $true } }
    foreach ($letter in ($drives.Keys | Sort-Object)) {
        try { $di = [IO.DriveInfo]::new($letter); if (-not $di.IsReady) { continue } } catch { continue }   # drive not there or not ready: no tile for it
        $total = [double]$di.TotalSize; $free = [double]$di.AvailableFreeSpace; $used = $total - $free
        if ($total -le 0) { continue }
        $recent = 0.0
        foreach ($sh in $shows) { if ($sh.Path -like "$($letter):*") { foreach ($f in $sh.Files) { if ($f.Added -ge $since) { $recent += $f.Size } } } }
        $perMonth = $recent / 6
        $pct = [math]::Round($used / $total * 100)
        $fullIn = ''
        if ($perMonth -gt 1GB) {
            $months = $free / $perMonth
            $fullIn = $(if ($months -ge 24) { "full in about $([math]::Round($months / 12)) years" } elseif ($months -ge 1) { "full in about $([math]::Round($months)) months" } else { 'full within a month' })
        }
        $fmt = { param($b) if ($b -ge 1TB) { '{0:N1} TB' -f ($b / 1TB) } else { '{0:N0} GB' -f ($b / 1GB) } }
        $tip = "$($letter): drive`nUsed: $(& $fmt $used) of $(& $fmt $total) ($pct%)`nFree: $(& $fmt $free)`nTV added in the last 6 months: $(& $fmt $recent) (about $(& $fmt $perMonth) a month)"
        $tiles += [pscustomobject]@{ Label = "$($letter): drive free"; Value = (& $fmt $free); Sub = "$pct% used of $(& $fmt $total)$(if ($fullIn) { " $DOT $fullIn" })"; Tip = $tip
            BarVis = 'Visible'; BarUsed = [Windows.GridLength]::new([double][math]::Max(1, $pct), [Windows.GridUnitType]::Star); BarFree = [Windows.GridLength]::new([double][math]::Max(1, 100 - $pct), [Windows.GridUnitType]::Star)
            BarBrush = [Windows.Media.Brush]$(if ($pct -ge 90) { $StatBr.Bad } elseif ($pct -ge 75) { $StatBr.Warn } else { $StatBr.Bar }) }
    }
    return $tiles
}
function Format-Duration([double]$minutes) {
    if ($minutes -le 0) { return '0 h' }
    $h = $minutes / 60
    if ($h -ge 48) { return ('{0:N1} days' -f ($h / 24)) }
    return ('{0:N0} h' -f $h)
}
function Update-StatsPage {
    $ui.txtStatsWhen.Text = "Your library as of $(Get-Date -Format 'dddd d MMMM, HH:mm')"
    $shows = @($script:Lib.Values)
    $eps = 0; $files = 0; $size = [int64]0; $seasons = 0
    $cont = 0; $ended = 0; $other = 0; $waiting = 0
    $nets = @{}; $genres = @{}; $res = @{ '2160p' = 0; '1080p' = 0; '720p' = 0; 'SD' = 0; '?' = 0 }
    $addedBy = @{}
    $minsOnDisk = 0.0; $knownEps = 0
    $realLen = 0; $resRead = 0
    $wk = (Get-Date).ToUniversalTime().AddDays(-7).Ticks; $mo = (Get-Date).ToUniversalTime().AddDays(-30).Ticks; $newWeek = 0; $newMonth = 0
    $big = @(); $most = @()
    foreach ($show in $shows) {
        $eps += $show.EpisodeCount; $files += $show.Files.Count; $size += $show.Size
        $seasons += @($show.Seasons | Where-Object { $_ -gt 0 }).Count
        if ($show.EpisodeCount -eq 0) { $waiting++ }
        $idx = Get-ShowIndex $show
        if ($idx -and $idx.Status -match 'Ended') { $ended++ } elseif ($idx -and $idx.Status -match 'Continuing|Running') { $cont++ } else { $other++ }
        if ($idx -and $idx.Network) { $nets[$idx.Network] = [int]$nets[$idx.Network] + 1 }
        if ($idx -and $idx.Genres) { foreach ($g in ($idx.Genres -split ',\s*')) { if ($g) { $genres[$g] = [int]$genres[$g] + 1 } } }
        $info = $null; $iid = Get-ShowInfoId $show; if ($iid -gt 0) { $info = Get-SeriesInfo $iid -CacheOnly }
        $rt = @{}; if ($info) { foreach ($e in @($info.Episodes)) { if ($e -and $e.Runtime) { $r = 0; if ([int]::TryParse("$($e.Runtime)", [ref]$r) -and $r -gt 0) { $rt["$($e.S)|$($e.E)"] = $r } } } }
        foreach ($f in $show.Files) {
            $res[$f.Res]++; if ($f.ResSource -eq 'file') { $resRead++ }
            $mk = ([datetime]::new($f.Added, [DateTimeKind]::Utc)).ToLocalTime().ToString('yyyy-MM'); $addedBy[$mk] = [int]$addedBy[$mk] + 1
            if ($f.Added -ge $wk) { $newWeek++ }; if ($f.Added -ge $mo) { $newMonth++ }
        }
        foreach ($k in $show.EpKeys.Keys) {
            $fk = $show.EpKeys[$k]
            if ($fk -and $fk.Seconds -gt 0) { $minsOnDisk += $fk.Seconds / 60.0 / [math]::Max(1, @($fk.Eps).Count); $knownEps++; $realLen++ }
            elseif ($rt.ContainsKey($k)) { $minsOnDisk += $rt[$k]; $knownEps++ }
        }
        if ($show.Size -gt 0) { $big += [pscustomobject]@{ Label = $show.Folder; Value = [double]$show.Size } }
        if ($show.EpisodeCount -gt 0) { $most += [pscustomobject]@{ Label = $show.Folder; Value = $show.EpisodeCount } }
    }
    if ($script:PeopleDirty) { try { Build-CastIndex } catch { Write-Verbose $_.Exception.Message } }
    $tiles = @(
        [pscustomobject]@{ Label = 'Shows'; Value = "$($shows.Count)"; Sub = "$cont continuing $DOT $ended ended$(if ($waiting) { " $DOT $waiting waiting" })"; Tip = "$($shows.Count) show folders on your TV drive" }
        [pscustomobject]@{ Label = 'Episodes on disk'; Value = ('{0:N0}' -f $eps); Sub = "$seasons seasons $DOT $files files"; Tip = "$eps episodes in $files video files" }
        [pscustomobject]@{ Label = 'Space used'; Value = (Format-SizeWhole $size); Sub = $(if ($files) { "about $(Format-Size ($size / $files)) per file" } else { '' }); Tip = 'Total size of all episode files' }
        [pscustomobject]@{ Label = 'Viewing time on disk'; Value = (Format-Duration $minsOnDisk); Sub = "from $knownEps of $eps episodes with a known length"; Tip = "Uses each file's real length where it could be read ($realLen episodes), otherwise TVmaze's running time" }
        [pscustomobject]@{ Label = 'New this week'; Value = "$newWeek"; Sub = "$newMonth in the last 30 days"; Tip = 'Episode files that arrived on the drive' }
        [pscustomobject]@{ Label = 'Cast'; Value = ('{0:N0}' -f $script:People.Count); Sub = "$(@($script:People.Values | Where-Object { $_.Shows.Count -gt 1 }).Count) in more than one show"; Tip = 'People in the cast of your shows' }
        [pscustomobject]@{ Label = 'Channels'; Value = "$($nets.Count)"; Sub = "$($genres.Count) genres"; Tip = 'Different channels and streaming services' }
    )
    $tiles = @(Get-DriveTiles $shows) + $tiles
    $one = [Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)
    $tiles = @(foreach ($t in $tiles) {
        $hasBar = $t.PSObject.Properties.Name -contains 'BarVis'
        [pscustomobject]@{ Label = $t.Label; Value = $t.Value; Sub = $t.Sub; Tip = $t.Tip; ValueBrush = [Windows.Media.Brush]$StatBr.Text
            BarVis = $(if ($hasBar) { $t.BarVis } else { 'Collapsed' })
            BarUsed = [Windows.GridLength]$(if ($hasBar) { $t.BarUsed } else { $one }); BarFree = [Windows.GridLength]$(if ($hasBar) { $t.BarFree } else { $one })
            BarBrush = [Windows.Media.Brush]$(if ($hasBar) { $t.BarBrush } else { $StatBr.Bar }) }
    })
    $ui.icStatTiles.ItemsSource = $tiles
    $ui.icStatAdded.ItemsSource = @(New-MonthBars $addedBy 'episodes added')
    $ui.icStatAddedSub.Text = 'Episode files arriving each month, last 12 months (this month in yellow)'
    $ui.icStatNetworks.ItemsSource = @(New-BarRows @($nets.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Label = $_.Key; Value = $_.Value } }) 10 '' { param($v) "$v show$(if ($v -ne 1) { 's' })" })
    $ui.icStatGenres.ItemsSource = @(New-BarRows @($genres.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Label = $_.Key; Value = $_.Value } }) 10 '' { param($v) "$v show$(if ($v -ne 1) { 's' })" })
    $ui.icStatBiggest.ItemsSource = @(New-BarRows $big 10 '' { param($v) Format-SizeWhole $v })
    $ui.icStatMostEps.ItemsSource = @(New-BarRows $most 10 '' { param($v) "$v eps" })
    $resRows = foreach ($k in '2160p', '1080p', '720p', 'SD', '?') { if ($res[$k] -gt 0) { [pscustomobject]@{ Label = $(if ($k -eq '?') { 'Not stated' } else { $k }); Value = $res[$k]; Tip = "$($res[$k]) file(s) at $k" } } }
    $ui.icStatRes.ItemsSource = @(New-BarRows @($resRows) 5 '' { param($v) "$v files" })
    $tf = 0; foreach ($sh in $shows) { $tf += $sh.Files.Count }
    $ui.txtStatResSub.Text = $(if ($script:BusyGroups['media']) { "Reading video details from your files... ($resRead of $tf done so far)" }
        elseif ($resRead -ge $tf) { 'Episode files by resolution, read from the video files themselves' }
        else { "Read from the video files ($resRead of $tf); the rest from file names$(if ($script:MediaResult -and -not $script:MediaResult.FFprobe -and $script:MediaResult.Failed -gt 0) { ' - install ffprobe to read the others' })" })
}

# ---------- calendar page ----------
function New-Brush([string]$hex) { $b = (New-Object Windows.Media.BrushConverter).ConvertFromString((Convert-ThemeColours $hex)); $b.Freeze(); return $b }
$CalBr = @{
    Have = (New-Brush '#5CC98A'); Missing = (New-Brush '#E5566B'); Today = (New-Brush '#F4C542'); Upcoming = (New-Brush '#98A2B3')
    HeadToday = (New-Brush '#F4C542'); HeadNormal = (New-Brush '#1F242D'); HeadPast = (New-Brush '#1A1E25')
    FgDark = (New-Brush '#111418'); FgLight = (New-Brush '#E9ECF2'); SubDark = (New-Brush '#3A3320'); SubLight = (New-Brush '#98A2B3')
    BorderToday = (New-Brush '#F4C542'); BorderNormal = (New-Brush '#2C333F'); CountNormal = (New-Brush '#35C2D6')
}
function ConvertTo-IcsText([string]$t) { return $t.Replace('\', '\\').Replace(';', '\;').Replace(',', '\,').Replace("`r", '').Replace("`n", '\n') }
function Export-CalendarIcs {
    $rows = @($script:CalRows)
    if ($rows.Count -eq 0) { $rows = @(Get-CalendarEpisodes $script:Lib $script:MatchMap) }
    $today = (Get-Date).ToString('yyyy-MM-dd')
    $up = @($rows | Where-Object { $_.Date -ge $today } | Sort-Object Date, Time, Show, S, E)
    if ($up.Count -eq 0) { Show-Msg "There's nothing coming up in the next 3 months. Press Refresh airing info first if you haven't for a while."; return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'Calendar file (*.ics)|*.ics'; $dlg.FileName = 'TV Toolkit - coming up.ics'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($Win)) { return }
    $stamp = (Get-Date).ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'")
    $sb = New-Object Text.StringBuilder
    $add = { param($line)
        # calendar files want lines of 75 characters or less; longer ones carry on after a space
        while ($line.Length -gt 74) { [void]$sb.Append($line.Substring(0, 74) + "`r`n"); $line = ' ' + $line.Substring(74) }
        [void]$sb.Append($line + "`r`n") }
    & $add 'BEGIN:VCALENDAR'; & $add 'VERSION:2.0'; & $add "PRODID:-//TV Toolkit//$AppVersion//EN"; & $add 'CALSCALE:GREGORIAN'; & $add 'X-WR-CALNAME:TV Toolkit'
    foreach ($r in $up) {
        $uid = ("{0}-{1}-{2}" -f ($r.Folder -replace '[^A-Za-z0-9]', ''), $r.S, $r.E) + '@tvtoolkit'
        & $add 'BEGIN:VEVENT'
        & $add "UID:$uid"; & $add "DTSTAMP:$stamp"
        if ($r.Time) {
            $st = [datetime]::ParseExact("$($r.Date) $($r.Time)", 'yyyy-MM-dd HH:mm', $null)
            $mins = 60; if ("$($r.Runtime)" -match '^\d+$' -and [int]$r.Runtime -gt 0) { $mins = [int]$r.Runtime }
            & $add ("DTSTART:" + $st.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'"))
            & $add ("DTEND:" + $st.AddMinutes($mins).ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'"))
        } else {
            $d = [datetime]::ParseExact($r.Date, 'yyyy-MM-dd', $null)
            & $add ("DTSTART;VALUE=DATE:" + $d.ToString('yyyyMMdd')); & $add ("DTEND;VALUE=DATE:" + $d.AddDays(1).ToString('yyyyMMdd'))
        }
        & $add ("SUMMARY:" + (ConvertTo-IcsText "$($r.Show) - $($r.Ep)$(if ($r.Title) { " $($r.Title)" })"))
        $desc = @("$($r.Show), $($r.Ep)$(if ($r.Title) { ": $($r.Title)" })"); if ($r.Network) { $desc += "On $($r.Network)" }; if ($r.Have) { $desc += 'Already on your TV drive' }
        & $add ("DESCRIPTION:" + (ConvertTo-IcsText ($desc -join "`n")))
        if ($r.Network) { & $add ("LOCATION:" + (ConvertTo-IcsText $r.Network)) }
        & $add 'TRANSP:TRANSPARENT'
        & $add 'END:VEVENT'
    }
    & $add 'END:VCALENDAR'
    try { [IO.File]::WriteAllText($dlg.FileName, $sb.ToString(), (New-Object Text.UTF8Encoding($false))) } catch { Show-Msg "Couldn't save the file:`n$($_.Exception.Message)" 'TV Toolkit' 'Warning'; return }
    Set-Status "Saved $($up.Count) episode(s) to $($dlg.FileName)"
    if (Confirm-Action "Saved $($up.Count) upcoming episode(s) to:`n$($dlg.FileName)`n`nOpen it now? Outlook (or your calendar app) will offer to add them. Saving again later and re-importing updates the same entries rather than doubling them." $AppName 'Open it' 'Not now') { try { Start-Process -FilePath $dlg.FileName } catch { Write-Verbose $_.Exception.Message } }
}
function Update-CalendarView {
    $today = (Get-Date).Date
    $start = $today.AddDays(7 * $script:CalOffset)
    $end = $start.AddDays(6)
    $ui.txtCalRange.Text = "$($start.ToString('ddd d MMM')) - $($end.ToString('ddd d MMM yyyy'))" + $(if ($script:CalOffset -eq 0) { '   (this week)' } else { '' })
    $hideHave = [bool]$ui.chkCalHideHave.IsChecked
    $rows = @($script:CalRows)
    $days = New-Object System.Collections.Generic.List[object]
    $total = 0
    for ($i = 0; $i -lt 7; $i++) {
        $d = $start.AddDays($i); $ds = $d.ToString('yyyy-MM-dd')
        $isToday = ($d -eq $today); $isPast = ($d -lt $today)
        $eps = foreach ($r in @($rows | Where-Object { $_.Date -eq $ds } | Sort-Object @{ Expression = { if ($_.Time) { $_.Time } else { '99:99' } } }, Show, S, E)) {
            if ($hideHave -and $r.Have) { continue }
            $show = $script:Lib[$r.Folder]
            if ($r.Have) { $st = 'ON DISK'; $bg = $CalBr.Have }
            elseif ($isPast) { $st = 'MISSING'; $bg = $CalBr.Missing }
            elseif ($isToday) { $st = 'TODAY'; $bg = $CalBr.Today }
            else { $st = 'UPCOMING'; $bg = $CalBr.Upcoming }
            $tl = @(); if ($r.Time) { $tl += $r.Time }; if ($r.Network) { $tl += $r.Network }; if ($r.Runtime) { $tl += "$($r.Runtime) min" }
            $pp = $null; if ($show) { $pp = Get-ShowPosterPath $show }
            [pscustomobject]@{ Folder = $r.Folder; Show = $r.Show; EpLine = "$($r.Ep)  $DOT  $($r.Title)"; TimeLine = ($tl -join "  $DOT  "); Status = $st; StatusBg = [Windows.Media.Brush]$bg
                Poster = [Windows.Media.ImageSource](Get-CachedBitmap $pp 100); Tip = "$($r.Show)`n$($r.Ep) - $($r.Title)`n$($d.ToString('dddd d MMMM'))$(if ($r.Time) { " at $($r.Time)" })$(if ($r.Network) { " on $($r.Network)" })`nClick to open the show" }
        }
        $eps = @($eps); $total += $eps.Count
        $days.Add([pscustomobject]@{
            DayName = $(if ($isToday) { 'Today' } elseif ($d -eq $today.AddDays(1)) { 'Tomorrow' } elseif ($d -eq $today.AddDays(-1)) { 'Yesterday' } else { $d.ToString('dddd') })
            DateText = $d.ToString('ddd d MMM'); Episodes = $eps; Count = $eps.Count; CountVis = $(if ($eps.Count) { 'Visible' } else { 'Collapsed' })
            EmptyText = $(if ($eps.Count) { '' } else { 'Nothing airing' })
            HeadBg = [Windows.Media.Brush]$(if ($isToday) { $CalBr.HeadToday } elseif ($isPast) { $CalBr.HeadPast } else { $CalBr.HeadNormal })
            HeadFg = [Windows.Media.Brush]$(if ($isToday) { $CalBr.FgDark } else { $CalBr.FgLight }); HeadSub = [Windows.Media.Brush]$(if ($isToday) { $CalBr.SubDark } else { $CalBr.SubLight })
            CountBg = [Windows.Media.Brush]$(if ($isToday) { $CalBr.FgDark } else { $CalBr.CountNormal })
            BorderBrush = [Windows.Media.Brush]$(if ($isToday) { $CalBr.BorderToday } else { $CalBr.BorderNormal }); BorderWidth = [Windows.Thickness]$(if ($isToday) { 2 } else { 1 })
        })
    }
    $ui.icCalendar.ItemsSource = $days
    $ui.txtCalSummary.Text = $(if (-not $script:CalLoaded) { 'Loading...' } else { "$total episode(s) this week from $(@($script:CalRows | Select-Object -ExpandProperty Folder -Unique).Count) airing show(s) in your library" })
    # Missed: aired in the 7 days before today, not on disk (only on the current week)
    $missed = @()
    if ($script:CalOffset -eq 0) {
        $f = $today.AddDays(-7).ToString('yyyy-MM-dd'); $t = $today.AddDays(-1).ToString('yyyy-MM-dd')
        $missed = @($rows | Where-Object { $_.Date -ge $f -and $_.Date -le $t -and -not $_.Have } | Sort-Object Date, Show | ForEach-Object {
            [pscustomobject]@{ Folder = $_.Folder; Label = "$($_.Show)  $($_.Ep)"; Tip = "$($_.Ep) - $($_.Title)`nAired $(Format-Date $_.Date)`nClick to open the show" } })
    }
    $ui.icCalMissed.ItemsSource = $missed
    $ui.txtCalMissed.Text = "Missed in the last 7 days ($($missed.Count)):"
    $ui.bdCalMissed.Visibility = $(if ($missed.Count) { 'Visible' } else { 'Collapsed' })
}
function Start-CalendarLoad([switch]$Refresh) {
    Start-Work $(if ($Refresh) { 'Refreshing airing info' } else { 'Loading calendar' }) {
        param($lib, $mm, $refresh)
        [pscustomobject]@{ Rows = @(Get-CalendarEpisodes $lib $mm -Refresh:$refresh) }
    } @($script:Lib, $script:MatchMap, [bool]$Refresh) {
        param($res, $err, $wasRefresh)
        if ($err) { Set-Status "Calendar: $err" }
        if ($res -and $res.Count) { $script:CalRows = @($res[0].Rows | Where-Object { $_ }) }
        $script:CalLoaded = $true
        if ($wasRefresh) { $script:Index = Import-SeriesIndex; $script:CalRefreshedThisRun = $true }
        if ($ui.tabMain.SelectedItem -eq $ui.tCalendar) { Update-CalendarView }
        # first visit: show what's cached straight away, then quietly bring airing info up to date
        if (-not $wasRefresh -and -not $script:CalRefreshedThisRun -and -not $script:BusyGroups['info']) { Start-CalendarLoad -Refresh }
    } $(if ($Refresh) { 'info' } else { '' }) ([bool]$Refresh) | Out-Null
}

# ---------- cast page ----------
$ui.cmbCastFilter.ItemsSource = @('Everyone', 'In 2 or more of my shows', 'Main cast only (top 6 per show)')
$ui.cmbCastFilter.SelectedIndex = 0
$ui.cmbCastSort.ItemsSource = @('Most shows first', 'First name A-Z', 'Surname A-Z')
$ui.cmbCastSort.SelectedIndex = 0

function Build-CastIndex {
    $people = @{}
    $stale = New-Object System.Collections.Generic.List[int]
    foreach ($show in $script:Lib.Values) {
        $iid = Get-ShowInfoId $show; if ($iid -le 0) { continue }
        $info = Get-SeriesInfo $iid -CacheOnly; if (-not $info) { continue }
        $list = @($info.Cast | Where-Object { $_ })
        if ($list.Count -gt 0 -and -not ($list[0].PSObject.Properties.Name -contains 'PersonId')) { $stale.Add($iid) }
        $order = 0
        foreach ($c in $list) {
            $order++
            if (-not $c.Name) { continue }
            $key = Get-PersonKey $c
            $e = $people[$key]
            if (-not $e) {
                $perId = 0; try { $perId = [int]$c.PersonId } catch { Write-Verbose $_.Exception.Message }
                $e = [pscustomobject]@{ Key = $key; PersonId = $perId; Name = "$($c.Name)"; Image = "$($c.Image)"; Shows = (New-Object System.Collections.Generic.List[object]); BestOrder = 999 }
                $people[$key] = $e
            }
            if (-not $e.Image -and $c.Image) { $e.Image = "$($c.Image)" }
            if ($order -lt $e.BestOrder) { $e.BestOrder = $order }
            if (-not ($e.Shows | Where-Object { $_.Folder -eq $show.Folder })) { $e.Shows.Add([pscustomobject]@{ Folder = $show.Folder; Role = "$($c.Role)" }) }
        }
    }
    $script:People = $people
    $script:CastStale = @($stale | Sort-Object -Unique)
    $script:PeopleDirty = $false
}

function Update-CastWall {
    if ($script:PeopleDirty) { Build-CastIndex }
    $q = $ui.txtCastSearch.Text.Trim().ToLowerInvariant()
    $f = $ui.cmbCastFilter.SelectedIndex
    $items = New-Object System.Collections.Generic.List[object]
    $needPhotos = New-Object System.Collections.Generic.List[object]
    foreach ($e in $script:People.Values) {
        if ($f -eq 1 -and $e.Shows.Count -lt 2) { continue }
        if ($f -eq 2 -and $e.BestOrder -gt 6) { continue }
        if ($q) {
            $hay = ($e.Name + ' ' + (($e.Shows | ForEach-Object { "$($_.Role) $($_.Folder)" }) -join ' ')).ToLowerInvariant()
            if ($hay -notlike "*$q*") { continue }
        }
        $pp = Get-PersonPhotoPath $e.Image
        if ($e.Image -and -not (Test-Path -LiteralPath $pp) -and -not $script:CastPhotosAsked.ContainsKey($pp)) { $needPhotos.Add(@($e.Image, $pp)); $script:CastPhotosAsked[$pp] = $true }
        if ($e.Shows.Count -eq 1) { $sub = $e.Shows[0].Folder; if ($e.Shows[0].Role) { $sub = "$($e.Shows[0].Role) $DOT $sub" } } else { $sub = "$($e.Shows.Count) of your shows" }
        $tip = $e.Name + "`n" + (($e.Shows | ForEach-Object { if ($_.Role) { "$($_.Folder) - as $($_.Role)" } else { $_.Folder } }) -join "`n")
        $parts = $e.Name -split '\s+'
        $items.Add([pscustomobject]@{ Key = $e.Key; Name = $e.Name; Sub = $sub; Tip = $tip; Initials = (Get-Initials $e.Name); Photo = [Windows.Media.ImageSource](Get-CachedBitmap $pp 140)
            Count = $e.Shows.Count; Surname = $parts[-1] + ' ' + $e.Name; Order = $e.BestOrder })
    }
    switch ($ui.cmbCastSort.SelectedIndex) {
        1 { $sorted = @($items | Sort-Object Name) }
        2 { $sorted = @($items | Sort-Object Surname) }
        default { $sorted = @($items | Sort-Object @{ Expression = 'Count'; Descending = $true }, Order, Name) }
    }
    $ui.icPeople.ItemsSource = $sorted
    $ui.txtCastCount.Text = "$($sorted.Count) of $($script:People.Count) people"
    if ($script:People.Count -eq 0) {
        $ui.txtCastEmpty.Text = 'No cast yet. Cast comes from TVmaze once your shows are matched - open a few shows or use Utilities > Refresh all show info.'
        $ui.txtCastEmpty.Visibility = 'Visible'
    } elseif ($sorted.Count -eq 0) { $ui.txtCastEmpty.Text = 'Nobody matches that search.'; $ui.txtCastEmpty.Visibility = 'Visible' }
    else { $ui.txtCastEmpty.Visibility = 'Collapsed' }
    if ($needPhotos.Count -gt 0) {
        Start-Work "Fetching $($needPhotos.Count) cast photo(s)" { param($list) $i = 0; foreach ($p in $list) { $i++; Set-Progress ("Cast photos {0}/{1}" -f $i, $list.Count) ($i / $list.Count * 100); Save-WebFile $p[0] $p[1] | Out-Null } } @(, $needPhotos.ToArray()) {
            param($res, $err)
            if ($ui.tabMain.SelectedItem -eq $ui.tCast) { Update-CastWall }
        } 'castphotos' | Out-Null
    }
}

function Start-CastUpgrade {
    # Older show info didn't keep TVmaze person ids - fetch it again once so every face can be opened
    if ($script:CastStale.Count -eq 0 -or $script:BusyGroups['info']) { return }
    $ids = @($script:CastStale)
    Start-Work "Updating cast details for $($ids.Count) show(s)" {
        param($ids) $i = 0
        foreach ($id in $ids) { $i++; Set-Progress ("Cast details {0}/{1}" -f $i, $ids.Count) ($i / $ids.Count * 100); try { Get-SeriesInfo $id -Force | Out-Null } catch { Write-Verbose $_.Exception.Message } }
        Set-Progress 'Cast details up to date' 100
    } @(, $ids) {
        param($res, $err)
        $script:PeopleDirty = $true
        $script:Index = Import-SeriesIndex
        if ($ui.tabMain.SelectedItem -eq $ui.tCast) {
            Update-CastWall
            # carry the open person over to their new key
            if ($script:CurrentPersonKey -and $script:CurrentPersonKey.StartsWith('n:')) {
                $hit = @($script:People.Values | Where-Object { $_.Name.ToLowerInvariant() -eq $script:CurrentPersonKey.Substring(2) } | Select-Object -First 1)
                if ($hit) { $script:CurrentPersonKey = $hit[0].Key }
            }
        }
    } 'info' | Out-Null
}

function Update-CastPage { Update-CastWall; Start-CastUpgrade }

function Format-Age([string]$from, [string]$to) {
    try {
        $a = [datetime]::ParseExact($from.Substring(0, 10), 'yyyy-MM-dd', $null)
        $b = $(if ($to) { [datetime]::ParseExact($to.Substring(0, 10), 'yyyy-MM-dd', $null) } else { (Get-Date).Date })
        $n = $b.Year - $a.Year; if ($b.DayOfYear -lt $a.DayOfYear) { $n-- }
        return $n
    } catch { return $null }   # birth or death date not known exactly: no age shown
}

function Open-Person([string]$Key, [string]$ReturnFolder = $null, [string]$FallbackName = '', [string]$FallbackImage = '') {
    if ($script:PeopleDirty) { Build-CastIndex }
    $e = $script:People[$Key]
    if (-not $e) {
        $perId = 0; if ($Key -like 'p*') { [void][int]::TryParse($Key.Substring(1), [ref]$perId) }
        $e = [pscustomobject]@{ Key = $Key; PersonId = $perId; Name = $FallbackName; Image = $FallbackImage; Shows = (New-Object System.Collections.Generic.List[object]); BestOrder = 999 }
    }
    $script:CurrentPersonKey = $Key
    $script:PersonReturn = $ReturnFolder
    if ($ui.tabMain.SelectedItem -ne $ui.tCast) { $script:SkipCastRefresh = $true; $ui.tabMain.SelectedItem = $ui.tCast; $script:SkipCastRefresh = $false; Update-CastWall }
    $ui.bdPerson.Visibility = 'Visible'
    $ui.txtPersonName.Text = $e.Name
    $ui.txtPersonInitials.Text = Get-Initials $e.Name
    $ui.txtPersonMeta.Text = 'Getting details from TVmaze...'
    $ui.txtPersonMeta2.Text = ''
    $ui.txtPersonSummary.Text = $(if ($e.Shows.Count -gt 1) { "In $($e.Shows.Count) of your shows" } else { '' })
    $big = $(if ($e.PersonId -gt 0) { Join-Path $DataDir "Cache\people-large\$($e.PersonId).jpg" } else { '' })
    $img = $null
    if ($big -and (Test-Path -LiteralPath $big)) { $img = [Windows.Media.ImageSource](Get-Bitmap $big 320) }
    if (-not $img) { $img = [Windows.Media.ImageSource](Get-Bitmap (Get-PersonPhotoPath $e.Image) 320) }
    $ui.imgPerson.Source = $img
    if ($ReturnFolder) { $ui.btnPersonBack.Content = "$([char]0x2190)  Back to $ReturnFolder"; $ui.btnPersonBack.Visibility = 'Visible' } else { $ui.btnPersonBack.Visibility = 'Collapsed' }
    $ui.btnPersonTvmaze.Tag = $null
    $shows = foreach ($s in $e.Shows) {
        $show = $script:Lib[$s.Folder]
        $pp = $null; if ($show) { $pp = Get-ShowPosterPath $show }
        [pscustomobject]@{ Folder = $s.Folder; Title = $s.Folder; Role = $s.Role; Tip = "$($s.Folder)$(if ($s.Role) { "`nas $($s.Role)" })`nClick to open"; Poster = [Windows.Media.ImageSource](Get-CachedBitmap $pp 220) }
    }
    $ui.icPersonShows.ItemsSource = @($shows)
    $ui.txtPersonLibHead.Visibility = $(if (@($shows).Count) { 'Visible' } else { 'Collapsed' })
    $ui.dgCredits.ItemsSource = @()
    $ui.txtOtherHead.Text = 'Other TV'
    $ui.bdPersonBio.Visibility = 'Collapsed'; $ui.txtPersonBio.Text = ''
    Start-Work "Getting details for $($e.Name)" { param($id, $name) [pscustomobject]@{ P = (Get-PersonFull $id $name) } } @([int]$e.PersonId, "$($e.Name)") {
        param($res, $err, $key)
        if ($script:CurrentPersonKey -ne $key) { return }
        if ($err -or -not $res -or -not $res[0].P) { $ui.txtPersonMeta.Text = "Couldn't get details from TVmaze. $err"; return }
        Show-PersonDetails $res[0].P
    } '' $Key | Out-Null
}

function Show-PersonDetails($p) {
    $script:CurrentPersonInfo = $p
    $e = $script:People[$script:CurrentPersonKey]; if ($e -and $e.PersonId -le 0) { $e.PersonId = [int]$p.Id }
    if ($p.Name) { $ui.txtPersonName.Text = $p.Name }
    $big = Join-Path $DataDir "Cache\people-large\$($p.Id).jpg"
    if (Test-Path -LiteralPath $big) { $bi = [Windows.Media.ImageSource](Get-Bitmap $big 320); if ($bi) { $ui.imgPerson.Source = $bi } }
    $meta = @()
    if ($p.Birthday) {
        $b = "Born $(Format-Date $p.Birthday)"
        if (-not $p.Deathday) { $age = Format-Age $p.Birthday ''; if ($null -ne $age) { $b += " (age $age)" } }
        $meta += $b
    }
    if ($p.Deathday) { $d = "Died $(Format-Date $p.Deathday)"; $age = Format-Age $p.Birthday $p.Deathday; if ($p.Birthday -and $null -ne $age) { $d += " (aged $age)" }; $meta += $d }
    $ui.txtPersonMeta.Text = $(if ($meta) { $meta -join "  $DOT  " } else { 'No birth date on TVmaze' })
    $m2 = @(); if ($p.Country) { $m2 += $p.Country }; if ($p.Gender) { $m2 += $p.Gender }
    $aka = @($p.AlsoKnownAs | Where-Object { $_ })
    $sl = @()
    if ($e -and $e.Shows.Count -gt 1) { $sl += "In $($e.Shows.Count) of your shows" }
    if ($aka.Count) { $sl += "Also known as $($aka -join ', ')" }
    $ui.txtPersonSummary.Text = $sl -join "`n"
    if ("$($p.Bio)".Trim()) {
        $ui.txtPersonBio.Text = "$($p.Bio)".Trim()
        $ui.bdPersonBio.Visibility = 'Visible'
        $ui.svPersonBio.MaxHeight = 96; $ui.svPersonBio.VerticalScrollBarVisibility = 'Disabled'; $ui.btnPersonBioMore.Content = 'Show more'
        $ui.btnPersonBioMore.Visibility = $(if ($ui.txtPersonBio.Text.Length -gt 330) { 'Visible' } else { 'Collapsed' })
    } else { $ui.bdPersonBio.Visibility = 'Collapsed' }
    $credits = @($p.Credits | Where-Object { $_ })
    $m2 += "$($credits.Count) TV credit$(if ($credits.Count -ne 1) { 's' }) on TVmaze"
    $ui.txtPersonMeta2.Text = $m2 -join "  $DOT  "
    $ui.btnPersonTvmaze.Tag = "$($p.Url)"
    $libIds = @{}; foreach ($mm in $script:MatchMap.Values) { if ($mm.Id -gt 0) { $libIds[[int]$mm.Id] = $true } }
    $other = @($credits | Where-Object { -not $libIds.ContainsKey([int]$_.ShowId) } | ForEach-Object {
        [pscustomobject]@{ Show = $_.Show; Character = $_.Character; Years = $(if ($_.Years) { $_.Years } else { $_.Year }); Network = $_.Network; Url = $_.Url } })
    $ui.dgCredits.ItemsSource = $other
    $ui.txtOtherHead.Text = $(if ($other.Count) { "Other TV  ($($other.Count))" } else { 'Other TV  (nothing else listed)' })
}

# ---------- missing ----------
function Update-MissingGrid {
    $flt = $ui.txtMissFilter.Text.Trim().ToLowerInvariant()
    $rows = @($script:MissingRows | Where-Object { -not $flt -or $_.Show.ToLowerInvariant() -like "*$flt*" })
    $ui.dgMissing.ItemsSource = $rows
    $showsN = @($rows | Select-Object -ExpandProperty Folder -Unique).Count
    $ui.txtMissSummary.Text = "$($rows.Count) missing episode(s) across $showsN show(s)"
}
function Start-MissingCheck {
    $TVT.Settings.MissOwned = [bool]$ui.chkMissOwned.IsChecked
    $TVT.Settings.MissSpecials = [bool]$ui.chkMissSpecials.IsChecked
    $TVT.Settings.MissContinuing = [bool]$ui.chkMissContinuing.IsChecked
    Save-Settings
    $unmatched = @($script:Lib.Values | Where-Object { (Get-ShowInfoId $_) -le 0 }).Count
    Start-Work 'Checking for missing episodes' {
        param($lib, $mm, $owned, $specials, $cont, $ignore)
        Get-MissingEpisodes $lib $mm -Specials:$specials -OwnedSeasonsOnly:$owned -ContinuingOnly:$cont -IgnoreShows $ignore
    } @($script:Lib, $script:MatchMap, $TVT.Settings.MissOwned, $TVT.Settings.MissSpecials, $TVT.Settings.MissContinuing, @($TVT.Settings.IgnoreMissing)) {
        param($res, $err, $unmatched)
        if ($err) { Set-Status "Missing check: $err" }
        $script:MissingRows = @($res | Where-Object { $_ } | Sort-Object Show, S, E)
        $script:MissingChecked = $true
        Update-MissingGrid
        $script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
        if ($unmatched -gt 0) { Set-Status "Missing check done. $unmatched show(s) aren't matched yet and were skipped." } else { Set-Status 'Missing check done.' }
    } 'info' $unmatched | Out-Null
}

# ---------- filenames ----------
$script:NameRows = @()
function Update-NamesGrid {
    $rows = @($script:NameRows | Where-Object { -not ($ui.chkNamesHideFormat.IsChecked -and $_.Issue -eq 'Formatting differs') })
    $ui.dgNames.ItemsSource = $rows
    $canFix = @($rows | Where-Object { $_.Proposed }).Count
    $ui.txtNamesSummary.Text = "$($rows.Count) file(s) flagged, $canFix can be renamed automatically"
}
function Start-NamesCheck {
    Start-Work 'Checking file names' {
        param($lib, $mm, $titles)
        Get-FilenameIssues $lib $mm -CheckTitles:$titles
    } @($script:Lib, $script:MatchMap, [bool]$ui.chkNamesTitles.IsChecked) {
        param($res, $err)
        if ($err) { Set-Status "Name check: $err" }
        $script:NameRows = @($res | Where-Object { $_ })
        Update-NamesGrid
        Set-Status 'Name check done.'
    } 'info' | Out-Null
}

# ---------- duplicates ----------
function Update-DupesPage {
    $d = @(Get-Duplicates $script:Lib)
    $ui.dgDupes.ItemsSource = $d
    $eps = @($d | ForEach-Object { "$($_.Show)|$($_.Ep)" } | Sort-Object -Unique).Count
    $ui.txtDupes.Text = "$eps episode(s) have more than one file. Biggest copy first. Resolution is read from the video files."
    $ui.dgQuality.ItemsSource = @(Get-QualitySummary $script:Lib)
}


