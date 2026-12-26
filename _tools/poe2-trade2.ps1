# ============================================================================
#  PoE2 trade2 price worker (background helper for poe2-toolkit.ps1)
#  Reads %LOCALAPPDATA%\poe2-toolkit\trade-queue.json (array of
#  @{Key; Kind; Name; Level; MinTs}) and resolves the cheapest listing for each
#  entry on https://www.pathofexile.com/api/trade2, writing results to
#  trade-prices.json keyed by Key: @{ Chaos; Ts; Kind; Name; Level; NotFound }.
#  Query pacing stays under the trade API IP limits (search+fetch = 2 requests,
#  one entry per ~8.5s; on HTTP 429 the worker backs off for 62s).
# ============================================================================
param(
    [string]$DataDir = "",
    [string]$League = "Conquerors of Wraeclast"
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'poe2-trade-policy.ps1')
# single-instance guard: a second worker would duplicate API requests and trip trade rate limits
$script:workerMutex = $null
try {
    $created = $false
    $script:workerMutex = New-Object System.Threading.Mutex($true, 'Local\poe2-trade2-worker', [ref]$created)
    if (-not $created) { exit 0 }
} catch { }
try { [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 } catch { }
if (-not $DataDir) { $DataDir = Join-Path $env:LOCALAPPDATA "poe2-toolkit" }
$queuePath  = Join-Path $DataDir "trade-queue.json"
$pricesPath = Join-Path $DataDir "trade-prices.json"
$staticPath = Join-Path $DataDir "trade-static.json"
$logPath    = Join-Path $DataDir "trade-worker.log"
$sessionPath = Join-Path $DataDir "trade-session.dat"
$dbPath     = Join-Path $PSScriptRoot "poe2-ritual-prices.json"
$statePath  = Join-Path $DataDir "trade-worker-state.json"

$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
$searchUrl = 'https://www.pathofexile.com/api/trade2/search/poe2/' + [uri]::EscapeDataString($League)
$fetchBase = 'https://www.pathofexile.com/api/trade2/fetch/'
$staticUrl = 'https://www.pathofexile.com/api/trade2/data/static'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
# ---- optional logged-in session (POESESSID) + adaptive rate limiting ----
$script:poesessid = ''
$script:rlBuckets = @{}
$script:rlHdr = @{}
$script:reqTimes = @{}
$script:lastReqMs = @{}

function Write-Log([string]$msg) {
    try { [System.IO.File]::AppendAllText($logPath, ("{0} {1}`r`n" -f (Get-Date -Format 'HH:mm:ss'), $msg), $utf8NoBom) } catch { }
}
function Read-Text([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) } catch { return $null }
}
function Write-JsonFile([string]$p, $obj) {
    $json = $obj | ConvertTo-Json -Depth 8
    $tmp = $p + ".tmp"
    [System.IO.File]::WriteAllText($tmp, $json, $utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $p -Force
}
function Save-WorkerState([long]$nextAt, [int]$pending, [string]$note, [switch]$Exited) {
    try {
        $pidv = $(if ($Exited) { 0 } else { $PID })
        $st = [ordered]@{ Pid = $pidv; Beat = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); NextAt = $nextAt; Pending = $pending; Note = $note }
        Write-JsonFile $statePath $st
    } catch { }
}
function Get-RetryAfterSec($r) {
    $n = 0
    try {
        $ra = [string]$r.RL['retry-after']
        if ($ra -and [int]::TryParse($ra.Trim(), [ref]$n) -and $n -gt 0) { return [Math]::Min(600, $n) }
    } catch { }
    try {
        $b = [string]$r.RL['body']
        if ($b -match 'wait\s+(?<n>\d+)\s*seconds?') { if ([int]::TryParse($Matches['n'], [ref]$n) -and $n -gt 0) { return [Math]::Min(600, $n) } }
    } catch { }
    return 62
}
function Get-Now([DateTimeOffset]$base) { return [int64]($base.ToUnixTimeSeconds()) }

