# ---------- state ----------
$script:Lib = [ordered]@{}
$script:MatchMap = Import-Matches
$script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
$script:CurrentShow = $null
$script:CurrentInfo = $null
$script:MissingRows = @()
$script:MissingChecked = $false
$script:LastRenameLog = $null
$script:People = @{}
$script:CastStale = @()
$script:CastPhotosAsked = @{}
$script:CalOffset = 0
$script:CalRows = @()
$script:CalLoaded = $false
$script:CalRefreshedThisRun = $false
$script:CalDirty = $false
$script:SkipCastRefresh = $false
$script:CurrentPersonInfo = $null
$script:CurrentPersonKey = $null
$script:PersonReturn = $null
$script:Dismissed = @{}
$script:BackdropAsked = @{}
$script:ThumbAsked = @{}
$script:ThumbUpgraded = @{}
foreach ($kv in (Read-TsvMap (Join-Path $DataDir 'new-dismissed.tsv')).GetEnumerator()) { $script:Dismissed[$kv.Key] = $true }
$script:BitmapCache = @{}
$script:AfterLoad = $null

function Get-ShowIndex($show) {
    $m = $script:MatchMap[$show.Folder]
    if ($m -and $m.Id -gt 0) { return $script:Index[[int]$m.Id] }
    return $null
}
function Get-ShowInfoId($show) { $m = $script:MatchMap[$show.Folder]; if ($m) { return [int]$m.Id }; return 0 }
function Get-NewCutoff { $d = [int]$TVT.Settings.NewDays; if ($d -lt 1) { $d = 14 }; return (Get-Date).ToUniversalTime().AddDays(-$d).Ticks }
function Test-NewKey($show, [string]$k, [int64]$cutoff) {
    $f = $show.EpKeys[$k]; if (-not $f) { return $false }
    if ($f.Added -lt $cutoff) { return $false }
    return -not $script:Dismissed.ContainsKey("$($show.Folder)|$k")
}
function Get-ShowCounts($show, [int64]$cutoff) {
    $new = 0
    foreach ($k in $show.EpKeys.Keys) { if (Test-NewKey $show $k $cutoff) { $new++ } }
    return @{ New = $new }
}
function Save-Dismissed { Write-TsvLines (Join-Path $DataDir 'new-dismissed.tsv') @($script:Dismissed.Keys | ForEach-Object { "$_`t1" }) }

# ---------- library view ----------
$ui.cmbLibFilter.ItemsSource = @('All shows', 'Continuing', 'Ended', 'Has new episodes', 'Airing in the next 7 days', 'Needs a match check', 'Waiting for episodes')
$ui.cmbLibSort.ItemsSource = @('Name', 'Recently added', 'Most episodes', 'Biggest', 'Next airing', 'Most new episodes')
$ui.cmbLibFilter.SelectedIndex = $(if ([int]$TVT.Settings.LibFilter -le 6) { [int]$TVT.Settings.LibFilter } else { 0 })
$ui.cmbLibSort.SelectedIndex = [int]$TVT.Settings.LibSort

# Badges keep the bright Test Card colours (with dark text) in both looks
$BadgeYellow = (New-Object Windows.Media.BrushConverter).ConvertFromString('#F4C542')
$BadgeCyan = (New-Object Windows.Media.BrushConverter).ConvertFromString('#35C2D6')
$BadgeRed = (New-Object Windows.Media.BrushConverter).ConvertFromString('#E5566B')
$BadgeGreen = (New-Object Windows.Media.BrushConverter).ConvertFromString('#5CC98A')
$script:Transparent = [Windows.Media.Brushes]::Transparent
$script:MarkDarkFg = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(16, 19, 24))
$script:MarkDarkFg.Freeze()

