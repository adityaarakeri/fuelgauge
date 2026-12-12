# fuelgauge: folder, git branch, model, effort, color-coded progress bars
# Windows PowerShell 5.1 and PowerShell 7+
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$raw = [Console]::In.ReadToEnd()

# Debug: set FUELGAUGE_DEBUG=1 to save the JSON Claude Code sends, e.g. to see
# whether rate_limits is present. Written to %TEMP%.
if (@('1','true','yes','on') -contains "$env:FUELGAUGE_DEBUG".ToLower()) {
    try { Set-Content -Path (Join-Path ([IO.Path]::GetTempPath()) 'fuelgauge-input.json') -Value $raw -Encoding UTF8 -NoNewline } catch { }
}
try { $data = $raw | ConvertFrom-Json } catch { $data = $null }

$e = [char]27
$RESET = "$e[0m"; $BOLD = "$e[1m"; $DIM = "$e[2m"
$CYAN = "$e[36m"; $MAGENTA = "$e[35m"; $YELLOW = "$e[33m"
$GREEN_C = "$e[38;5;114m"; $YELLOW_C = "$e[38;5;221m"; $RED_C = "$e[38;5;203m"

function Get-PropOrDefault($obj, $path, $default) {
    try {
        $current = $obj
        foreach ($p in $path) {
            if ($null -eq $current) { return $default }
            $current = $current.$p
        }
        if ($null -eq $current) { return $default } else { return $current }
    } catch { return $default }
}

# Epoch seconds from epoch s/ms, an ISO string, or a DateTime; $null if unknown
function ConvertTo-Epoch($v) {
    if ($null -eq $v) { return $null }
    try {
        if ($v -is [DateTime]) { return ([DateTimeOffset]$v.ToUniversalTime()).ToUnixTimeSeconds() }
        if ($v -is [string]) { return [DateTimeOffset]::Parse($v, [Globalization.CultureInfo]::InvariantCulture).ToUnixTimeSeconds() }
        $n = [double]$v; if ($n -gt 1e12) { $n = $n / 1000 }
        return [long][math]::Floor($n)
    } catch { return $null }
}

# --- Remember the last rate limits so 5h/7d show right after a restart ---
# Claude Code sends rate_limits only after the first reply of a session. Until
# then, show the last values seen (marked ~), dropping any window that has reset.
$rlDir = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'fuelgauge' } else { Join-Path ([IO.Path]::GetTempPath()) 'fuelgauge' }
$rlCache = Join-Path $rlDir 'rate_limits.json'
$rlMark = ""
$nowEpoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$rlLive = Get-PropOrDefault $data @('rate_limits') $null
if ($rlLive -is [System.Management.Automation.PSCustomObject]) {
    try {
        if (-not (Test-Path $rlDir)) { New-Item -ItemType Directory -Path $rlDir -Force | Out-Null }
        $json = [pscustomobject]@{ saved_at = $nowEpoch; rate_limits = $rlLive } | ConvertTo-Json -Depth 5 -Compress
        $tmp = "$rlCache.$PID"
        Set-Content -Path $tmp -Value $json -Encoding UTF8
        Move-Item -Path $tmp -Destination $rlCache -Force
    } catch { }
} elseif ($data -and (Test-Path $rlCache)) {
    try {
        $c = Get-Content -Raw -Path $rlCache | ConvertFrom-Json
        $saved = [long](Get-PropOrDefault $c @('saved_at') 0)
        $windowLen = [ordered]@{ five_hour = 18000; seven_day = 604800 }
        $keep = [ordered]@{}
        foreach ($k in $windowLen.Keys) {
            $w = Get-PropOrDefault $c @('rate_limits', $k) $null
            if ($null -eq $w) { continue }
            $r = ConvertTo-Epoch (Get-PropOrDefault $w @('resets_at') $null)
            $fresh = if ($null -ne $r) { $r -gt $nowEpoch } else { ($saved + $windowLen[$k]) -gt $nowEpoch }
            if ($fresh) { $keep[$k] = $w }
        }
        if ($keep.Count -gt 0) {
            $data | Add-Member -NotePropertyName rate_limits -NotePropertyValue ([pscustomobject]$keep) -Force
            $rlMark = "~"
        }
    } catch { }
}

$cwd = Get-PropOrDefault $data @('workspace','current_dir') (Get-PropOrDefault $data @('cwd') (Get-Location).Path)
$ctx = [int][math]::Floor([double](Get-PropOrDefault $data @('context_window','used_percentage') 0))

# 5h/7d are $null when Claude Code doesn't send them (API users, before the first reply)
$fivehrRaw   = Get-PropOrDefault $data @('rate_limits','five_hour','used_percentage') $null
$sevendayRaw = Get-PropOrDefault $data @('rate_limits','seven_day','used_percentage') $null
$fiveReset   = Get-PropOrDefault $data @('rate_limits','five_hour','resets_at') $null
$effort      = Get-PropOrDefault $data @('effort','level') ""
$added       = Get-PropOrDefault $data @('cost','total_lines_added') $null
$removed     = Get-PropOrDefault $data @('cost','total_lines_removed') $null

$modelRaw = if ($data) { $data.model } else { $null }
$model = ""; $modelId = ""
if ($modelRaw -is [string]) {
    $model = $modelRaw; $modelId = $modelRaw
} elseif ($modelRaw) {
    $dn = Get-PropOrDefault $modelRaw @('display_name') ""
    $modelId = Get-PropOrDefault $modelRaw @('id') ""
    if ($dn) { $model = $dn } elseif ($modelId) { $model = $modelId }
}
if ($model -and $model.StartsWith("claude-")) {
    $model = $model.Substring(7)
    $model = [regex]::Replace($model, '-(\d+)$', '.$1')
}

