param(
    [string]$League = "Conquerors of Wraeclast",
    [string[]]$Categories = @(),
    [string]$OutFile = "",
    [string]$CacheDir = ""
)
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $OutFile) { $OutFile = Join-Path $root "poe2-ritual-prices.json" }
if (-not $CacheDir) { $CacheDir = Join-Path $env:LOCALAPPDATA "poe2-ritual-overlay\icons" }
New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

$exchangeTypes = @("Currency","Fragments","Abyss","UncutGems","LineageSupportGems","Essences","SoulCores","Idols","Runes","Ritual","Expedition","Delirium","Breach","Verisium","Forgemarks")
$stashTypes = @("UniqueWeapons","UniqueArmours","UniqueAccessories","UniqueFlasks","UniqueCharms","UniqueJewels","UniqueSanctumRelics","UniqueTablets","PrecursorTablets")
if ($Categories -and $Categories.Count -gt 0) {
    $Categories = @($Categories | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
}
if (-not $Categories -or $Categories.Count -eq 0) { $Categories = $exchangeTypes + $stashTypes }

$headers = @{ "User-Agent" = "poe2-ritual-overlay/1.0 (personal tool)" }
$base = "https://poe.ninja/poe2/api/economy/"
$wc = New-Object System.Net.WebClient
$wc.Headers.Add("User-Agent", $headers["User-Agent"])

function Get-NameKey([string]$name) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($name)
    $hash = $md5.ComputeHash($bytes)
    return (([BitConverter]::ToString($hash)) -replace '-', '').Substring(0, 16)
}

# ---------- dHash ----------
$script:popcount = New-Object 'int[]' 256
for ($i = 1; $i -lt 256; $i++) { $script:popcount[$i] = $script:popcount[$i -shr 1] + ($i -band 1) }

function Get-DHash([Windows.Media.Imaging.BitmapSource]$src) {
    $dv = New-Object System.Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $rect = New-Object System.Windows.Rect 0, 0, 9, 8
    $dc.DrawRectangle([System.Windows.Media.Brushes]::Black, $null, $rect)
    $dc.DrawImage($src, $rect)
    $dc.Close()
    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap 9, 8, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($dv)
    $px = New-Object 'byte[]' (9 * 8 * 4)
    $rtb.CopyPixels($px, 9 * 4, 0)
    $lum = New-Object 'double[]' (9 * 8)
    for ($y = 0; $y -lt 8; $y++) {
        for ($x = 0; $x -lt 9; $x++) {
            $o = ($y * 9 + $x) * 4
            $lum[$y * 9 + $x] = 0.114 * $px[$o] + 0.587 * $px[$o + 1] + 0.299 * $px[$o + 2]
        }
    }
    [uint64]$hash = 0
    $bit = 0
    for ($y = 0; $y -lt 8; $y++) {
        for ($x = 0; $x -lt 8; $x++) {
            if ($lum[$y * 9 + $x] -lt $lum[$y * 9 + $x + 1]) { $hash = $hash -bor ([uint64]1 -shl $bit) }
            $bit++
        }
    }
    return $hash
}

function Get-IconHash([string]$url, [string]$file) {
    if (-not (Test-Path -LiteralPath $file)) {
        try { $wc.DownloadFile($url, $file) } catch { return $null }
    }
    try {
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.UriSource = New-Object System.Uri $file
        $bi.EndInit()
        $bi.Freeze()
        return (Get-DHash $bi)
    } catch { return $null }
}

# ---------- fetch ----------
$entries = New-Object System.Collections.ArrayList
$chaosPerDiv = $null
$failures = New-Object System.Collections.ArrayList

foreach ($type in $Categories) {
    $isStash = $stashTypes -contains $type
    if ($isStash) {
        $url = $base + "stash/current/item/overview?league=" + [uri]::EscapeDataString($League) + "&type=" + $type
    } else {
        $url = $base + "exchange/current/overview?league=" + [uri]::EscapeDataString($League) + "&type=" + $type
    }
    try {
        $data = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 30
    } catch {
        [void]$failures.Add("$type : $($_.Exception.Message)")
        continue
    }
    if ($data.core -and $data.core.rates -and $data.core.rates.chaos) { $chaosPerDiv = [double]$data.core.rates.chaos }
    if ($isStash) {
        foreach ($line in @($data.lines)) {
            if (-not $line.name -or -not $line.icon) { continue }
            $name = [string]$line.name
            $file = Join-Path $CacheDir ((Get-NameKey $name) + ".webp")
            $hash = Get-IconHash $line.icon $file
            if ($null -eq $hash) { [void]$failures.Add("$type/$name icon"); continue }
            [void]$entries.Add([pscustomobject]@{
                Name = $name; Base = [string]$line.baseType; Category = $type
                Primary = [double]$line.primaryValue; Hash = $hash.ToString("X16")
            })
        }
    } else {
        $itemById = @{}
        foreach ($it in @($data.items)) { $itemById[[string]$it.id] = $it }
        foreach ($line in @($data.lines)) {
            $it = $itemById[[string]$line.id]
            if (-not $it -or -not $it.name -or -not $it.image) { continue }
            $name = [string]$it.name
            $file = Join-Path $CacheDir ((Get-NameKey $name) + ".webp")
            $hash = Get-IconHash $it.image $file
            if ($null -eq $hash) { [void]$failures.Add("$type/$name icon"); continue }
            [void]$entries.Add([pscustomobject]@{
                Name = $name; Base = [string]$it.category; Category = $type
                Primary = [double]$line.primaryValue; Hash = $hash.ToString("X16")
            })
        }
    }
    Write-Host ("{0}: {1} entries (total {2})" -f $type, @($data.lines).Count, $entries.Count)
}

$out = [pscustomobject]@{
    League = $League
    ChaosPerDiv = $chaosPerDiv
    Generated = (Get-Date).ToString("s")
    Count = $entries.Count
    Items = $entries
}
$out | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutFile -Encoding UTF8
if ($failures.Count -gt 0) { Write-Host ("failures: " + $failures.Count) }
Write-Host ("saved {0} items -> {1}" -f $entries.Count, $OutFile)
