param(
    [string]$League = "Conquerors of Wraeclast",
    [string]$OutFile = ""
)
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $OutFile) { $OutFile = Join-Path $root "poe2-ritual-prices.json" }

$ProgressPreference = 'SilentlyContinue'
$exchangeTypes = @("Currency","Fragments","Abyss","UncutGems","LineageSupportGems","Essences","SoulCores","Idols","Runes","Ritual","Expedition","Delirium","Breach","Verisium","Forgemarks")
$stashTypes = @("UniqueWeapons","UniqueArmours","UniqueAccessories","UniqueFlasks","UniqueCharms","UniqueJewels","UniqueSanctumRelics","UniqueTablets","PrecursorTablets")

$headers = @{ "User-Agent" = "poe2-ritual-overlay/1.0 (personal tool)" }
$base = "https://poe.ninja/poe2/api/economy/"
$byName = @{}
$chaosPerDiv = 0.0
$errors = New-Object System.Collections.ArrayList

function Add-Entry([string]$name, [string]$baseType, [string]$category, [double]$divine, [double]$listings) {
    if (-not $name) { return }
    $key = $name.Trim().ToLowerInvariant()
    $prev = $byName[$key]
    if ($prev -and [double]$prev.Listings -ge $listings) { return }
    $byName[$key] = [pscustomobject]@{
        Name = $name.Trim(); Base = $baseType; Category = $category
        Divine = $divine; Listings = $listings
    }
}

foreach ($type in ($exchangeTypes + $stashTypes)) {
    $isStash = $stashTypes -contains $type
    if ($isStash) {
        $url = $base + "stash/current/item/overview?league=" + [uri]::EscapeDataString($League) + "&type=" + $type
    } else {
        $url = $base + "exchange/current/overview?league=" + [uri]::EscapeDataString($League) + "&type=" + $type
    }
    try { $data = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 30 }
    catch { [void]$errors.Add("$type : $($_.Exception.Message)"); continue }

    if ($type -eq "Currency" -and $data.core -and $data.core.rates -and $data.core.rates.chaos -and [double]$data.core.rates.chaos -gt 0) {
        $chaosPerDiv = [double]$data.core.rates.chaos
    }

    if ($isStash) {
        foreach ($line in @($data.lines)) {
            if (-not $line.name) { continue }
            $div = if ($null -ne $line.primaryValue) { [double]$line.primaryValue } else { 0.0 }
            $lc = if ($null -ne $line.listingCount) { [double]$line.listingCount } else { 0 }
            Add-Entry $line.name $line.baseType $type $div $lc
        }
    } else {
        $itemById = @{}
        foreach ($it in @($data.items)) { $itemById[[string]$it.id] = $it }
        foreach ($line in @($data.lines)) {
            $it = $itemById[[string]$line.id]
            if (-not $it -or -not $it.name) { continue }
            $div = if ($null -ne $line.primaryValue) { [double]$line.primaryValue } else { 0.0 }
            $vol = if ($null -ne $line.volumePrimaryValue) { [double]$line.volumePrimaryValue } else { 0 }
            $cat = if ($it.category) { $it.category } else { $type }
            Add-Entry $it.name $cat $type $div $vol
        }
    }
    Write-Output ("{0}: total {1}" -f $type, $byName.Count)
}

if ($chaosPerDiv -le 0 -or !$byName.ContainsKey('chaos orb')) {
    throw 'Currency rates unavailable. Keeping existing price data.'
}
$items = @($byName.Values | ForEach-Object {
    [pscustomobject]@{
        Name = $_.Name; Base = $_.Base; Category = $_.Category
        Divine = $_.Divine; Chaos = [Math]::Round($_.Divine * $chaosPerDiv, 7)
    }
})
$out = [pscustomobject]@{
    League = $League
    ChaosPerDiv = $chaosPerDiv
    Generated = (Get-Date).ToString("s")
    Count = $items.Count
    Items = $items
}
$out | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutFile -Encoding UTF8
if ($errors.Count -gt 0) { Write-Output ("category failures: " + $errors.Count) }
Write-Output ("saved {0} items (1 div = {1} chaos) -> {2}" -f $items.Count, $chaosPerDiv, $OutFile)