$script:SeasonCache = @{}
function Get-LatestSeasonState($show) {
    # Is every aired episode of the newest aired season on disk? Cached until the show info or the files change.
    $id = Get-ShowInfoId $show
    if ($id -le 0) { return $null }
    $p = Get-SeriesCachePath $id
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    $today = Get-Today
    $key = "$((Get-Item -LiteralPath $p).LastWriteTimeUtc.Ticks)|$($show.EpisodeCount)|$($show.NewestTicks)|$today"
    $c = $script:SeasonCache[$show.Folder]
    if ($c -and $c.Key -eq $key) { return $c }
    $info = Get-SeriesInfo $id -CacheOnly
    $aired = @{}; $have = @{}
    if ($info -and $info.Episodes) {
        foreach ($e in $info.Episodes) {
            if (-not $e -or [int]$e.S -le 0 -or -not $e.Aired -or "$($e.Aired)" -gt $today) { continue }
            $sn = [int]$e.S
            $aired[$sn] = [int]$aired[$sn] + 1
            if ($show.EpKeys.ContainsKey("$($e.S)|$($e.E)")) { $have[$sn] = [int]$have[$sn] + 1 }
        }
    }
    $latest = 0; foreach ($k in $aired.Keys) { if ($k -gt $latest) { $latest = $k } }
    $c = @{ Key = $key; Latest = $latest; Aired = [int]$aired[$latest]; Have = [int]$have[$latest]; Done = ($latest -gt 0 -and [int]$have[$latest] -eq [int]$aired[$latest]); Seasons = $aired; HaveBy = $have }
    $script:SeasonCache[$show.Folder] = $c
    return $c
}
function Update-LibraryView {
    $search = $ui.txtSearch.Text.Trim().ToLowerInvariant()
    $filter = $ui.cmbLibFilter.SelectedIndex
    $today = Get-Today
    $week = (Get-Date).AddDays(7).ToString('yyyy-MM-dd')
    $cutoff = Get-NewCutoff
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($show in $script:Lib.Values) {
        $idx = Get-ShowIndex $show
        if ($search) {
            $hay = $show.Folder
            if ($idx) { $hay += " $($idx.Name) $($idx.Network) $($idx.Genres) $($idx.Status) $($idx.Year)" }
            if ($hay.ToLowerInvariant() -notlike "*$search*") { continue }
        }
        $m = $script:MatchMap[$show.Folder]
        $counts = Get-ShowCounts $show $cutoff
        $status = ''; if ($idx) { $status = $idx.Status }
        $nextDate = ''; if ($idx -and $idx.Next) { $nextDate = $idx.Next.Split('|')[0] }
        $keep = $true
        if ($filter -eq 1) { $keep = $status -match 'Continuing|Upcoming' }
        elseif ($filter -eq 2) { $keep = $status -match 'Ended' }
        elseif ($filter -eq 3) { $keep = ($counts.New -gt 0) }
        elseif ($filter -eq 4) { $keep = [bool]($nextDate -and $nextDate -le $week) }
        elseif ($filter -eq 5) { $keep = (-not $m -or $m.Id -le 0 -or $m.How -eq 'guess') }
        elseif ($filter -eq 6) { $keep = ($show.EpisodeCount -eq 0) }
        if (-not $keep) { continue }
        $ss = $null; if ($show.EpisodeCount -gt 0) { $ss = Get-LatestSeasonState $show }
        $seasonCount = @($show.Seasons | Where-Object { $_ -gt 0 }).Count
        $sub = "$seasonCount season$(if ($seasonCount -ne 1) {'s'}) $DOT $($show.EpisodeCount) eps"
        if ($show.EpisodeCount -eq 0) {
            $sub = 'Waiting for episodes'
            if ($status -match 'Ended') { $sub = 'Ended - nothing on disk' }
            elseif ($nextDate) {
                $verb = $(if ($status -match 'Upcoming|Development') { 'Starts' } else { 'Back' })
                $sub = $(if ($nextDate -eq $today) { "$verb today" } else { "$verb $(Format-Date $nextDate)" })
            }
        } elseif ($seasonCount -eq 0) { $sub = "Specials $DOT $($show.EpisodeCount) eps" }
        $badge = ''; $badgeBrush = $BadgeYellow
        if ($counts.New -gt 0) { $badge = "$($counts.New) NEW"; $badgeBrush = $BadgeGreen }
        elseif (-not $m -or $m.Id -le 0) { $badge = 'NO MATCH'; $badgeBrush = $BadgeRed }
        elseif ($m.How -eq 'guess') { $badge = 'CHECK MATCH'; $badgeBrush = $BadgeRed }
        elseif ($nextDate -and $nextDate -le $week) { if ($nextDate -eq $today) { $badge = 'NEW TODAY' } else { $badge = 'NEW ' + ([datetime]::ParseExact($nextDate, 'yyyy-MM-dd', $null)).ToString('ddd').ToUpper() } }
        elseif ($status -match 'Ended') { $badge = 'ENDED'; $badgeBrush = $BadgeCyan }
        $tip = $show.Folder
        if ($idx) { $tip += "`n$($idx.Network) $DOT $($idx.Status)" }
        if ($counts.New -gt 0) { $tip += "`n$($counts.New) new episode(s)" }
        $tip += "`n" + (Format-Size $show.Size)
        $items.Add([pscustomobject]@{
            Folder = $show.Folder; Title = $show.Folder; Sub = $sub; Tip = $tip
            Poster = $null; PosterPath = (Get-ShowPosterPath $show)
            Badge = $badge; BadgeBrush = [Windows.Media.Brush]$badgeBrush; BadgeVis = $(if ($badge) { 'Visible' } else { 'Collapsed' })
            SortName = $show.Name; Newest = $show.NewestTicks; NewCount = $counts.New; Eps = $show.EpisodeCount; Size = $show.Size; Next = $(if ($nextDate) { $nextDate } else { '9999' })
            Channel = $(if ($idx) { $idx.Network } else { '' }); Status = $status; SeasonsN = $seasonCount; SizeText = (Format-Size $show.Size)
            Quality = (Get-ShowQuality $show); NewText = $(if ($counts.New) { "$($counts.New)" } else { '' })
            NewestText = $(if ($show.NewestTicks -gt 0) { ([datetime]::new($show.NewestTicks, [DateTimeKind]::Utc)).ToLocalTime().ToString('d MMM yyyy') } else { '' })
            NextText = $(if ($nextDate) { Format-Date $nextDate } else { '' })
            DoneVis = $(if ($ss -and $ss.Done) { 'Visible' } else { 'Collapsed' })
            DoneTip = $(if ($ss -and $ss.Done) { "Season $($ss.Latest) complete - all $($ss.Aired) aired episodes on disk" } else { '' })
            DoneText = $(if ($ss -and $ss.Latest -gt 0) { if ($ss.Done) { "S$($ss.Latest) complete" } else { "S$($ss.Latest) $($ss.Have)/$($ss.Aired)" } } else { '' })
        })
    }
    switch ($ui.cmbLibSort.SelectedIndex) {
        1 { $sorted = $items | Sort-Object Newest -Descending }
        2 { $sorted = $items | Sort-Object Eps -Descending }
        3 { $sorted = $items | Sort-Object Size -Descending }
        4 { $sorted = $items | Sort-Object Next, SortName }
        5 { $sorted = $items | Sort-Object @{ Expression = 'NewCount'; Descending = $true }, @{ Expression = 'Newest'; Descending = $true } }
        default { $sorted = $items | Sort-Object { ($_.SortName -replace '^(?i)the\s+', '') } }
    }
    $sorted = @($sorted)
    foreach ($it in $sorted) {
        if (-not $it.PosterPath) { continue }
        if (-not $script:BitmapCache.ContainsKey($it.PosterPath)) { $script:BitmapCache[$it.PosterPath] = [Windows.Media.ImageSource](Get-Bitmap $it.PosterPath 220) }
        $it.Poster = $script:BitmapCache[$it.PosterPath]
    }
    $ui.icShows.ItemsSource = $sorted
    if ($ui.dgLibList.Visibility -eq 'Visible') { $ui.dgLibList.ItemsSource = $sorted; if ($script:LibSortKey) { Set-LibListSort $script:LibSortKey $script:LibSortDesc } }
    $ui.txtLibCount.Text = "$($sorted.Count) of $($script:Lib.Count) shows"
    Update-HeadStats
    if ($script:Lib.Count -eq 0) { $ui.spEmpty.Visibility = 'Visible' } else { $ui.spEmpty.Visibility = 'Collapsed' }
}

