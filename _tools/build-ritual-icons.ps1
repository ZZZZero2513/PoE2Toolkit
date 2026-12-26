param(
    [string]$League = "Conquerors of Wraeclast",
    [string]$OutFile = ""
)
# Builds a name -> icon URL map for all item categories used by the ritual price db.
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $OutFile) { $OutFile = Join-Path $root "poe2-ritual-icons.json" }

$exchangeTypes = @("Currency","Fragments","Abyss","UncutGems","LineageSupportGems","Essences","SoulCores","Idols","Runes","Ritual","Expedition","Delirium","Breach","Verisium","Forgemarks")
$stashTypes = @("UniqueWeapons","UniqueArmours","UniqueAccessories","UniqueFlasks","UniqueCharms","UniqueJewels","UniqueSanctumRelics","UniqueTablets","PrecursorTablets")

$headers = @{ "User-Agent" = "poe2-toolkit/1.0 (personal tool)" }
$base = "https://poe.ninja/poe2/api/economy/"
$byName = @{}
$errors = New-Object System.Collections.ArrayList

foreach ($type in ($exchangeTypes + $stashTypes)) {
    $isStash = $stashTypes -contains $type
    if ($isStash) {
        $url = $base + "stash/current/item/overview?league=" + [uri]::EscapeDataString($League) + "&type=" + $type
    } else {
        $url = $base + "exchange/current/overview?league=" + [uri]::EscapeDataString($League) + "&type=" + $type
    }
    try { $data = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 30 }
    catch { [void]$errors.Add("$type : $($_.Exception.Message)"); continue }

    if ($isStash) {
        foreach ($line in @($data.lines)) {
            if (-not $line.name -or -not $line.icon) { continue }
            $key = ([string]$line.name).Trim().ToLowerInvariant()
            if (-not $byName.ContainsKey($key)) { $byName[$key] = [string]$line.icon }
        }
    } else {
        $itemById = @{}
        foreach ($it in @($data.items)) { $itemById[[string]$it.id] = $it }
        foreach ($line in @($data.lines)) {
            $it = $itemById[[string]$line.id]
            if (-not $it -or -not $it.name -or -not $it.image) { continue }
            $key = ([string]$it.name).Trim().ToLowerInvariant()
            if (-not $byName.ContainsKey($key)) { $byName[$key] = [string]$it.image }
        }
    }
    Write-Host ("{0}: total {1}" -f $type, $byName.Count)
}

$out = [pscustomobject]@{
    League = $League
    Generated = (Get-Date).ToString("s")
    Count = $byName.Count
    Icons = $byName
}
$out | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutFile -Encoding UTF8
if ($errors.Count -gt 0) { Write-Host ("category failures: " + $errors.Count) }
Write-Host ("saved {0} icons -> {1}" -f $byName.Count, $OutFile)
