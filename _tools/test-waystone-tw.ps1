. .\_tools\test-zh-ui.ps1
function Assert-WaystonePrice($r) {
    if (!$r.Ok) { throw $r.Error }
    $q=New-WaystoneQuery $r
    $q.Key
    if ($q.Key -ne 'way|t15|rare|iirx|pack15|rare19|eff13|drop55') {throw 'Waystone query mismatch'}
    $f=($q.Body|ConvertFrom-Json).query.filters.map_filters.filters
    if ($f.map_tier.max -ne 15 -or $f.map_tier.min -ne 15 -or $f.map_bonus.min -ne 55 -or $f.map_packsize.min -ne 15 -or $f.map_magic_monsters.min -ne 13 -or $f.map_rare_monsters.min -ne 19 -or $null -ne $f.map_iir) {throw 'Bad filters'}
}
$b=[Drawing.Bitmap]::FromFile("$PSScriptRoot\waystone-tw-test.png")
try {
    Assert-WaystonePrice (Read-TwWaystoneTooltip $b 510 1.0 1)
} finally { $b.Dispose(); Stop-ZhOcr }

$b=[Drawing.Bitmap]::new(300,150)
try {
    $header=[pscustomobject]@{Text='換界石';X=50;Y=5;W=90;H=25}
    $tier=[pscustomobject]@{Text='（階級 16）';X=142;Y=5;W=95;H=25}
    $stat=[pscustomobject]@{Text='物品稀有度：+27%';X=65;Y=65;W=160;H=20}
    $g=[Drawing.Graphics]::FromImage($b)
    $g.Clear([Drawing.Color]::White)
    $r=Resolve-TwWaystoneTooltip @($header,$tier) $b
    if (!$r.Ok -or $r.Rarity -ne 'normal' -or $r.Tier -ne 16) {throw 'Normal tier'}
    $g.Clear([Drawing.Color]::Blue)
    $r=Resolve-TwWaystoneTooltip @($header,$tier,$stat) $b
    if (!$r.Ok -or $r.Rarity -ne 'magic' -or $r.Iir -ne 27) {throw ('Magic rarity '+($r|ConvertTo-Json))}
    $stat.Text='物品稀有度：+427%'
    if ((Resolve-TwWaystoneTooltip @($header,$tier,$stat) $b).Ok) {throw 'Invalid percentage'}
    $tier.Text='（階級 99）'
    if ((Resolve-TwWaystoneTooltip @($header,$tier) $b).Ok) {throw 'Invalid tier'}
    $header.Text='Waystone (Tier 15)'
    $stat.Text='物品稀有度：+40%'
    $r=Resolve-TwWaystoneTooltip @($header,$stat) $b
    if (!$r.Ok -or $r.Tier -ne 15 -or $r.Iir -ne 40) {throw 'Mixed language tooltip'}
    $stat.Text='0.16c效能：+10.25c'
    if ((Resolve-TwWaystoneTooltip @($header,$stat) $b).Ok) {throw 'Covered modifier'}
    'Split header, normal, magic, mixed language and invalid values OK'
} finally { $g.Dispose(); $b.Dispose() }