# ---------- loading, scanning, matching ----------
function Start-LoadLibrary([switch]$ThenMatch) {
    $ok = Start-Work 'Loading library' { $lib = Import-Library; [pscustomobject]@{ Lib = $lib } } @() {
        param($res, $err)
        if ($err) { Set-Status "Couldn't load the library: $err"; return }
        $script:Lib = $null
        if ($res -and $res.Count -gt 0) { $script:Lib = $res[0].Lib }
        if ($null -eq $script:Lib) { $script:Lib = [ordered]@{} }
        Update-LibraryView
        Update-NewTabHeader
        $script:CalDirty = $true
        Start-MediaProbe
        if ($ui.tabMain.SelectedItem -eq $ui.tNew) { Update-NewPage }
        if ($script:CurrentShow -and $script:Lib.Contains($script:CurrentShow.Folder)) { Open-Show $script:CurrentShow.Folder -Keep } elseif ($script:CurrentShow) { Close-Show }
        Set-Status "Library loaded: $($script:Lib.Count) shows."
        try { Update-SinceCard } catch { Set-Status "Library loaded: $($script:Lib.Count) shows. (Couldn't build the 'since last time' card: $($_.Exception.Message))" }
        if ($script:AfterLoad) { $a = $script:AfterLoad; $script:AfterLoad = $null; & $a }
    }
    if ($ok -and $ThenMatch) { $script:AfterLoad = { Start-MatchJob } }
}
function Start-Scan {
    $roots = @($TVT.Settings.Roots)
    if (-not $roots) { Show-Msg 'Add your TV folder in Settings first.'; return }
    Start-Work 'Scanning TV folders' { param($r) Invoke-LibraryScan $r } @(, $roots) {
        param($res, $err)
        if ($err) { Show-Msg "Scan problem:`n$err" 'TV Toolkit' 'Warning' }
        Start-LoadLibrary -ThenMatch
    } 'scan' | Out-Null
}

