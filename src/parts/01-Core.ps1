$CoreScript = {
# ===================== TV Toolkit core (shared by UI and background workers) =====================
# Everything in here must run without WPF so it can be loaded into background runspaces.

$script:VideoExt = @('.mkv','.mp4','.avi','.m4v','.ts','.wmv','.mov','.mpg','.mpeg','.webm','.divx','.flv','.m2ts')
$script:SkipDirs = @('#recycle','@eadir','$recycle.bin','system volume information','.trash','.ds_store','#snapshot','@recycle')
# Extras folders inside a show (theme music, trailers, featurettes...) - not episodes
$script:ExtrasDirs = @('backdrops','extras','extra','featurettes','behind the scenes','deleted scenes','interviews','scenes','shorts','trailers','other','others','samples','sample','theme-music','themes')
# Sent with every web request, so TVmaze can see who is calling
$script:UserAgent = 'TV Toolkit (PowerShell; +https://github.com/jason4bury/TV-Toolkit)'
# Kodi-style artwork that sits next to an episode as "<episode>-thumb.jpg" and so on
$script:SidecarSuffixes = @('-thumb', '-poster', '-fanart', '-banner', '-landscape', '-clearart', '-clearlogo', '-discart', '-logo')

function Initialize-Net {
    # TLS 1.2 (TVmaze needs it; Windows PowerShell 5.1 may not turn it on by itself). TLS 1.0/1.1 are left off.
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { Write-Verbose $_.Exception.Message }
}

function Test-SidecarName([string]$FileName, [string]$Base) {
    # True when $FileName belongs with the episode file whose name (without extension) is $Base:
    # subtitles, .nfo, "-thumb.jpg" artwork and so on. Another video file with the same base name
    # is a separate copy of the episode, not a sidecar, so it doesn't count.
    if (-not $FileName.StartsWith($Base, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $rest = $FileName.Substring($Base.Length)
    if (-not $rest) { return $false }
    if ($rest.StartsWith('.')) { return ($script:VideoExt -notcontains [IO.Path]::GetExtension($FileName).ToLowerInvariant()) }
    foreach ($s in $script:SidecarSuffixes) { if ($rest.StartsWith("$s.", [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}

function Set-Progress([string]$Text, [double]$Pct = -1) {
    if ($TVT -and $TVT.Sync) { $TVT.Sync.Status = $Text; $TVT.Sync.Pct = $Pct }
}

# ---------- small file helpers ----------
function Read-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { return ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { Write-InfoLog "Couldn't read $($Path): $($_.Exception.Message)"; return $null }
}
function Write-JsonFile([string]$Path, $Object) {
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, ($Object | ConvertTo-Json -Depth 12), (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}
function Read-TsvMap([string]$Path) {
    # key<TAB>rest  ->  hashtable key => string[] (remaining columns)
    $map = @{}
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in [IO.File]::ReadAllLines($Path, [Text.Encoding]::UTF8)) {
            if (-not $line) { continue }
            $p = $line.Split("`t")
            $map[$p[0]] = $p
        }
    }
    return $map
}
function Write-TsvLines([string]$Path, [string[]]$Lines) {
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllLines($tmp, $Lines, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}
function ConvertTo-TsvField([string]$s) { if ($null -eq $s) { return '' } return ($s -replace "[`t`r`n]", ' ') }

# ---------- text helpers ----------
function Get-NormKey([string]$s) {
    if (-not $s) { return '' }
    $t = $s.ToLowerInvariant()
    $t = $t -replace '\(\d{4}\)', ''
    $t = $t -replace '&', 'and'
    $t = $t -replace '[''`\u2019]', ''
    $t = $t -replace '[^a-z0-9]', ''
    return $t
}
function Get-NameAndYear([string]$folder) {
    $m = [regex]::Match($folder, '^(?<n>.*?)\s*\((?<y>\d{4})\)\s*$')
    if ($m.Success) { return @($m.Groups['n'].Value.Trim(), [int]$m.Groups['y'].Value) }
    return @($folder.Trim(), 0)
}
function Get-SafeFileName([string]$s) {
    if ($null -eq $s) { return '' }
    $t = $s -replace '[\\/\*]', '-'
    $t = $t -replace '[:"<>\|\?]', ''
    $t = $t -replace '\s{2,}', ' '
    return $t.Trim().TrimEnd('.')
}
function Format-Ep([int]$s, [int]$e) { return ('{0}x{1:D2}' -f $s, $e) }
function Format-Size([double]$bytes) {
    if ($bytes -ge 1TB) { return ('{0:N2} TB' -f ($bytes / 1TB)) }
    if ($bytes -ge 1GB) { return ('{0:N2} GB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N0} MB' -f ($bytes / 1MB)) }
    if ($bytes -gt 0)   { return ('{0:N0} KB' -f ($bytes / 1KB)) }
    return ''
}
function Get-ResolutionTag([string]$name) {
    $n = $name.ToLowerInvariant()
    if ($n -match '2160p|\b4k\b|uhd') { return '2160p' }
    if ($n -match '1080[pi]') { return '1080p' }
    if ($n -match '720p') { return '720p' }
    if ($n -match '576[pi]|480p|\bsdtv\b|\bdvdrip\b|\bxvid\b|\bdvd\b') { return 'SD' }
    return '?'
}

# ---------- filename parsing ----------
function Get-SeasonFromFolder([string]$name) {
    if ($name -match '^(?i)specials?$') { return 0 }
    $m = [regex]::Match($name, '^(?i)(?:s|season|series)\s*0*(\d{1,3})$')
    if ($m.Success) { return [int]$m.Groups[1].Value }
    return $null
}
function ConvertFrom-EpisodeName([string]$baseName) {
    # Returns @{ S; Eps (int[]); Show; Title } or $null
    $m = [regex]::Match($baseName, '(?i)(?<![0-9a-z])(\d{1,3})x(\d{2,4})((?:(?:-|x|-\d{1,3}x)\d{2,4})*)(?![0-9])')
    $style = 'x'
    if (-not $m.Success) {
        $m = [regex]::Match($baseName, '(?i)(?<![a-z0-9])s(\d{1,3})[ ._-]?e(\d{2,4})((?:-?e\d{2,4}|-\d{2,4})*)(?![0-9])')
        $style = 'se'
    }
    if (-not $m.Success) {
        # "Show - Special 13 - Title" (usually in S00 / Specials) -> season 0
        $sp = [regex]::Match($baseName, '(?i)(?<![a-z0-9])special\s*0*(\d{1,3})(?![0-9])')
        if ($sp.Success) {
            return [pscustomobject]@{ S = 0; Eps = [int[]]@([int]$sp.Groups[1].Value); Show = $baseName.Substring(0, $sp.Index).Trim(' ', '-', '.', '_'); Title = $baseName.Substring($sp.Index + $sp.Length).Trim(' ', '-', '.', '_') }
        }
        return $null
    }
    $s = [int]$m.Groups[1].Value
    $eps = New-Object System.Collections.Generic.List[int]
    $eps.Add([int]$m.Groups[2].Value)
    $more = $m.Groups[3].Value
    if ($more) {
        if ($style -eq 'x') { $rx = '(?:-|x)(?:\d{1,3}x)?(\d{2,4})' } else { $rx = '(?i)-?e?(\d{2,4})' }
        foreach ($mm in [regex]::Matches($more, $rx)) { $v = [int]$mm.Groups[1].Value; if (-not $eps.Contains($v)) { $eps.Add($v) } }
        # A range like 01-03 means 01,02,03
        if ($eps.Count -eq 2 -and ($eps[1] - $eps[0]) -gt 1 -and ($eps[1] - $eps[0]) -lt 10) {
            $a = $eps[0]; $b = $eps[1]; $eps.Clear(); for ($i = $a; $i -le $b; $i++) { $eps.Add($i) }
        }
    }
    $show = $baseName.Substring(0, $m.Index).Trim(' ', '-', '.', '_')
    $title = $baseName.Substring($m.Index + $m.Length).Trim(' ', '-', '.', '_')
    if ($style -eq 'se' -or ($title -match '\.' -and $title -notmatch ' ')) {
        $title = ($title -replace '[\._]', ' ').Trim()
        $q = [regex]::Match($title, '(?i)\b(\d{3,4}[pi]|hdtv|pdtv|sdtv|web|webdl|web-dl|webrip|bluray|blu-ray|bdrip|brrip|dvdrip|x26[45]|h ?26[45]|hevc|xvid|proper|repack|internal|amzn|nf|iplayer|aac|ac3|dd5)\b')
        if ($q.Success) { $title = $title.Substring(0, $q.Index).Trim(' ', '-') }
        if ($show -match '\.' -and $show -notmatch ' ') { $show = ($show -replace '[\._]', ' ').Trim() }
    }
    return [pscustomobject]@{ S = $s; Eps = [int[]]$eps.ToArray(); Show = $show; Title = $title }
}

# ---------- library scan ----------
function Get-FilesSafe([string]$dir, [System.Collections.Generic.List[IO.FileInfo]]$into) {
    try {
        $di = New-Object IO.DirectoryInfo($dir)
        foreach ($f in $di.GetFiles()) { $into.Add($f) }
        foreach ($d in $di.GetDirectories()) {
            $ln = $d.Name.ToLowerInvariant()
            if ($script:SkipDirs -contains $ln -or $script:ExtrasDirs -contains $ln -or $d.Name.StartsWith('.')) { continue }
            Get-FilesSafe $d.FullName $into
        }
    } catch { Write-Verbose $_.Exception.Message }
}
function Get-NfoTvdbId([string]$showPath) {
    $nfo = Join-Path $showPath 'tvshow.nfo'
    if (-not (Test-Path -LiteralPath $nfo)) { return 0 }
    try {
        $txt = [IO.File]::ReadAllText($nfo)
        $m = [regex]::Match($txt, '(?is)<uniqueid[^>]*type="tvdb"[^>]*>\s*(\d+)\s*<')
        if ($m.Success) { return [int]$m.Groups[1].Value }
        $m = [regex]::Match($txt, '(?is)<tvdbid>\s*(\d+)\s*<')
        if ($m.Success) { return [int]$m.Groups[1].Value }
        $m = [regex]::Match($txt, '(?is)<id>\s*(\d+)\s*</id>')
        if ($m.Success) { return [int]$m.Groups[1].Value }
        $m = [regex]::Match($txt, 'thetvdb\.com/\?tab=series&(?:amp;)?id=(\d+)')
        if ($m.Success) { return [int]$m.Groups[1].Value }
    } catch { Write-Verbose $_.Exception.Message }
    return 0
}

function Invoke-LibraryScan([string[]]$Roots) {
    # Writes library.tsv : ShowFolder  Root  RelPath  Size  Ticks
    # and shows.tsv      : ShowFolder  Root  NfoTvdb  LocalPoster  DirTicks
    $files = New-Object System.Collections.Generic.List[string]
    $shows = New-Object System.Collections.Generic.List[string]
    $hold = ''
    if ($TVT.Settings.HoldFolder) { $hold = (Split-Path -Leaf $TVT.Settings.HoldFolder).ToLowerInvariant() }
    $list = New-Object System.Collections.Generic.List[object]
    $unreachable = New-Object System.Collections.Generic.List[string]
    foreach ($root in $Roots) {
        if (-not $root) { continue }
        if (-not (Test-Path -LiteralPath $root)) { $unreachable.Add($root); continue }
        try { foreach ($d in (New-Object IO.DirectoryInfo($root)).GetDirectories()) { $list.Add(@($root, $d)) } } catch { $unreachable.Add($root) }
    }
    # A NAS that's switched off or a drive that isn't mapped would otherwise look like an empty
    # library and wipe the last scan. Keep the last scan instead and say what couldn't be reached.
    if ($unreachable.Count -gt 0) {
        throw ("Can't reach {0}. The last scan has been kept. Check the drive or NAS is on, or change your TV folders in Settings." -f ($unreachable -join ', '))
    }
    $i = 0
    foreach ($pair in $list) {
        $i++
        $root = $pair[0]; $d = $pair[1]
        $lname = $d.Name.ToLowerInvariant()
        if ($script:SkipDirs -contains $lname -or $d.Name.StartsWith('.') -or ($hold -and $lname -eq $hold)) { continue }
        Set-Progress ("Scanning {0} ({1} of {2})" -f $d.Name, $i, $list.Count) ($i / [math]::Max(1, $list.Count) * 100)
        $fl = New-Object System.Collections.Generic.List[IO.FileInfo]
        Get-FilesSafe $d.FullName $fl
        $poster = ''
        foreach ($p in 'poster.jpg','folder.jpg','show.jpg','poster.png','folder.png') {
            if (Test-Path -LiteralPath (Join-Path $d.FullName $p)) { $poster = $p; break }
        }
        $nfo = Get-NfoTvdbId $d.FullName
        $shows.Add(($d.Name + "`t" + $root + "`t" + $nfo + "`t" + $poster + "`t" + $d.LastWriteTimeUtc.Ticks))
        $prefix = $d.FullName.Length + 1
        foreach ($f in $fl) {
            if ($script:VideoExt -notcontains $f.Extension.ToLowerInvariant()) { continue }
            if ($f.Name -match '(?i)(^|[ ._-])sample([ ._-]|$)') { continue }
            if ($f.BaseName -match '(?i)^(theme|backdrop|trailer)\d*$' -or $f.BaseName -match '(?i)-(trailer|featurette|behindthescenes|deleted|interview|scene|short|other)$') { continue }
            $rel = $f.FullName.Substring($prefix)
            $files.Add(($d.Name + "`t" + $root + "`t" + $rel + "`t" + $f.Length + "`t" + $f.LastWriteTimeUtc.Ticks + "`t" + $f.CreationTimeUtc.Ticks))
        }
    }
    Write-TsvLines (Join-Path $TVT.DataDir 'library.tsv') $files.ToArray()
    Write-TsvLines (Join-Path $TVT.DataDir 'shows.tsv') $shows.ToArray()
    Set-Progress ("Scan finished: {0} shows, {1} video files" -f $shows.Count, $files.Count) 100
    return $shows.Count
}

# ---------- real video details (resolution / length) ----------
function Get-MediaCachePath { return (Join-Path $TVT.DataDir 'mediainfo.tsv') }
function Import-MediaInfo { return (Read-TsvMap (Get-MediaCachePath)) }   # path -> [path, size, ticks, width, height, seconds, source]
function Get-VideoClass([int]$w, [int]$h) {
    if ($w -le 0 -and $h -le 0) { return '?' }
    if ($w -ge 3000 -or $h -ge 1800) { return '2160p' }
    if ($w -ge 1800 -or $h -ge 1000) { return '1080p' }
    if ($w -ge 1200 -or $h -ge 700) { return '720p' }
    return 'SD'
}
function Find-FFprobe {
    $c = Get-Command ffprobe.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    foreach ($p in @("$env:LOCALAPPDATA\Microsoft\WinGet\Links\ffprobe.exe", "$env:ProgramFiles\ffmpeg\bin\ffprobe.exe", 'C:\ffmpeg\bin\ffprobe.exe', "$env:USERPROFILE\scoop\shims\ffprobe.exe", "$env:ProgramData\chocolatey\bin\ffprobe.exe")) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    $wg = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path -LiteralPath $wg) {
        $hit = Get-ChildItem -LiteralPath $wg -Filter 'ffprobe.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return $null
}
function Invoke-MediaProbe($items, [switch]$All) {
    # items: arrays of @(path, size, ticks). Reads width/height/length via Windows' property system, then ffprobe as a fallback.
    $cache = Import-MediaInfo
    $todo = @($items | Where-Object { $All -or -not $cache.ContainsKey($_[0]) -or [int64]$cache[$_[0]][1] -ne [int64]$_[1] })
    $ff = Find-FFprobe
    $shell = $null; try { $shell = New-Object -ComObject Shell.Application } catch { Write-Verbose $_.Exception.Message }
    $ok = 0; $viaFf = 0; $failed = 0; $i = 0
    $byDir = $todo | Group-Object { [IO.Path]::GetDirectoryName($_[0]) }
    foreach ($g in $byDir) {
        $ns = $null; if ($shell) { try { $ns = $shell.Namespace($g.Name) } catch { Write-Verbose $_.Exception.Message } }
        foreach ($it in $g.Group) {
            $i++
            Set-Progress ("Reading video details {0}/{1}" -f $i, $todo.Count) ($i / [math]::Max(1, $todo.Count) * 100)
            $w = 0; $h = 0; $sec = 0; $src = ''
            if ($ns) {
                try {
                    $fi = $ns.ParseName([IO.Path]::GetFileName($it[0]))
                    if ($fi) {
                        $w = [int]("0" + $fi.ExtendedProperty('System.Video.FrameWidth'))
                        $h = [int]("0" + $fi.ExtendedProperty('System.Video.FrameHeight'))
                        $d = $fi.ExtendedProperty('System.Media.Duration'); if ($d) { $sec = [int]([double]$d / 10000000) }
                        if ($w -gt 0) { $src = 'windows' }
                    }
                } catch { Write-Verbose $_.Exception.Message }
            }
            if ($w -le 0 -and $ff) {
                try {
                    $out = & $ff -v error -select_streams v:0 -show_entries stream=width,height:format=duration -of default=noprint_wrappers=1 -- "$($it[0])" 2>$null
                    foreach ($line in @($out)) {
                        if ($line -match '^width=(\d+)') { $w = [int]$Matches[1] }
                        elseif ($line -match '^height=(\d+)') { $h = [int]$Matches[1] }
                        elseif ($line -match '^duration=([\d\.]+)') { $sec = [int][double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture) }
                    }
                    if ($w -gt 0) { $src = 'ffprobe'; $viaFf++ }
                } catch { Write-Verbose $_.Exception.Message }
            }
            if ($w -gt 0) { $ok++ } else { $failed++ }
            $cache[$it[0]] = @($it[0], "$($it[1])", "$($it[2])", "$w", "$h", "$sec", $src)
        }
    }
    if ($shell) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) } catch { Write-Verbose $_.Exception.Message } }
    if ($todo.Count -gt 0) { Write-TsvLines (Get-MediaCachePath) @($cache.Values | ForEach-Object { $_ -join "`t" }) }
    Set-Progress ("Video details: {0} read, {1} couldn't be read" -f $ok, $failed) 100
    return [pscustomobject]@{ Checked = $todo.Count; Ok = $ok; ViaFfprobe = $viaFf; Failed = $failed; FFprobe = [bool]$ff }
}

function Import-Library {
    # Builds the in-memory library from the TSV files. Returns hashtable folder => show object.
    $lib = [ordered]@{}
    $media = Import-MediaInfo
    $showsPath = Join-Path $TVT.DataDir 'shows.tsv'
    $libPath = Join-Path $TVT.DataDir 'library.tsv'
    if (Test-Path -LiteralPath $showsPath) {
        foreach ($line in [IO.File]::ReadAllLines($showsPath, [Text.Encoding]::UTF8)) {
            if (-not $line) { continue }
            $p = $line.Split("`t")
            $ny = Get-NameAndYear $p[0]
            $lib[$p[0]] = [pscustomobject]@{
                Folder = $p[0]; Root = $p[1]; Path = [IO.Path]::Combine($p[1], $p[0]); Name = $ny[0]; Year = $ny[1]
                NfoTvdb = [int]$p[2]; LocalPoster = $p[3]; DirTicks = [int64]$p[4]
                Files = New-Object System.Collections.Generic.List[object]
                EpKeys = @{}; Seasons = @(); EpisodeCount = 0; Size = [int64]0; NewestTicks = [int64]0
            }
        }
    }
    if (Test-Path -LiteralPath $libPath) {
        foreach ($line in [IO.File]::ReadAllLines($libPath, [Text.Encoding]::UTF8)) {
            if (-not $line) { continue }
            $p = $line.Split("`t")
            $show = $lib[$p[0]]
            if (-not $show) { continue }
            $rel = $p[2]
            $name = [IO.Path]::GetFileName($rel)
            $base = [IO.Path]::GetFileNameWithoutExtension($rel)
            $parent = [IO.Path]::GetDirectoryName($rel)
            $folderSeason = $null
            if ($parent) { $folderSeason = Get-SeasonFromFolder ([IO.Path]::GetFileName($parent)) }
            $parsed = ConvertFrom-EpisodeName $base
            $f = [pscustomobject]@{
                Path = [IO.Path]::Combine($show.Path, $rel); Rel = $rel; Name = $name; Base = $base; Ext = [IO.Path]::GetExtension($rel)
                Size = [int64]$p[3]; Ticks = [int64]$p[4]; FolderSeason = $folderSeason
                Added = $(if ($p.Count -gt 5 -and [int64]$p[5] -gt [int64]$p[4]) { [int64]$p[5] } else { [int64]$p[4] })
                S = $(if ($parsed) { $parsed.S } else { $null }); Eps = $(if ($parsed) { $parsed.Eps } else { @() })
                ShowPart = $(if ($parsed) { $parsed.Show } else { '' }); TitlePart = $(if ($parsed) { $parsed.Title } else { '' })
                Res = (Get-ResolutionTag $name); ResSource = 'name'; Width = 0; Height = 0; Seconds = 0
            }
            $mi = $media[$f.Path]
            if ($mi -and [int64]$mi[1] -eq $f.Size) {
                $f.Width = [int]$mi[3]; $f.Height = [int]$mi[4]; $f.Seconds = [int]$mi[5]
                if ($f.Width -gt 0) { $f.Res = Get-VideoClass $f.Width $f.Height; $f.ResSource = 'file' }
            }
            $show.Files.Add($f)
            $show.Size += $f.Size
            if ($f.Added -gt $show.NewestTicks) { $show.NewestTicks = $f.Added }
            if ($parsed) { foreach ($e in $parsed.Eps) { $show.EpKeys["$($parsed.S)|$e"] = $f } }
        }
    }
    foreach ($show in $lib.Values) {
        $show.EpisodeCount = $show.EpKeys.Count
        $show.Seasons = @($show.EpKeys.Keys | ForEach-Object { [int]($_.Split('|')[0]) } | Sort-Object -Unique)
    }
    return $lib
}

# ---------- matches ----------
function Import-Matches { $h = @{}; foreach ($kv in (Read-TsvMap (Join-Path $TVT.DataDir 'matches.tsv')).GetEnumerator()) { $v = $kv.Value; if ($v.Count -lt 4) { continue }; $h[$kv.Key] = [pscustomobject]@{ Id = [int]$v[1]; How = $v[2]; Tvdb = [int]("0" + $v[3]) } }; return $h }
function Save-Matches($map) {
    $lines = foreach ($kv in $map.GetEnumerator()) { "$($kv.Key)`t$($kv.Value.Id)`t$($kv.Value.How)`t$([int]$kv.Value.Tvdb)" }
    Write-TsvLines (Join-Path $TVT.DataDir 'matches.tsv') @($lines)
}

# ---------- TV information: TVmaze (free, no key) ----------
function Write-InfoLog([string]$Line) {
    try {
        $p = Join-Path $TVT.DataDir 'Logs\tvinfo.log'
        $dir = Split-Path -Parent $p
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if ((Test-Path -LiteralPath $p) -and (Get-Item -LiteralPath $p).Length -gt 2MB) { Move-Item -LiteralPath $p -Destination "$p.old" -Force }
        [IO.File]::AppendAllText($p, ("[{0}] {1}`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Line))
    } catch { Write-Verbose $_.Exception.Message }
}
function Get-HttpErrorText($err) {
    $code = ''; $body = ''
    try { $code = [int]$err.Exception.Response.StatusCode } catch { Write-Verbose $_.Exception.Message }
    try { if ($err.ErrorDetails -and $err.ErrorDetails.Message) { $body = $err.ErrorDetails.Message } } catch { Write-Verbose $_.Exception.Message }
    if (-not $body) {
        try {
            $st = $err.Exception.Response.GetResponseStream()
            if ($st) { $rd = New-Object IO.StreamReader($st); $body = $rd.ReadToEnd() }
        } catch { Write-Verbose $_.Exception.Message }
    }
    $msg = $err.Exception.Message
    if ($body) { $b = ($body -replace '\s+', ' '); if ($b.Length -gt 300) { $b = $b.Substring(0, 300) + '...' }; $msg += " | $b" }
    if ($code) { return "HTTP $code - $msg" }
    return $msg
}
$script:MazeLast = [datetime]::MinValue
function Invoke-Maze([string]$PathAndQuery) {
    Initialize-Net
    for ($try = 1; $try -le 4; $try++) {
        $wait = 520 - ((Get-Date) - $script:MazeLast).TotalMilliseconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
        $script:MazeLast = Get-Date
        try { return Invoke-RestMethod -Uri ("https://api.tvmaze.com/" + $PathAndQuery) -UserAgent $script:UserAgent -TimeoutSec 40 }
        catch {
            $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { Write-Verbose $_.Exception.Message }
            if ($code -eq 404) { return $null }
            if ($code -eq 429 -and $try -lt 4) { Write-InfoLog "TVmaze busy (429) on $PathAndQuery - waiting"; Start-Sleep -Seconds (5 * $try); continue }
            Write-InfoLog ("GET {0} FAILED: {1}" -f $PathAndQuery, (Get-HttpErrorText $_))
            throw
        }
    }
}
function ConvertFrom-Html([string]$s) {
    if (-not $s) { return '' }
    $t = $s -replace '<br\s*/?>', "`n" -replace '</p>\s*<p>', "`n`n" -replace '<[^>]+>', ''
    return ([System.Net.WebUtility]::HtmlDecode($t)).Trim()
}
function ConvertTo-StatusText([string]$s) {
    switch -regex ($s) { '^Running$' { 'Continuing'; break } '^To Be Determined$' { 'Continuing'; break } '^In Development$' { 'Upcoming'; break } default { $s } }
}
function ConvertFrom-MazeShow($sh) {
    $y = ''; if ("$($sh.premiered)" -match '^(\d{4})') { $y = $Matches[1] }
    $net = ''; if ($sh.network) { $net = "$($sh.network.name)" } elseif ($sh.webChannel) { $net = "$($sh.webChannel.name)" }
    $tvdb = 0; try { if ($sh.externals.thetvdb) { $tvdb = [int]$sh.externals.thetvdb } } catch { Write-Verbose $_.Exception.Message }
    $img = ''; if ($sh.image) { $img = "$($sh.image.medium)"; if (-not $img) { $img = "$($sh.image.original)" } }
    return [pscustomobject]@{ Id = [int]$sh.id; Tvdb = $tvdb; Name = "$($sh.name)"; Year = $y; Network = $net; Status = (ConvertTo-StatusText "$($sh.status)"); Overview = (ConvertFrom-Html "$($sh.summary)"); Image = $img }
}
function Get-PersonWebExtras([string]$Url) {
    # TVmaze's API has no biography, so read it (and 'Also known as') from the person's page on tvmaze.com
    $out = [pscustomobject]@{ Bio = ''; Aka = @() }
    if ($Url -notmatch '^https://www\.tvmaze\.com/people/\d+') { return $out }
    try {
        $wait = 520 - ((Get-Date) - $script:MazeLast).TotalMilliseconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
        $script:MazeLast = Get-Date
        Initialize-Net
        $html = (Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 40 -UserAgent $script:UserAgent).Content
        $m = [regex]::Match($html, '(?is)<section[^>]*id="general-information".*?<article[^>]*>(.*?)</article>')
        if ($m.Success) {
            $t = $m.Groups[1].Value -replace '(?i)</p>\s*<p[^>]*>', "`n`n" -replace '(?i)<br\s*/?>', "`n" -replace '<[^>]+>', ''
            $t = [System.Net.WebUtility]::HtmlDecode($t)
            $t = ($t -replace "[ \t\u00A0]+", ' ' -replace "\s*\n\s*\n\s*", "`n`n").Trim()
            $out.Bio = $t
        }
        $k = [regex]::Match($html, '(?is)Also known as\s*</strong>\s*<ul>(.*?)</ul>')
        if ($k.Success) {
            $out.Aka = @([regex]::Matches($k.Groups[1].Value, '(?is)<li[^>]*>(.*?)</li>') | ForEach-Object { [System.Net.WebUtility]::HtmlDecode(($_.Groups[1].Value -replace '<[^>]+>', '')).Trim() } | Where-Object { $_ })
        }
    } catch { Write-InfoLog "Bio page $Url FAILED: $($_.Exception.Message)" }
    return $out
}

function Get-PersonFull([int]$Id, [string]$Name, [switch]$Force) {
    if ($Id -le 0 -and $Name) {
        $r = @((Invoke-Maze ("search/people?q=" + [uri]::EscapeDataString($Name))) | ForEach-Object { $_ })
        $hit = @($r | Where-Object { $_ -and "$($_.person.name)" -eq $Name } | Select-Object -First 1)
        if (-not $hit) { $hit = @($r | Where-Object { $_ } | Select-Object -First 1) }
        if ($hit) { $Id = [int]$hit[0].person.id }
    }
    if ($Id -le 0) { throw "TVmaze has nobody called '$Name'" }
    $path = Join-Path $TVT.DataDir "Cache\people-info\$Id.json"
    $cached = Read-JsonFile $path
    if ($cached -and -not $Force -and ($cached.PSObject.Properties.Name -contains 'Bio')) {
        $age = 999; try { $age = ((Get-Date) - [datetime]::Parse($cached.Fetched)).TotalDays } catch { Write-Verbose $_.Exception.Message }
        if ($age -lt 30) { return $cached }
    }
    try {
        $p = Invoke-Maze "people/$Id"
        if (-not $p) { throw "TVmaze has no person with id $Id" }
        $cr = @((Invoke-Maze "people/$Id/castcredits?embed%5B%5D=show&embed%5B%5D=character") | ForEach-Object { $_ })
    } catch { if ($cached) { return $cached }; throw }
    $byShow = [ordered]@{}
    foreach ($x in $cr) {
        if (-not $x -or -not $x._embedded -or -not $x._embedded.show) { continue }
        $sh = $x._embedded.show
        $ch = ''; if ($x._embedded.character) { $ch = "$($x._embedded.character.name)" }
        if ($x.voice) { $ch = "$ch (voice)".Trim() }
        $k = "$($sh.id)"
        if ($byShow.Contains($k)) { if ($ch -and $byShow[$k].Character -notlike "*$ch*") { $byShow[$k].Character += " / $ch" }; continue }
        $y = ''; if ("$($sh.premiered)" -match '^(\d{4})') { $y = $Matches[1] }
        $ye = ''; if ("$($sh.ended)" -match '^(\d{4})') { $ye = $Matches[1] }
        $years = $y; if ($ye -and $ye -ne $y) { $years = "$y-$ye" } elseif (-not $ye -and $y -and "$($sh.status)" -eq 'Running') { $years = "$y-" }
        $net = ''; if ($sh.network) { $net = "$($sh.network.name)" } elseif ($sh.webChannel) { $net = "$($sh.webChannel.name)" }
        $byShow[$k] = [ordered]@{ ShowId = [int]$sh.id; Show = "$($sh.name)"; Character = $ch; Year = $y; Years = $years; Network = $net; Status = (ConvertTo-StatusText "$($sh.status)"); Url = "$($sh.url)" }
    }
    $img = ''; if ($p.image) { $img = "$($p.image.original)"; if (-not $img) { $img = "$($p.image.medium)" } }
    $country = ''; if ($p.country) { $country = "$($p.country.name)" }
    $web = Get-PersonWebExtras "$($p.url)"
    $info = [ordered]@{ Id = $Id; Name = "$($p.name)"; Birthday = "$($p.birthday)"; Deathday = "$($p.deathday)"; Gender = "$($p.gender)"; Country = $country
        Image = $img; Url = "$($p.url)"; Bio = $web.Bio; AlsoKnownAs = @($web.Aka); Credits = @($byShow.Values | Sort-Object { $_.Year } -Descending); Fetched = (Get-Date).ToString('o') }
    Write-JsonFile $path $info
    $big = Join-Path $TVT.DataDir "Cache\people-large\$Id.jpg"
    if ($img -and -not (Test-Path -LiteralPath $big)) { Save-WebFile $img $big | Out-Null }
    return (Read-JsonFile $path)
}

function Get-ShowBackdrop([int]$Id) {
    # Downloads the show's wide background picture from TVmaze. Returns the cached path, or '' if there isn't one.
    $dir = Join-Path $TVT.DataDir 'Cache\backdrops'
    $path = Join-Path $dir "$Id.jpg"; $none = Join-Path $dir "$Id.none"
    if (Test-Path -LiteralPath $path) { return $path }
    if (Test-Path -LiteralPath $none) { return '' }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $imgs = @((Invoke-Maze "shows/$Id/images") | ForEach-Object { $_ } | Where-Object { $_ -and "$($_.type)" -eq 'background' })
    $pick = @($imgs | Where-Object { $_.main } | Select-Object -First 1); if (-not $pick) { $pick = @($imgs | Select-Object -First 1) }
    $url = ''
    if ($pick) { $r = $pick[0].resolutions; if ($r.original) { $url = "$($r.original.url)" } elseif ($r.medium) { $url = "$($r.medium.url)" } }
    if ($url -and (Save-WebFile $url $path)) { return $path }
    [IO.File]::WriteAllText($none, '')
    return ''
}

function Search-Shows([string]$Name) {
    $r = @((Invoke-Maze ("search/shows?q=" + [uri]::EscapeDataString($Name))) | ForEach-Object { $_ })
    $out = @(foreach ($it in $r) { if ($it -and $it.show) { ConvertFrom-MazeShow $it.show } })
    if ($out.Count -eq 0) { Write-InfoLog "Search '$Name': 0 results" }
    return $out
}
function Get-MazeShowFull([int]$Id) {
    $r = Invoke-Maze "shows/$($Id)?embed%5B%5D=episodes&embed%5B%5D=cast"
    if (-not $r) { throw "TVmaze has no show with id $Id" }
    $b = ConvertFrom-MazeShow $r
    $s = [ordered]@{ Id = $Id; Tvdb = $b.Tvdb; Name = $b.Name; Year = $b.Year; Overview = $b.Overview; Status = $b.Status; Network = $b.Network
        Genres = @($r.genres); Poster = $b.Image; Cast = @(); Episodes = @(); Fetched = (Get-Date).ToString('o') }
    $s.Cast = @(@($r._embedded.cast) | ForEach-Object { $_ } | Where-Object { $_ } | Select-Object -First 30 | ForEach-Object {
        $img = ''; if ($_.person.image) { $img = "$($_.person.image.medium)" } elseif ($_.character.image) { $img = "$($_.character.image.medium)" }
        $perId = 0; try { $perId = [int]$_.person.id } catch { Write-Verbose $_.Exception.Message }
        [ordered]@{ Name = "$($_.person.name)"; Role = "$($_.character.name)"; Image = $img; PersonId = $perId } })
    $s.Episodes = @($r._embedded.episodes | Where-Object { $_ -and $null -ne $_.number -and $null -ne $_.season } | ForEach-Object {
        $st = ''; if ($_.airstamp -is [datetime]) { $st = $_.airstamp.ToUniversalTime().ToString('o') } elseif ($_.airstamp) { $st = "$($_.airstamp)" }
        $img = ''; if ($_.image) { $img = "$($_.image.medium)" }
        [ordered]@{ S = [int]$_.season; E = [int]$_.number; Title = "$($_.name)"; Aired = "$($_.airdate)"; Stamp = $st; Runtime = "$($_.runtime)"; Img = $img; Overview = (ConvertFrom-Html "$($_.summary)") } } | Sort-Object { $_.S }, { $_.E })
    return [pscustomobject]$s
}

function Get-SeriesCachePath([int]$Id) { return (Join-Path $TVT.DataDir "Cache\series\$Id.json") }
function Get-PosterCachePath([int]$Id) { return (Join-Path $TVT.DataDir "Cache\posters\$Id.jpg") }

function Save-WebFile([string]$Url, [string]$Path) {
    if (-not $Url) { return $false }
    try {
        $dir = Split-Path -Parent $Path
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Initialize-Net
        $wc = New-Object Net.WebClient
        try {
            $wc.Headers['User-Agent'] = $script:UserAgent
            $wc.DownloadFile($Url, "$Path.part")
        } finally { $wc.Dispose() }
        Move-Item -LiteralPath "$Path.part" -Destination $Path -Force
        return $true
    } catch {
        # Don't leave half-downloaded pictures behind
        Remove-Item -LiteralPath "$Path.part" -Force -ErrorAction SilentlyContinue
        return $false
    }
}

function Update-SeriesIndex($info) {
    $path = Join-Path $TVT.DataDir 'series-index.tsv'
    $map = Read-TsvMap $path
    $next = ''
    $today = (Get-Date).ToString('yyyy-MM-dd')
    $airedCount = 0
    foreach ($e in $info.Episodes) {
        if ($e.Aired -and $e.Aired -ge $today -and -not $next) { $next = "$($e.Aired)|$($e.S)|$($e.E)" }
        if ($e.S -gt 0 -and $e.Aired -and $e.Aired -le $today) { $airedCount++ }
    }
    $map["$($info.Id)"] = @("$($info.Id)", (ConvertTo-TsvField $info.Name), (ConvertTo-TsvField $info.Status), $next, (ConvertTo-TsvField $info.Network), "$($info.Year)", (ConvertTo-TsvField (($info.Genres) -join ', ')), "$airedCount", "$($info.Fetched)", "$($info.Tvdb)")
    $lines = foreach ($v in $map.Values) { $v -join "`t" }
    Write-TsvLines $path @($lines)
}
function Import-SeriesIndex {
    $h = @{}
    foreach ($kv in (Read-TsvMap (Join-Path $TVT.DataDir 'series-index.tsv')).GetEnumerator()) {
        $v = $kv.Value
        $h[[int]$kv.Key] = [pscustomobject]@{ Id = [int]$v[0]; Name = $v[1]; Status = $v[2]; Next = $v[3]; Network = $v[4]; Year = $v[5]; Genres = $v[6]; Aired = [int]("0" + $v[7]); Fetched = $v[8]; Tvdb = [int]("0" + $v[9]) }
    }
    return $h
}

function Get-SeriesInfo([int]$Id, [switch]$Force, [switch]$CacheOnly) {
    $path = Get-SeriesCachePath $Id
    $cached = Read-JsonFile $path
    if ($cached -and -not $Force) {
        if ($CacheOnly) { return $cached }
        $days = 3; if ($cached.Status -match 'Ended') { $days = 30 }
        try { $age = ((Get-Date) - [datetime]::Parse($cached.Fetched)).TotalDays } catch { $age = 999 }   # no readable fetch date: treat the cached copy as old and fetch it again
        $maxDays = [int]$TVT.Settings.RefreshDays; if ($maxDays -gt 0 -and $cached.Status -notmatch 'Ended') { $days = $maxDays }
        if ($age -lt $days) { return $cached }
    }
    if ($CacheOnly) { return $null }
    try {
        $info = Get-MazeShowFull $Id
    } catch {
        if ($cached) { return $cached }
        throw
    }
    Write-JsonFile $path $info
    Update-SeriesIndex $info
    $pp = Get-PosterCachePath $Id
    if (-not (Test-Path -LiteralPath $pp) -and $info.Poster) { Save-WebFile $info.Poster $pp | Out-Null }
    return (Read-JsonFile $path)
}

function Find-ShowMatch($show) {
    # Returns @{Id (TVmaze); Tvdb; How} or $null
    if ($show.NfoTvdb -gt 0) {
        $sh = Invoke-Maze "lookup/shows?thetvdb=$($show.NfoTvdb)"
        if ($sh) { return [pscustomobject]@{ Id = [int]$sh.id; Tvdb = [int]$show.NfoTvdb; How = 'nfo' } }
    }
    $results = @(Search-Shows $show.Name)
    if (-not $results) { return $null }
    $key = Get-NormKey $show.Name
    $exact = @($results | Where-Object { (Get-NormKey $_.Name) -eq $key })
    $pick = $null; $how = 'auto'
    if ($show.Year -gt 0) {
        $y = @($exact | Where-Object { $_.Year -eq "$($show.Year)" })
        if (-not $y) { $y = @($results | Where-Object { $_.Year -eq "$($show.Year)" -and (Get-NormKey $_.Name) -like "$key*" }) }
        if ($y) { $pick = $y[0] }
    }
    if (-not $pick -and $exact) {
        # Several shows with the same name and no year on the folder: take TVmaze's best match
        $pick = $exact[0]
    }
    if (-not $pick) { $pick = $results[0]; $how = 'guess' }
    return [pscustomobject]@{ Id = $pick.Id; Tvdb = $pick.Tvdb; How = $how }
}

# ---------- checks ----------
function Get-MissingEpisodes($lib, $MatchMap, [switch]$Specials, [switch]$OwnedSeasonsOnly, [switch]$ContinuingOnly, [string[]]$IgnoreShows) {
    $today = (Get-Date).ToString('yyyy-MM-dd')
    $out = New-Object System.Collections.Generic.List[object]
    $shows = @($lib.Values)
    $i = 0
    foreach ($show in $shows) {
        $i++
        if ($IgnoreShows -contains $show.Folder) { continue }
        $m = $MatchMap[$show.Folder]; if (-not $m -or $m.Id -le 0) { continue }
        Set-Progress ("Checking {0} ({1}/{2})" -f $show.Name, $i, $shows.Count) ($i / $shows.Count * 100)
        try { $info = Get-SeriesInfo $m.Id } catch { continue }   # Invoke-Maze has already written the failure to tvinfo.log; this show is skipped
        if (-not $info) { continue }
        if ($ContinuingOnly -and $info.Status -match 'Ended') { continue }
        foreach ($e in @($info.Episodes)) {
            if ($e.S -eq 0 -and -not $Specials) { continue }
            if (-not $e.Aired -or $e.Aired -gt $today) { continue }
            if ($OwnedSeasonsOnly -and ($show.Seasons -notcontains [int]$e.S)) { continue }
            if (-not $show.EpKeys.ContainsKey("$($e.S)|$($e.E)")) {
                $out.Add([pscustomobject]@{ Show = $show.Name; Folder = $show.Folder; InfoId = $m.Id; S = [int]$e.S; E = [int]$e.E; Ep = (Format-Ep $e.S $e.E); Title = $e.Title; Aired = $e.Aired })
            }
        }
    }
    return $out.ToArray()
}

function Get-FilenameIssues($lib, $MatchMap, [switch]$CheckTitles) {
    $out = New-Object System.Collections.Generic.List[object]
    $shows = @($lib.Values); $i = 0
    foreach ($show in $shows) {
        $i++
        Set-Progress ("Checking names: {0} ({1}/{2})" -f $show.Name, $i, $shows.Count) ($i / $shows.Count * 100)
        $info = $null
        $m = $MatchMap[$show.Folder]
        if ($CheckTitles -and $m -and $m.Id -gt 0) { try { $info = Get-SeriesInfo $m.Id } catch { Write-Verbose $_.Exception.Message } }
        $epTitles = @{}
        if ($info) { foreach ($e in @($info.Episodes)) { $epTitles["$($e.S)|$($e.E)"] = $e.Title } }
        $showKey = Get-NormKey $show.Folder
        $showKey2 = Get-NormKey $show.Name
        foreach ($f in $show.Files) {
            $issues = New-Object System.Collections.Generic.List[string]
            $proposed = ''
            if ($null -eq $f.S) {
                $out.Add([pscustomobject]@{ Show = $show.Name; Issue = "Can't read season/episode"; Current = $f.Rel; Proposed = ''; Path = $f.Path; Folder = $show.Folder })
                continue
            }
            $fsk = Get-NormKey $f.ShowPart
            if ($fsk -ne $showKey -and $fsk -ne $showKey2) { $issues.Add('Show name differs') }
            if ($null -ne $f.FolderSeason -and $f.FolderSeason -ne $f.S) { $issues.Add("In S$('{0:D2}' -f $f.FolderSeason) folder but is season $($f.S)") }
            $epPart = Format-Ep $f.S $f.Eps[0]
            if ($f.Eps.Count -gt 1) { $epPart = $epPart + (($f.Eps | Select-Object -Skip 1 | ForEach-Object { '-{0:D2}' -f $_ }) -join '') }
            $title = $f.TitlePart
            $tv = $null
            if ($f.Eps.Count -eq 1 -and $epTitles.ContainsKey("$($f.S)|$($f.Eps[0])")) { $tv = $epTitles["$($f.S)|$($f.Eps[0])"] }
            if (-not $f.TitlePart) { $issues.Add('No episode title') }
            if ($tv) {
                if ((Get-NormKey $f.TitlePart) -ne (Get-NormKey $tv) -and (Get-NormKey (Get-SafeFileName $tv)) -ne (Get-NormKey $f.TitlePart)) {
                    if ($f.TitlePart) { $issues.Add('Title differs from TVmaze') }
                }
                $title = Get-SafeFileName $tv
            } elseif ($CheckTitles -and $info -and $f.S -gt 0 -and $f.Eps.Count -eq 1 -and -not $epTitles.ContainsKey("$($f.S)|$($f.Eps[0])")) {
                $issues.Add('Episode not listed on TVmaze')
            }
            $expectBase = "$($show.Folder) - $epPart"
            if ($title) { $expectBase += " - $title" }
            if ($f.Base -cne $expectBase -and $issues.Count -eq 0) {
                # Only formatting differences (case, dots, spacing)
                $issues.Add('Formatting differs')
            }
            if ($issues.Count -gt 0) {
                if ($f.Base -cne $expectBase -and $f.Eps.Count -eq 1) { $proposed = $expectBase + $f.Ext }
                $out.Add([pscustomobject]@{ Show = $show.Name; Issue = ($issues -join '; '); Current = $f.Rel; Proposed = $proposed; Path = $f.Path; Folder = $show.Folder })
            }
        }
    }
    return $out.ToArray()
}

function Invoke-RenameEpisode([string]$Path, [string]$NewFileName) {
    # Renames the video and any sidecar files sharing its base name (.srt, .nfo, -thumb.jpg ...). Returns list of "old`tnew".
    $dir = Split-Path -Parent $Path
    $oldBase = [IO.Path]::GetFileNameWithoutExtension($Path)
    $newBase = [IO.Path]::GetFileNameWithoutExtension($NewFileName)
    $done = New-Object System.Collections.Generic.List[string]
    if ($oldBase -ceq $newBase) { return $done }
    $target = Join-Path $dir $NewFileName
    if ((Test-Path -LiteralPath $target) -and ($oldBase -ne $newBase)) { throw "A file called '$NewFileName' already exists." }
    # Work out every rename first and check none of them would overwrite anything, so a clash
    # stops the whole episode before any of its files have been touched.
    $plan = New-Object System.Collections.Generic.List[object]
    foreach ($f in [IO.Directory]::GetFiles($dir)) {
        $n = [IO.Path]::GetFileName($f)
        if ($f -ne $Path -and -not (Test-SidecarName $n $oldBase)) { continue }
        $newName = $newBase + $n.Substring($oldBase.Length)
        if ($n -ine $newName -and (Test-Path -LiteralPath (Join-Path $dir $newName))) { throw "A file called '$newName' already exists." }
        $plan.Add(@($f, (Join-Path $dir $newName), ($n -ieq $newName)))
    }
    foreach ($step in $plan) {
        $f = $step[0]; $newPath = $step[1]
        if ($step[2]) {
            # case-only change: go via a temp name
            $tmp = Join-Path $dir ("~tvt~" + [guid]::NewGuid().ToString('N') + [IO.Path]::GetExtension($f))
            [IO.File]::Move($f, $tmp); [IO.File]::Move($tmp, $newPath)
        } else { [IO.File]::Move($f, $newPath) }
        $done.Add("$f`t$newPath")
    }
    return $done
}

function Get-Duplicates($lib) {
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($show in $lib.Values) {
        $groups = @{}
        foreach ($f in $show.Files) {
            if ($null -eq $f.S) { continue }
            foreach ($e in $f.Eps) { $k = "$($f.S)|$e"; if (-not $groups[$k]) { $groups[$k] = New-Object System.Collections.Generic.List[object] }; $groups[$k].Add($f) }
        }
        foreach ($k in ($groups.Keys | Sort-Object { [int]$_.Split('|')[0] }, { [int]$_.Split('|')[1] })) {
            if ($groups[$k].Count -lt 2) { continue }
            $p = $k.Split('|')
            foreach ($f in ($groups[$k] | Sort-Object Size -Descending)) {
                $out.Add([pscustomobject]@{ Show = $show.Name; Ep = (Format-Ep ([int]$p[0]) ([int]$p[1])); File = $f.Name; SizeText = (Format-Size $f.Size); Size = $f.Size; Res = $f.Res; Folder = (Split-Path -Parent $f.Rel); Path = $f.Path })
            }
        }
    }
    return $out.ToArray()
}

function Get-QualitySummary($lib) {
    $out = foreach ($show in $lib.Values) {
        $c = @{ '2160p' = 0; '1080p' = 0; '720p' = 0; 'SD' = 0; '?' = 0 }
        foreach ($f in $show.Files) { $c[$f.Res]++ }
        [pscustomobject]@{ Show = $show.Name; Files = $show.Files.Count; Episodes = $show.EpisodeCount; SizeText = (Format-Size $show.Size); Size = $show.Size
            UHD = $c['2160p']; FHD = $c['1080p']; HD = $c['720p']; SD = $c['SD']; Unknown = $c['?'] }
    }
    return @($out | Sort-Object Size -Descending)
}

function Get-LocalAirTime($e) {
    # Returns local [datetime] from TVmaze's airstamp, or $null
    $st = $e.Stamp
    if (-not $st) { return $null }
    if ($st -is [datetime]) { return $st.ToLocalTime() }
    try { return ([DateTimeOffset]::Parse("$st", [Globalization.CultureInfo]::InvariantCulture)).LocalDateTime } catch { return $null }   # no usable air time: the episode is shown without one
}
function Get-CalendarEpisodes($lib, $MatchMap, [switch]$Refresh) {
    $from = (Get-Date).Date.AddDays(-42).ToString('yyyy-MM-dd'); $to = (Get-Date).Date.AddDays(91).ToString('yyyy-MM-dd')
    $list = New-Object System.Collections.Generic.List[object]
    $shows = @($lib.Values); $i = 0
    foreach ($show in $shows) {
        $i++
        $m = $MatchMap[$show.Folder]; if (-not $m -or $m.Id -le 0) { continue }
        $info = $null
        try { $info = Get-SeriesInfo $m.Id -CacheOnly } catch { Write-Verbose $_.Exception.Message }
        $ended = ($info -and "$($info.Status)" -match 'Ended')
        if ($Refresh -and -not $ended) {
            Set-Progress ("Airing info: {0} ({1}/{2})" -f $show.Name, $i, $shows.Count) ($i / [math]::Max(1, $shows.Count) * 100)
            $old = $false
            $eps0 = @($info.Episodes | Where-Object { $_ } | Select-Object -First 1)
            if ($info -and $eps0 -and -not ($eps0[0].PSObject.Properties.Name -contains 'Stamp')) { $old = $true }
            try { $info = Get-SeriesInfo $m.Id -Force:$old } catch { Write-Verbose $_.Exception.Message }
        }
        if (-not $info) { continue }
        foreach ($e in @($info.Episodes)) {
            if (-not $e) { continue }
            $lt = Get-LocalAirTime $e
            if ($lt) { $d = $lt.ToString('yyyy-MM-dd'); $t = $lt.ToString('HH:mm') } else { $d = "$($e.Aired)"; $t = '' }
            if (-not $d) { continue }
            if ($d.Length -gt 10) { $d = $d.Substring(0, 10) }
            if ($d -lt $from -or $d -gt $to) { continue }
            $list.Add([pscustomobject]@{ Date = $d; Time = $t; Folder = $show.Folder; Show = $show.Folder; S = [int]$e.S; E = [int]$e.E; Ep = (Format-Ep $e.S $e.E)
                Title = "$($e.Title)"; Network = "$($info.Network)"; Runtime = "$($e.Runtime)"; Have = $show.EpKeys.ContainsKey("$($e.S)|$($e.E)") })
        }
    }
    Set-Progress 'Airing info ready' 100
    return $list.ToArray()
}

# ---------- problem files ----------
$script:JunkExt = @('.txt', '.url', '.lnk', '.exe', '.bat', '.cmd', '.torrent', '.nzb', '.sfv', '.md5', '.sha1', '.par2', '.website', '.htm', '.html', '.ini', '.db')
$script:PartialExt = @('.part', '.tmp', '.!qb', '.!ut', '.crdownload', '.partial', '.download', '.aria2')
$script:SubExt = @('.srt', '.sub', '.idx', '.ass', '.ssa', '.vtt', '.sup')
function Get-ProblemFiles($lib) {
    $media = Import-MediaInfo
    $out = New-Object System.Collections.Generic.List[object]
    $shows = @($lib.Values); $i = 0
    foreach ($show in $shows) {
        $i++
        Set-Progress ("Checking {0} ({1}/{2})" -f $show.Name, $i, $shows.Count) ($i / [math]::Max(1, $shows.Count) * 100)
        if (-not (Test-Path -LiteralPath $show.Path)) { continue }
        $all = New-Object System.Collections.Generic.List[IO.FileInfo]
        Get-FilesSafe $show.Path $all
        $byDir = @{}
        foreach ($f in $all) { $d = $f.DirectoryName; if (-not $byDir[$d]) { $byDir[$d] = New-Object System.Collections.Generic.List[IO.FileInfo] }; $byDir[$d].Add($f) }
        $add = {
            param($type, $file, $detail, $kind, $target)
            $rel = $file
            if ($file.StartsWith($show.Path, [StringComparison]::OrdinalIgnoreCase)) { $rel = $file.Substring($show.Path.Length).TrimStart('\', '/') }
            $out.Add([pscustomobject]@{ Show = $show.Folder; Folder = $show.Folder; Type = $type; File = $(if ($rel) { $rel } else { '(show folder)' }); Detail = $detail; Path = $file; Kind = $kind; Target = $target })
        }
        foreach ($d in $byDir.Keys) {
            $files = $byDir[$d]
            $videoBases = @{}
            foreach ($f in $files) { if ($script:VideoExt -contains $f.Extension.ToLowerInvariant()) { $videoBases[$f.BaseName.ToLowerInvariant()] = $true } }
            $folderName = [IO.Path]::GetFileName($d)
            $inSeason = ($null -ne (Get-SeasonFromFolder $folderName))
            foreach ($f in $files) {
                $ext = $f.Extension.ToLowerInvariant(); $name = $f.Name
                if ($script:VideoExt -contains $ext) {
                    if ($f.Length -lt 300MB -and $name -match '(?i)(^|[ ._-])sample([ ._-]|$)') { & $add 'Sample file' $f.FullName (Format-Size $f.Length) 'file' ''; continue }
                    if ($f.Length -eq 0) { & $add 'Empty file (0 bytes)' $f.FullName '0 KB' 'file' ''; continue }
                    if ($f.Length -lt 5MB) { & $add 'Very small - may be incomplete' $f.FullName (Format-Size $f.Length) 'file' ''; continue }
                    $mi = $media[$f.FullName]
                    if ($mi -and [int64]$mi[1] -eq $f.Length -and [int]$mi[3] -le 0) { & $add "Couldn't read the video - may be damaged or incomplete" $f.FullName (Format-Size $f.Length) 'file' '' }
                    if (-not $inSeason) {
                        $p = ConvertFrom-EpisodeName $f.BaseName
                        $t = ''
                        if ($p) {
                            $t = ('S{0:D2}' -f [int]$p.S)
                            try { foreach ($sd in [IO.Directory]::GetDirectories($show.Path)) { $sn = Get-SeasonFromFolder ([IO.Path]::GetFileName($sd)); if ($null -ne $sn -and [int]$sn -eq [int]$p.S) { $t = [IO.Path]::GetFileName($sd); break } } } catch { Write-Verbose $_.Exception.Message }
                        }
                        & $add 'Not in a season folder' $f.FullName $(if ($t) { "belongs in $t" } else { "season unknown" }) 'file' $t
                    }
                    continue
                }
                if ($script:PartialExt -contains $ext) { & $add 'Unfinished download' $f.FullName (Format-Size $f.Length) 'file' ''; continue }
                if ($script:JunkExt -contains $ext -and $name -ne 'desktop.ini') { & $add 'Junk file' $f.FullName (Format-Size $f.Length) 'file' ''; continue }
                if ($script:SubExt -contains $ext) {
                    $b = $f.BaseName.ToLowerInvariant()
                    $ok = $false
                    foreach ($vb in $videoBases.Keys) { if ($b -eq $vb -or $b.StartsWith("$vb.")) { $ok = $true; break } }
                    if (-not $ok) { & $add 'Subtitle with no matching episode' $f.FullName (Format-Size $f.Length) 'file' '' }
                    continue
                }
                if ($ext -eq '.nfo' -and $name -notin @('tvshow.nfo', 'season.nfo')) {
                    if (-not $videoBases.ContainsKey($f.BaseName.ToLowerInvariant())) { & $add '.nfo with no matching episode' $f.FullName (Format-Size $f.Length) 'file' '' }
                }
            }
        }
        # empty folders
        try {
            foreach ($dir in [IO.Directory]::GetDirectories($show.Path, '*', [IO.SearchOption]::AllDirectories)) {
                $ln = [IO.Path]::GetFileName($dir).ToLowerInvariant()
                if ($script:SkipDirs -contains $ln -or $ln.StartsWith('.') -or $dir -match '\\(@eadir|#recycle)\\') { continue }
                if (@([IO.Directory]::GetFileSystemEntries($dir)).Count -eq 0) { & $add 'Empty folder' $dir '' 'dir' '' }
            }
        } catch { Write-Verbose $_.Exception.Message }
    }
    Set-Progress ("Problem check finished: {0} item(s)" -f $out.Count) 100
    return $out.ToArray()
}

# ---------- utilities ----------
function New-ShowListHtml($lib, $MatchMap, $index, [switch]$Episodes) {
    $sb = New-Object Text.StringBuilder
    $enc = { param($s) [System.Net.WebUtility]::HtmlEncode("$s") }
    [void]$sb.Append('<!doctype html><html><head><meta charset="utf-8"><title>TV Shows</title><style>body{font-family:Segoe UI,Arial,sans-serif;font-size:11pt;margin:24px;color:#111}h1{font-size:20pt;margin:0 0 4px}p.sub{color:#555;margin:0 0 18px}table{border-collapse:collapse;width:100%}th,td{text-align:left;padding:5px 8px;border-bottom:1px solid #ccc;vertical-align:top}th{background:#eee}td.n{text-align:right;white-space:nowrap}.eps{font-size:9pt;color:#444}@media print{body{margin:0}tr{page-break-inside:avoid}}</style></head><body>')
    $total = 0; foreach ($s in $lib.Values) { $total += $s.EpisodeCount }
    [void]$sb.Append("<h1>TV Shows</h1><p class=""sub"">$($lib.Count) shows &middot; $total episodes &middot; printed $(Get-Date -Format 'd MMMM yyyy')</p>")
    [void]$sb.Append('<table><tr><th>Show</th><th>Seasons</th><th class="n">Episodes</th><th>Status</th><th class="n">Size</th></tr>')
    foreach ($s in ($lib.Values | Sort-Object Name)) {
        $st = ''; $m = $MatchMap[$s.Folder]; if ($m -and $index[[int]$m.Id]) { $st = $index[[int]$m.Id].Status }
        $seas = ($s.Seasons | ForEach-Object { if ($_ -eq 0) { 'Specials' } else { $_ } }) -join ', '
        [void]$sb.Append("<tr><td><b>$(& $enc $s.Folder)</b>")
        if ($Episodes) {
            $eps = @($s.EpKeys.Keys | Sort-Object { [int]$_.Split('|')[0] }, { [int]$_.Split('|')[1] } | ForEach-Object { $p = $_.Split('|'); Format-Ep ([int]$p[0]) ([int]$p[1]) })
            [void]$sb.Append("<div class=""eps"">$($eps -join ', ')</div>")
        }
        [void]$sb.Append("</td><td>$(& $enc $seas)</td><td class=""n"">$($s.EpisodeCount)</td><td>$(& $enc $st)</td><td class=""n"">$(Format-Size $s.Size)</td></tr>")
    }
    [void]$sb.Append('</table></body></html>')
    return $sb.ToString()
}

}