# --- Folder (~ for home dir, matching bash behaviour) ---
$userProfile = [System.Environment]::GetFolderPath('UserProfile')
$folder = if ($cwd -eq $userProfile) { "~" } else { Split-Path -Leaf $cwd }
if (-not $folder) { $folder = "~" }

# --- Git branch, with * when there are uncommitted changes ---
$branch = ""
if (Test-Path $cwd) {
    Push-Location $cwd
    try {
        $branch = & git --no-optional-locks symbolic-ref --short HEAD 2>$null
        if (-not $branch) {
            $branch = & git --no-optional-locks rev-parse --short HEAD 2>$null
        }
        if ($branch) {
            $dirty = & git --no-optional-locks status --porcelain 2>$null | Select-Object -First 1
            if ($dirty) { $branch = "$branch*" }
        }
    } catch {} finally { Pop-Location }
}

# --- Effort: green at the model's default, yellow below, red above ---
# Anthropic defaults: medium on Opus 5.5 and Haiku 5.5, high elsewhere.
$effortRank = @{ low = 1; medium = 2; high = 3; xhigh = 4; max = 5 }
$effortStr = ""
if ($effort) {
    $defaultEffort = if ($modelId -match 'opus-5-5|haiku-5-5') { "medium" } else { "high" }
    $cur = if ($effortRank.ContainsKey($effort)) { $effortRank[$effort] } else { 0 }
    $def = $effortRank[$defaultEffort]
    if     ($cur -eq 0)    { $ecolor = $DIM }
    elseif ($cur -eq $def) { $ecolor = $GREEN_C }
    elseif ($cur -lt $def) { $ecolor = $YELLOW_C }
    else                   { $ecolor = $RED_C }
    $effortStr = "${DIM}effort $RESET$ecolor$effort$RESET"
}

# Plain colored percentage by default; set FUELGAUGE_BARS=1 to add progress bars.
$showBars = @('1','true','yes','on') -contains "$env:FUELGAUGE_BARS".ToLower()

function Make-Bar([int]$pct, [string]$label, [string]$color, [string]$mark = "") {
    if (-not $showBars) {
        return ("{0}{1}{2} {3}{4}{5}%{6}" -f $DIM, $label, $RESET, $color, $mark, $pct, $RESET)
    }
    $width = 10
    $filled = [math]::Max([math]::Min([int][math]::Floor(($pct * $width + 50) / 100), $width), 0)
    $empty  = $width - $filled
    $bar = ("█" * $filled) + ("░" * $empty)
    return ("{0}{1}{2} {3}{4}{5} {6,4}{7}" -f $DIM, $label, $RESET, $color, $bar, $RESET, "$mark$pct%", $RESET)
}

# Context is % used: green under 50, yellow 50-79, red 80+
function Get-UsedColor([int]$pct) {
    if     ($pct -ge 80) { return $RED_C }
    elseif ($pct -ge 50) { return $YELLOW_C }
    else                 { return $GREEN_C }
}

# Rate limits are % left: green 50+, yellow 20-49, red under 20
function Get-LeftColor([int]$pct) {
    if     ($pct -ge 50) { return $GREEN_C }
    elseif ($pct -ge 20) { return $YELLOW_C }
    else                 { return $RED_C }
}

function Make-LeftBar($usedRaw, [string]$label) {
    $left = [math]::Max(100 - [int][math]::Floor([double]$usedRaw), 0)
    return (Make-Bar $left $label (Get-LeftColor $left) $rlMark)
}

# --- Time until the 5h window resets (epoch s/ms, ISO string, or DateTime) ---
$resetStr = ""
if ($null -ne $fiveReset) {
    $resetAt = $null
    try {
        if ($fiveReset -is [DateTime]) {
            $resetAt = $fiveReset.ToUniversalTime()
        } elseif ($fiveReset -is [string]) {
            $resetAt = [DateTimeOffset]::Parse($fiveReset, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime
        } else {
            $n = [double]$fiveReset
            if ($n -gt 1e12) { $n = $n / 1000 }
            $resetAt = [DateTimeOffset]::FromUnixTimeSeconds([long][math]::Floor($n)).UtcDateTime
        }
    } catch { $resetAt = $null }
    if ($resetAt) {
        $secs = [long][math]::Floor(($resetAt - [DateTime]::UtcNow).TotalSeconds)
        if ($secs -gt 0) {
            $h = [math]::Floor($secs / 3600); $m = [math]::Floor(($secs % 3600) / 60)
            if ($h -gt 0) { $resetStr = " ${DIM}resets ${h}h${m}m$RESET" }
            else          { $resetStr = " ${DIM}resets ${m}m$RESET" }
        }
    }
}

$sep = "$DIM │ $RESET"
$out = "$BOLD$MAGENTA$folder$RESET"
if ($branch)    { $out += $sep + "$CYAN($branch)$RESET" }
if ($model)     { $out += $sep + "$DIM$YELLOW$model$RESET" }
if ($effortStr) { $out += $sep + $effortStr }
$out += $sep + (Make-Bar $ctx "ctx" (Get-UsedColor $ctx))
if ($null -ne $fivehrRaw)   { $out += $sep + (Make-LeftBar $fivehrRaw "5h left") + $resetStr }
if ($null -ne $sevendayRaw) { $out += $sep + (Make-LeftBar $sevendayRaw "7d left") }
if (($null -ne $added) -or ($null -ne $removed)) {
    $a = if ($null -ne $added) { $added } else { 0 }
    $r = if ($null -ne $removed) { $removed } else { 0 }
    $out += $sep + "$GREEN_C+$a$RESET $RED_C-$r$RESET"
}

[Console]::Out.Write($out)