function Start-MatchJob([switch]$RefreshAll) {
    $shows = @($script:Lib.Values | ForEach-Object { [pscustomobject]@{ Folder = $_.Folder; Name = $_.Name; Year = $_.Year; NfoTvdb = $_.NfoTvdb; Path = $_.Path; LocalPoster = $_.LocalPoster } })
    $existing = @{}; foreach ($kv in $script:MatchMap.GetEnumerator()) { $existing[$kv.Key] = $kv.Value }
    Start-Work 'Matching shows with TVmaze' {
        param($shows, $existing, $refreshAll)
        $new = @{}; $failed = @()
        $i = 0
        foreach ($s in $shows) {
            $i++
            Set-Progress ("TVmaze: {0} ({1}/{2})" -f $s.Name, $i, $shows.Count) ($i / [math]::Max(1, $shows.Count) * 100)
            $m = $existing[$s.Folder]
            if (-not $m -or $m.Id -le 0) {
                $threw = $false
                try { $m = Find-ShowMatch $s } catch { $threw = $true; $failed += "$($s.Folder): $($_.Exception.Message)"; $m = $null }
                if ($m) { $new[$s.Folder] = $m } elseif (-not $threw) { $failed += "$($s.Folder): TVmaze found nothing for '$($s.Name)'" }
            }
            if ($m -and $m.Id -gt 0) {
                try { Get-SeriesInfo $m.Id -Force:$refreshAll | Out-Null } catch { Write-Verbose $_.Exception.Message }
            }
            # Copy a local poster (e.g. from Kodi) into the cache if TVmaze had none
            $cacheP = $(if ($m -and $m.Id -gt 0) { Get-PosterCachePath $m.Id } else { '' })
            if ((-not $cacheP -or -not (Test-Path -LiteralPath $cacheP)) -and $s.LocalPoster) {
                $md5 = [Security.Cryptography.MD5]::Create()
                $hn = (($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($s.Folder)) | ForEach-Object { $_.ToString('x2') }) -join '')
                $lp = Join-Path $TVT.DataDir ("Cache\posters\local-$hn.jpg")
                if (-not (Test-Path -LiteralPath $lp)) { try { Copy-Item -LiteralPath (Join-Path $s.Path $s.LocalPoster) -Destination $lp -Force } catch { Write-Verbose $_.Exception.Message } }
            }
        }
        Set-Progress ("TVmaze: matched {0} new show(s)" -f $new.Count) 100
        [pscustomobject]@{ New = $new; Failed = $failed }
    } @($shows, $existing, [bool]$RefreshAll) {
        param($res, $err)
        if ($err) { Set-Status "TVmaze: $err"; Show-Msg "Couldn't get show info from TVmaze:`n`n$err" 'TV Toolkit' 'Warning' }
        if ($res -and $res[0]) {
            foreach ($kv in $res[0].New.GetEnumerator()) { $script:MatchMap[$kv.Key] = $kv.Value }
            Save-Matches $script:MatchMap
            $guesses = @($res[0].New.Values | Where-Object { $_.How -eq 'guess' }).Count
            $failed = @($res[0].Failed)
            if ($guesses -gt 0) { Set-Status "TVmaze done. $guesses show(s) were a best guess - use the 'Needs a match check' filter to check them." }
            if ($failed.Count -gt 0) {
                Set-Status "TVmaze: matched $($res[0].New.Count), couldn't match $($failed.Count). Details in Logs\tvinfo.log in the data folder (Utilities > Open data folder)"
                if ($res[0].New.Count -eq 0) {
                    Show-Msg ("TVmaze didn't match any shows. First problems:`n`n" + (($failed | Select-Object -First 4) -join "`n`n") + "`n`nFull details are in:`n" + (Join-Path $DataDir 'Logs\tvinfo.log')) 'TV Toolkit' 'Warning'
                }
            }
        }
        $script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
        $script:BitmapCache = @{}
        Update-LibraryView
        if ($script:CurrentShow) { Open-Show $script:CurrentShow.Folder -Keep }
    } 'info' | Out-Null
}