function Read-TradeSession {
    try {
        if (-not (Test-Path -LiteralPath $sessionPath)) { return '' }
        $b64 = Read-Text $sessionPath
        if (-not $b64) { return '' }
        try { Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue } catch { }
        $enc = [Convert]::FromBase64String($b64.Trim())
        $plain = [System.Security.Cryptography.ProtectedData]::Unprotect($enc, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        $v = ([System.Text.Encoding]::UTF8.GetString($plain)).Trim()
        if ($v -match '^[A-Za-z0-9]{8,64}$') { return $v }
    } catch { }
    return ''
}
function Get-RateHeaders($resp, $out) {
    try {
        foreach ($hn in @('X-Rate-Limit-Rules','X-Rate-Limit-Ip','X-Rate-Limit-Ip-State','X-Rate-Limit-Account','X-Rate-Limit-Account-State','Retry-After')) {
            $hv = $resp.Headers[$hn]
            if ($hv) { $out[$hn.ToLowerInvariant()] = [string]$hv }
        }
    } catch { }
}
function Update-RatePolicy($rl, [string]$ep) {
    try {
        if (-not $rl) { return }
        $srcs = @(@{ k = 'x-rate-limit-account'; s = 'account' }, @{ k = 'x-rate-limit-ip'; s = 'ip' })
        $sig = ''
        foreach ($s in $srcs) { $v = [string]$rl[$s.k]; if ($v) { $sig += $s.s + '=' + $v + ';' } }
        if (-not $sig) { return }
        $rules = ''
        try { $rules = [string]$rl['x-rate-limit-rules'] } catch { }
        if ($script:rlHdr.ContainsKey($ep) -and $script:rlHdr[$ep] -eq $sig) { return }
        $script:rlHdr[$ep] = $sig
        if (-not $script:rlBuckets.ContainsKey($ep)) { $script:rlBuckets[$ep] = New-Object System.Collections.ArrayList }
        $cur = $script:rlBuckets[$ep]
        foreach ($s in $srcs) {
            $v = [string]$rl[$s.k]
            if (-not $v) { continue }
            foreach ($part in ($v -split ',')) {
                $f = $part.Trim() -split ':'
                if ($f.Count -ge 2) {
                    $h = 0; $t = 0
                    [void][int]::TryParse($f[0], [ref]$h)
                    [void][int]::TryParse($f[1], [ref]$t)
                    if ($h -gt 0 -and $t -gt 0) {
                        $dup = $false
                        foreach ($b in $cur) { if ($b[0] -eq $h -and $b[1] -eq $t) { $dup = $true; break } }
                        if (-not $dup) { [void]$cur.Add(@($h, $t)) }
                    }
                }
            }
        }
        Write-Log ("rate policy {0}: {1} rules={2}" -f $ep, $sig, $rules)
    } catch { }
}
function Wait-RateSlot([string]$ep) {
    if (-not $script:reqTimes.ContainsKey($ep)) { $script:reqTimes[$ep] = New-Object System.Collections.ArrayList }
    if (-not $script:lastReqMs.ContainsKey($ep)) { $script:lastReqMs[$ep] = 0L }
    $minGapMs = if ($script:poesessid) { 700 } else { 2500 }
    for ($guard = 0; $guard -lt 200; $guard++) {
        $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        $wait = 0
        $lrm = [int64]$script:lastReqMs[$ep]
        if ($lrm -gt 0) {
            $el = $nowMs - $lrm
            if ($el -lt $minGapMs) { $wait = $minGapMs - $el }
        }
        $times = $script:reqTimes[$ep]
        $bkts = $script:rlBuckets[$ep]
        if ($bkts) {
            foreach ($bk in @($bkts)) {
                $hits = [int]$bk[0]; $per = [int]$bk[1] * 1000
                $cnt = 0; $oldest = 0L
                foreach ($t in $times) {
                    if (($nowMs - [int64]$t) -lt $per) {
                        $cnt++
                        if ($oldest -eq 0 -or [int64]$t -lt $oldest) { $oldest = [int64]$t }
                    }
                }
                if ($cnt -ge $hits) {
                    $w2 = ($oldest + $per) - $nowMs + 150
                    if ($w2 -gt $wait) { $wait = $w2 }
                }
            }
        }
        if ($wait -le 0) { break }
        Start-Sleep -Milliseconds ([int][Math]::Min(1500, [Math]::Max(50, $wait)))
    }
    $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $script:lastReqMs[$ep] = $nowMs
    [void]$script:reqTimes[$ep].Add($nowMs)
    if ($script:reqTimes[$ep].Count -gt 5000) { $script:reqTimes[$ep].RemoveRange(0, $script:reqTimes[$ep].Count - 2000) }
}

function Request-Json([string]$method, [string]$url, [string]$body = $null) {
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = $method
    $req.UserAgent = $UA
    $req.Accept = 'application/json'
    $req.Referer = 'https://www.pathofexile.com/trade2'
    $req.Headers.Add('Origin', 'https://www.pathofexile.com')
    if ($script:poesessid) { try { $req.Headers.Add('Cookie', 'POESESSID=' + $script:poesessid) } catch { } }
    $req.Timeout = 25000
    $req.ReadWriteTimeout = 25000
    $req.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
    if ($body) {
        $req.ContentType = 'application/json'
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $req.ContentLength = $bytes.Length
        $s = $req.GetRequestStream()
        $s.Write($bytes, 0, $bytes.Length)
        $s.Close()
    }
    $resp = $null
    try { $resp = $req.GetResponse() }
    catch {
        $code = -1
        $rlErr = @{}
        try {
            $ex = $_.Exception
            if ($ex.InnerException) { $ex = $ex.InnerException }
            if ($ex.Response) {
                $code = [int]$ex.Response.StatusCode; Get-RateHeaders $ex.Response $rlErr
                try {
                    $rsE = New-Object System.IO.StreamReader($ex.Response.GetResponseStream(), [System.Text.Encoding]::UTF8)
                    $btxt = $rsE.ReadToEnd(); $rsE.Close()
                    if ($btxt) { if ($btxt.Length -gt 500) { $btxt = $btxt.Substring(0, 500) }; $rlErr['body'] = $btxt }
                } catch { }
            }
        } catch { }
        return @{ Ok = $false; Code = $code; RL = $rlErr }
    }
    try {
        $rs = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $txt = $rs.ReadToEnd()
        $rs.Close()
        $j = $null
        $rlOk = @{}
        Get-RateHeaders $resp $rlOk
        try { $j = $txt | ConvertFrom-Json } catch { return @{ Ok = $false; Code = 0; RL = $rlOk } }
        return @{ Ok = $true; Code = 200; Json = $j; RL = $rlOk }
    } catch {
        return @{ Ok = $false; Code = 0 }
    } finally {
        try { $resp.Close() } catch { }
    }
}

try {
    # ---- price DB (item name -> chaos) -------------------------------------
    $chaosMap = @{}
    $dbTxt = Read-Text $dbPath
    if ($dbTxt) {
        try {
            $db = $dbTxt | ConvertFrom-Json
            foreach ($it in $db.Items) {
                if ($it.Name) { $chaosMap[([string]$it.Name).ToLowerInvariant()] = [double]$it.Chaos }
            }
        } catch { Write-Log ("db parse error: " + $_.Exception.Message) }
    }

    # ---- currency id -> display text (fallback map + trade2 static data) ---
    $idText = @{
        'chaos' = 'Chaos Orb'; 'divine' = 'Divine Orb'; 'exalted' = 'Exalted Orb'; 'alch' = 'Orb of Alchemy';
        'regal' = 'Regal Orb'; 'vaal' = 'Vaal Orb'; 'annul' = 'Orb of Annulment'; 'mirror' = 'Mirror of Kalandra';
        'artificers' = "Artificer's Orb"; 'scrap' = "Armourer's Scrap"; 'whetstone' = "Blacksmith's Whetstone";
        'etcher' = "Arcanist's Etcher"; 'bauble' = "Glassblower's Bauble"; 'gcp' = "Gemcutter's Prism";
        'chance' = 'Orb of Chance'; 'aug' = 'Orb of Augmentation'; 'transmute' = 'Orb of Transmutation';
        'transmutation-shard' = 'Transmutation Shard'; 'chance-shard' = 'Chance Shard'; 'regal-shard' = 'Regal Shard';
        'artificers-shard' = "Artificer's Shard"; 'hinekoras-lock' = "Hinekora's Lock"; 'cryptic-key' = 'Cryptic Key';
        'lesser-jewellers-orb' = "Lesser Jeweller's Orb"; 'greater-jewellers-orb' = "Greater Jeweller's Orb";
        'perfect-jewellers-orb' = "Perfect Jeweller's Orb"; 'fracturing-orb' = 'Fracturing Orb';
        'greater-orb-of-transmutation' = 'Greater Orb of Transmutation'; 'perfect-orb-of-transmutation' = 'Perfect Orb of Transmutation';
        'greater-orb-of-augmentation' = 'Greater Orb of Augmentation'; 'perfect-orb-of-augmentation' = 'Perfect Orb of Augmentation';
        'greater-chaos-orb' = 'Greater Chaos Orb'; 'perfect-chaos-orb' = 'Perfect Chaos Orb';
        'greater-regal-orb' = 'Greater Regal Orb'; 'perfect-regal-orb' = 'Perfect Regal Orb';
        'greater-exalted-orb' = 'Greater Exalted Orb'; 'perfect-exalted-orb' = 'Perfect Exalted Orb';
        'wisdom' = 'Scroll of Wisdom'
    }
    $stTxt = Read-Text $staticPath
    $stObj = $null
    if ($stTxt) { try { $stObj = $stTxt | ConvertFrom-Json } catch { $stObj = $null } }
    if (-not $stObj) {
        $sr = Request-Json 'GET' $staticUrl
        if ($sr.Ok -and $sr.Json) {
            $stObj = $sr.Json
            try { [System.IO.File]::WriteAllText($staticPath, ($stTxt = ($stObj | ConvertTo-Json -Depth 8 -Compress)), $utf8NoBom) } catch { }
        } else {
            Write-Log ("static data fetch failed code=" + $sr.Code)
        }
    }
    if ($stObj -and $stObj.result) {
        foreach ($grp in $stObj.result) {
            foreach ($en in $grp.entries) {
                $eid = [string]$en.id; $etx = [string]$en.text
                if ($eid -and $etx) { $idText[$eid] = $etx }
            }
        }
    }
    $idChaos = @{}
    foreach ($k in $idText.Keys) {
        $nm = ([string]$idText[$k]).ToLowerInvariant()
        if ($chaosMap.ContainsKey($nm)) { $idChaos[$k] = [double]$chaosMap[$nm] }
    }

    # ---- existing prices cache ---------------------------------------------
    $prices = @{}
    $pt = Read-Text $pricesPath
    if ($pt) {
        try {
            $po = $pt | ConvertFrom-Json
            foreach ($pp in $po.PSObject.Properties) { $prices[$pp.Name] = $pp.Value }
        } catch { }
    }

    $script:poesessid = Read-TradeSession
    if ($script:poesessid) { Write-Log 'session: logged in (cookie attached)' } else { Write-Log 'session: anonymous' }
    $round = 0
    $nextAt = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    # restore a rate-limit cooldown written by a previous worker instance
    try {
        $stTxt = Read-Text $statePath
        if ($stTxt) {
            $stPrev = $stTxt | ConvertFrom-Json
            if ($stPrev.PSObject.Properties['NextAt']) {
                $savedNext = [long]$stPrev.NextAt
                if ($savedNext -gt $nextAt) {
                    $nextAt = $savedNext
                    Write-Log ("cooldown restored from state: " + [string]($nextAt - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) + "s")
                }
            }
        }
    } catch { }
    Write-Log 'worker start'
    Save-WorkerState $nextAt 0 'start'
    $failed = @{}
    while ($round -lt 2000) {
        $round++
        $ns = Read-TradeSession
        if ($ns -ne $script:poesessid) { $script:poesessid = $ns; Write-Log ("session: " + $(if ($ns) { 'logged in' } else { 'logged out' })) }
        $qt = Read-Text $queuePath
        if (-not $qt) { break }
        $queue = $null
        try { $queue = $qt | ConvertFrom-Json } catch { Start-Sleep -Milliseconds 500; continue }
        if (-not $queue) { break }
        $pending = @()
        foreach ($q in @($queue)) {
            if (Test-PausedTradeRequest $q) { continue }
            $k = [string]$q.Key
            if (-not $k) { continue }
            $fresh = $false
            if ($prices.ContainsKey($k)) {
                try { $ts = [double]$prices[$k].Ts; if ($ts -ge [double]$q.MinTs) { $fresh = $true } } catch { }
            }
            if (-not $fresh) { $pending += $q }
        }
        Save-WorkerState $nextAt $pending.Count 'loop'
        if ($pending.Count -eq 0) { break }
        $it = $null
        # mod-index queries (tbase/tmod) are shared by many tablets -> resolve them before exact combos
        foreach ($q in $pending) {
            $kk = [string]$q.Kind
            if (($kk -eq 'tabletbase' -or $kk -eq 'tabletmod') -and -not $failed.ContainsKey([string]$q.Key)) { $it = $q; break }
        }
        if (-not $it) {
            foreach ($q in $pending) {
                if (-not $failed.ContainsKey([string]$q.Key)) { $it = $q; break }
            }
        }
        if (-not $it) {
            # every pending item failed this pass: wait a little before retrying them
            Write-Log ("all pending failed; retry in 30s")
            for ($w30 = 0; $w30 -lt 30; $w30 += 2) { Save-WorkerState $nextAt $pending.Count 'retry'; Start-Sleep -Seconds 2 }
            $failed = @{}
            continue
        }
        $key = [string]$it.Key
        $name = [string]$it.Name
        $kind = [string]$it.Kind
        $level = 0
        try { $level = [int]$it.Level } catch { $level = 0 }
        $bodyOverride = $null
        try { if ($it.PSObject.Properties['Query'] -and $it.Query) { $bodyOverride = [string]$it.Query } } catch { }
        Write-Log ("query {0} kind={1} name={2} level={3}" -f $key, $kind, $name, $level)

        # wait until allowed (slice + heartbeat so a tool watchdog can tell the worker is alive)
        $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        while ($nowS -lt $nextAt) { Save-WorkerState $nextAt 0 'cooldown'; Start-Sleep -Milliseconds ([int][Math]::Min(2000, ($nextAt - $nowS) * 1000)); $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }

        if ($bodyOverride) {
            $body = $bodyOverride
        } else {
            $query = @{
                status = @{ option = 'securable' }
                type   = $name
            }
            if ($kind -eq 'skill' -and $level -gt 0) {
                $query['filters'] = @{ misc_filters = @{ filters = @{ gem_level = @{ min = $level; max = $level } } } }
            }
            $body = @{ query = $query; sort = @{ price = 'asc' } } | ConvertTo-Json -Depth 10 -Compress
        }
        Wait-RateSlot 'search'
        $sr = Request-Json 'POST' $searchUrl $body
        Update-RatePolicy $sr.RL 'search'
        $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        if (-not $sr.Ok) {
            Write-Log ("search failed code=" + $sr.Code)
            $failed[$key] = 1
            if ($sr.Code -eq 429) { $w429 = Get-RetryAfterSec $sr; $nextAt = $nowS + $w429; Write-Log ("rate limited: waiting " + $w429 + "s") }
            else { $nextAt = $nowS + 5 }
            Save-WorkerState $nextAt 1 'rate-limit'
            continue
        }
        $total = 0
        try { $total = [int]$sr.Json.total } catch { $total = 0 }
        if ($total -le 0 -or -not $sr.Json.result) {
            $prices[$key] = @{ Chaos = 0; Ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); Kind = $kind; Name = $name; Level = $level; NotFound = $true }
            Write-JsonFile $pricesPath $prices
            $nextAt = 0
            continue
        }
        $ids = @()
        foreach ($rid in $sr.Json.result) { if ($ids.Count -lt 10) { $ids += [string]$rid } }
        $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        while ($nowS -lt $nextAt) { Save-WorkerState $nextAt 0 'cooldown'; Start-Sleep -Milliseconds ([int][Math]::Min(2000, ($nextAt - $nowS) * 1000)); $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
        Wait-RateSlot 'fetch'
        $fr = Request-Json 'GET' ($fetchBase + ($ids -join ',') + '?query=' + [string]$sr.Json.id)
        Update-RatePolicy $fr.RL 'fetch'
        if (-not $fr.Ok) {
            Write-Log ("fetch failed code=" + $fr.Code)
            $failed[$key] = 1
            $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            if ($fr.Code -eq 429) { $w429 = Get-RetryAfterSec $fr; $nextAt = $nowS + $w429; Write-Log ("rate limited (fetch): waiting " + $w429 + "s") } else { $nextAt = $nowS + 5 }
            Save-WorkerState $nextAt 1 'rate-limit'
            continue
        }
        $best = -1.0
        $bestCur = ''
        foreach ($e in @($fr.Json.result)) {
            $pr = $e.listing.price
            if (-not $pr) { continue }
            $cur = [string]$pr.currency
            $amt = 0.0
            try { $amt = [double]$pr.amount } catch { continue }
            if ($amt -le 0) { continue }
            if ($idChaos.ContainsKey($cur)) {
                $c = [double]$idChaos[$cur] * $amt
                if ($best -lt 0 -or $c -lt $best) { $best = $c; $bestCur = $cur }
            }
        }
        if ($best -lt 0) {
            $prices[$key] = @{ Chaos = 0; Ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); Kind = $kind; Name = $name; Level = $level; NotFound = $true }
        } else {
            $prices[$key] = @{ Chaos = [Math]::Round($best, 4); Ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); Kind = $kind; Name = $name; Level = $level; Cur = $bestCur }
        }
        $prices[$key]['Total'] = $total
        Write-JsonFile $pricesPath $prices
        $nextAt = 0
    }
    Write-Log 'worker stop: queue empty'
    Save-WorkerState 0 0 'exit' -Exited
} catch {
    Write-Log ("worker error: " + $_.Exception.Message + " @ " + $_.InvocationInfo.PositionMessage)
    try { Save-WorkerState 0 0 'error' -Exited } catch { }
}