# ---------- show detail ----------
function Close-Show { $script:CurrentShow = $null; $script:CurrentInfo = $null; $ui.bdDetail.Visibility = 'Collapsed' }

function Open-Show([string]$Folder, [switch]$Keep) {
    if (-not $script:Lib.Contains($Folder)) { return }
    $show = $script:Lib[$Folder]
    $prevSeason = $null
    if ($Keep -and $ui.lbSeasons.SelectedItem) { $prevSeason = $ui.lbSeasons.SelectedItem.S }
    $script:CurrentShow = $show
    $ui.bdDetail.Visibility = 'Visible'
    $id = Get-ShowInfoId $show
    $info = $null
    if ($id -gt 0) { $info = Get-SeriesInfo $id -CacheOnly }
    $script:CurrentInfo = $info
    $ui.txtDetailTitle.Text = $show.Folder
    $ui.imgDetail.Source = Get-Bitmap (Get-ShowPosterPath $show) 240
    $ui.imgBackdrop.Source = $null
    if ($id -gt 0) {
        $bd = Join-Path $DataDir "Cache\backdrops\$id.jpg"
        if (Test-Path -LiteralPath $bd) { $ui.imgBackdrop.Source = Get-CachedBitmap $bd 900 }
        elseif (-not $script:BackdropAsked.ContainsKey($id) -and -not (Test-Path -LiteralPath (Join-Path $DataDir "Cache\backdrops\$id.none"))) {
            $script:BackdropAsked[$id] = $true
            Start-Work 'Fetching backdrop' { param($id) Get-ShowBackdrop $id } @($id) {
                param($res, $err, $ctx)
                if ($script:CurrentShow -and $script:CurrentShow.Folder -eq $ctx.Folder -and $res -and "$($res[0])") { $ui.imgBackdrop.Source = Get-CachedBitmap "$($res[0])" 900 }
            } '' @{ Folder = $show.Folder } | Out-Null
        }
    }
    $meta = @()
    if ($info) {
        if ($info.Year) { $meta += $info.Year }
        if ($info.Network) { $meta += $info.Network }
        if ($info.Status) { $meta += $info.Status }
        if ($info.Genres) { $meta += (@($info.Genres) -join ', ') }
    }
    $meta += (Format-Size $show.Size)
    $ui.txtDetailMeta.Text = ($meta -join "  $DOT  ")
    $ui.txtDetailOverview.Text = $(if ($info) { $info.Overview } elseif ($id -le 0) { 'Not matched yet. Use Fix match... to choose the right show.' } else { 'Fetching show info...' })
    $nextText = ''
    if ($info) {
        $today = Get-Today
        $n = @($info.Episodes | Where-Object { $_.Aired -and "$($_.Aired)" -ge $today } | Select-Object -First 1)
        if ($n) { $nextText = "Next: $(Format-Ep $n[0].S $n[0].E) '$($n[0].Title)' on $(Format-Date $n[0].Aired)" }
    }
    $ui.txtDetailNext.Text = $nextText
    $mm = $script:MatchMap[$show.Folder]
    $ui.btnShowConfirm.Visibility = $(if ($mm -and $mm.How -eq 'guess') { 'Visible' } else { 'Collapsed' })

    # Cast
    $cast = @()
    if ($info -and $info.Cast) {
        foreach ($c in @($info.Cast | Select-Object -First 20)) {
            $pp = Get-PersonPhotoPath $c.Image
            $tip = "$($c.Name)"; if ($c.Role) { $tip += " as $($c.Role)" }; $tip += "`nClick for more about them"
            $cast += [pscustomobject]@{ Key = (Get-PersonKey $c); Name = $c.Name; Role = $c.Role; Tip = $tip; Initials = (Get-Initials $c.Name); Photo = [Windows.Media.ImageSource](Get-Bitmap $pp 128); Url = $c.Image; PhotoPath = $pp }
        }
    }
    $ui.icCast.ItemsSource = $cast
    if ($cast.Count -gt 0) { $ui.txtCastHead.Visibility = 'Visible'; $ui.svCast.Visibility = 'Visible' } else { $ui.txtCastHead.Visibility = 'Collapsed'; $ui.svCast.Visibility = 'Collapsed' }
    $needPhotos = @($cast | Where-Object { $_.Url -and -not (Test-Path -LiteralPath $_.PhotoPath) } | ForEach-Object { , @($_.Url, $_.PhotoPath) })
    if ($needPhotos.Count -gt 0 -and -not $Keep) {
        Start-Work 'Fetching cast photos' { param($list) foreach ($p in $list) { Save-WebFile $p[0] $p[1] | Out-Null } } @(, $needPhotos) {
            param($res, $err, $ctx)
            if ($script:CurrentShow -and $script:CurrentShow.Folder -eq $ctx) { Open-Show $ctx -Keep }
        } '' $Folder | Out-Null
    }

    # Seasons
    $cutoff = Get-NewCutoff
    $seasons = @{}
    foreach ($s in $show.Seasons) { $seasons[[int]$s] = $true }
    if ($info) { foreach ($e in @($info.Episodes)) { $seasons[[int]$e.S] = $true } }
    $chips = foreach ($s in ($seasons.Keys | Sort-Object { if ($_ -eq 0) { 9999 } else { $_ } })) {
        $have = @($show.EpKeys.Keys | Where-Object { $_.StartsWith("$s|") }).Count
        $total = 0; if ($info) { $total = @($info.Episodes | Where-Object { $_.S -eq $s -and $_.Aired -and "$($_.Aired)" -le (Get-Today) }).Count }
        $label = $(if ($s -eq 0) { 'Specials' } else { "Season $s" })
        if ($total -gt 0) {
            $haveAired = 0; foreach ($e in $info.Episodes) { if ($e.S -eq $s -and $e.Aired -and "$($e.Aired)" -le (Get-Today) -and $show.EpKeys.ContainsKey("$($e.S)|$($e.E)")) { $haveAired++ } }
            if ($haveAired -eq $total) { $label = "$([char]0x2713) $label" }
            $label += "  $have/$total"
        } elseif ($have -gt 0) { $label += "  $have" }
        $nNew = @($show.EpKeys.Keys | Where-Object { $_.StartsWith("$s|") -and (Test-NewKey $show $_ $cutoff) }).Count
        if ($nNew -gt 0) { $label += "  $DOT  $nNew new" }
        [pscustomobject]@{ S = [int]$s; Label = $label }
    }
    $chips = @($chips)
    $ui.lbSeasons.ItemsSource = $chips
    $pick = $null
    if ($null -ne $prevSeason) { $pick = $chips | Where-Object { $_.S -eq $prevSeason } | Select-Object -First 1 }
    if (-not $pick) { $pick = $chips | Where-Object { $show.Seasons -contains $_.S -and $_.S -gt 0 } | Select-Object -Last 1 }
    if (-not $pick -and $chips.Count) { $pick = $chips[0] }
    $ui.lbSeasons.SelectedItem = $pick
    Update-EpisodeList

    if ($id -gt 0 -and -not $info -and -not $Keep -and -not $script:BusyGroups['info']) {
        Start-Work 'Fetching show info' { param($id) Get-SeriesInfo $id | Out-Null } @($id) {
            param($res, $err, $ctx)
            $script:Index = Import-SeriesIndex; $script:PeopleDirty = $true
            $script:BitmapCache = @{}
            if ($script:CurrentShow -and $script:CurrentShow.Folder -eq $ctx) { Open-Show $ctx -Keep }
            Update-LibraryView
            if ($err) { Set-Status "Show info: $err" }
        } 'info' $Folder | Out-Null
    }
}

function Get-ThumbPath([string]$url) { if (-not $url) { return '' }; return (Join-Path $DataDir ("Cache\epthumbs\" + (Get-HashName $url) + '.jpg')) }
function Test-InfoHasImg($info) {
    # Show info saved before 1.8.0 has no episode pictures
    if (-not $info -or -not $info.Episodes) { return $true }
    foreach ($e in $info.Episodes) { if ($e) { return ($e.PSObject.Properties.Name -contains 'Img') } }
    return $true
}
function Request-EpisodeThumbs($rows, $info, [scriptblock]$Then) {
    # Old show info has no episode pictures - fetch it again once, then download any missing stills in the background
    if ($info -and -not (Test-InfoHasImg $info)) {
        $iid = [int]$info.Id
        if (-not $script:ThumbUpgraded.ContainsKey($iid) -and -not $script:BusyGroups['info']) {
            $script:ThumbUpgraded[$iid] = $true
            $al = New-Object object[] 1; $al[0] = $iid
            Start-Work 'Getting episode pictures' { param($id) Get-SeriesInfo $id -Force | Out-Null } $al {
                param($res, $err, $ctx)
                if ($script:CurrentShow -and (Get-ShowInfoId $script:CurrentShow) -eq $ctx) { Open-Show $script:CurrentShow.Folder -Keep }
            } 'info' $iid | Out-Null
        }
        return
    }
    $need = New-Object System.Collections.Generic.List[string]
    foreach ($r in $rows) {
        if (-not $r.ThumbUrl) { continue }
        $p = Get-ThumbPath $r.ThumbUrl
        if ($script:ThumbAsked.ContainsKey($p) -or (Test-Path -LiteralPath $p)) { continue }
        $script:ThumbAsked[$p] = $true
        $need.Add($r.ThumbUrl); $need.Add($p)
    }
    if ($need.Count -eq 0) { return }
    $al = New-Object object[] 1; $al[0] = $need.ToArray()
    Start-Work "Fetching $($need.Count / 2) episode picture(s)" { param($list) for ($i = 0; $i -lt $list.Count; $i += 2) { Save-WebFile $list[$i] $list[$i + 1] | Out-Null } } $al {
        param($res, $err, $then)
        if ($then) { & $then }
    } '' $Then | Out-Null
}
function Update-EpisodeList {
    $show = $script:CurrentShow; if (-not $show) { return }
    $info = $script:CurrentInfo
    $sel = $ui.lbSeasons.SelectedItem
    if (-not $sel) { $ui.dgEpisodes.ItemsSource = @(); return }
    $season = [int]$sel.S
    $today = Get-Today
    $cutoff = Get-NewCutoff
    $mk = {
        param($k)
        if (Test-NewKey $show $k $cutoff) { return @{ Mark = 'NEW'; MarkFg = $script:MarkDarkFg; MarkBg = $BadgeGreen; IsNew = $true } }
        return @{ Mark = ''; MarkFg = $script:Transparent; MarkBg = $script:Transparent; IsNew = $false }
    }
    $rows = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    if ($info) {
        foreach ($e in @($info.Episodes | Where-Object { $_.S -eq $season })) {
            $k = "$($e.S)|$($e.E)"; $seen[$k] = $true
            $f = $show.EpKeys[$k]
            $state = $(if ($f) { 'On disk' } elseif (-not $e.Aired -or "$($e.Aired)" -gt $today) { 'Upcoming' } else { 'Missing' })
            $mm = & $mk $k
            $tu = "$($e.Img)"; $tp = Get-ThumbPath $tu
            $rows.Add([pscustomobject]@{ ThumbUrl = $tu; Thumb = [Windows.Media.ImageSource](Get-CachedBitmap $tp 176); S = [int]$e.S; E = [int]$e.E; Ep = (Format-Ep $e.S $e.E); Title = $e.Title; Aired = $(if ($e.Aired) { Format-Date "$($e.Aired)" } else { '' })
                State = $(if ($mm.IsNew) { 'New' } else { $state }); Res = $(if ($f -and $f.Res -ne '?') { $f.Res } else { '' }); SizeText = $(if ($f) { Format-Size $f.Size } else { '' }); Path = $(if ($f) { $f.Path } else { '' }); Overview = $e.Overview
                Mark = $mm.Mark; MarkFg = [Windows.Media.Brush]$mm.MarkFg; MarkBg = [Windows.Media.Brush]$mm.MarkBg; IsNew = [bool]$mm.IsNew })
        }
    }
    foreach ($k in $show.EpKeys.Keys) {
        if ($seen[$k]) { continue }
        $p = $k.Split('|'); if ([int]$p[0] -ne $season) { continue }
        $f = $show.EpKeys[$k]
        $mm = & $mk $k
        $rows.Add([pscustomobject]@{ ThumbUrl = ''; Thumb = $null; S = [int]$p[0]; E = [int]$p[1]; Ep = (Format-Ep ([int]$p[0]) ([int]$p[1])); Title = $f.TitlePart; Aired = ''
            State = $(if ($mm.IsNew) { 'New' } elseif ($info) { 'Extra' } else { 'On disk' }); Res = $(if ($f.Res -ne '?') { $f.Res } else { '' }); SizeText = (Format-Size $f.Size); Path = $f.Path; Overview = $(if ($info) { 'This file is not in the TVmaze episode list for this season.' } else { '' })
            Mark = $mm.Mark; MarkFg = [Windows.Media.Brush]$mm.MarkFg; MarkBg = [Windows.Media.Brush]$mm.MarkBg; IsNew = [bool]$mm.IsNew })
    }
    $ui.dgEpisodes.ItemsSource = @($rows | Sort-Object E)
    $ui.txtEpOverview.Text = ''
    Request-EpisodeThumbs $rows $info { if ($script:CurrentShow) { Update-EpisodeList } }
}

function Start-EpisodeFile([string]$path) {
    # Opens the episode in whatever player Windows uses for that file type
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { Show-Msg "Can't find the file:`n$path" 'TV Toolkit' 'Warning'; return }
    try { Start-Process -FilePath $path } catch { Show-Msg "Couldn't start a player:`n$($_.Exception.Message)" 'TV Toolkit' 'Warning'; return }
}
function Update-ShowViews {
    if ($script:CurrentShow) { Open-Show $script:CurrentShow.Folder -Keep }
    Update-LibraryView
    if ($ui.tabMain.SelectedItem -eq $ui.tNew) { Update-NewPage } else { Update-NewTabHeader }
}

