$ErrorActionPreference='Stop'
. "$PSScriptRoot/test-zh-ui.ps1"
$bits=[TK.StashVision].GetField('TBits','Static,NonPublic').GetValue($null)
$b=[Drawing.Bitmap]::new(1000,1440)
function Set-Digit([int]$x,[int]$digit) {
    for ($i=0;$i -lt 120;$i++) {
        $color=if ($digit -ge 0 -and $bits[$digit][$i]) {[Drawing.Color]::White} else {[Drawing.Color]::Black}
        $b.SetPixel(($x+$i%10),(250+[math]::Floor($i/10)),$color)
    }
}
function Check-Frame {
    $r=Read-InteractiveOcr $b -Header
    if (!$r) {Get-Content "$settingsDir/toolkit.log" -Tail 5;throw 'Worker failed'}
    $full=Read-StashNumbers $b 1 $r.State.Tab $r.State.Language
    if ($r.Numbers -cne $full) {throw "Incremental mismatch $($r.Numbers) vs $full"}
    return $r
}
try {
    function Get-StashScreenState($bmp) { @{Open=$true;Tab='RITUAL';Language='en'} }
    Set-Digit 90 2
    Set-Digit 320 8
    $first=Check-Frame
    if ($first.Matched -ne 2 -or $first.Numbers -notmatch '320,250,8') {throw "Missing digits $($first.Numbers)"}
    $same=Check-Frame
    if ($same.Matched -or $same.Components -or $same.Reused -ne 2) {throw 'Repeated work'}
    $b.SetPixel(80,268,[Drawing.Color]::Red)
    $icon=Check-Frame
    if ($icon.Matched -ne 1 -or $icon.Components -or $icon.Icons['90,250'] -eq $first.Icons['90,250']) {throw 'Icon-only change'}
    $script:stashLearned=@{('RITUAL|'+$icon.Icons['90,250'])='Test'}
    function Get-Price($name) { @{Chaos=$script:rate} }
    foreach ($rate in 2,5) {
        $rows=@(Resolve-StashLearned $icon RITUAL)
        if ($rows[0].Total -ne 2*$script:rate -or !$icon.Items[0].Generic) {throw 'Cached price or mutated row'}
    }
    function Show-StashResult($items,$label) { $script:draws++; $script:value=$items[0].Total }
    $script:draws=0
    Update-StashTotals $icon RITUAL Ritual
    Update-StashTotals (Check-Frame) RITUAL Ritual
    if ($script:draws -ne 1 -or $script:value -ne 10) {throw 'Unchanged stash redrawn'}
    Load-OverlayPrices $false
    $rate=3
    Update-StashTotals (Check-Frame) RITUAL Ritual
    if ($script:draws -ne 2 -or $script:value -ne 6) {throw 'Price refresh ignored'}
    Set-Digit 90 3
    $partial=Check-Frame
    if ($partial.Reused -ne 1 -or !$partial.Components -or $partial.Matched) {throw 'Partial count change'}
    Set-Digit 102 4
    $null=Check-Frame
    foreach ($x in 99,100,101,102,103,104) {$b.SetPixel($x,257,[Drawing.Color]::White)}
    $null=Check-Frame
    Set-Digit 90 -1
    Set-Digit 100 -1
    Set-Digit 102 -1
    $removed=Check-Frame
    if ($removed.Icons.Count -ne 1 -or $removed.Numbers -match '90,250') {throw 'Stale item'}
    foreach ($tabName in 'RITUAL','BREACH','CURRENCY') {
        $null=Read-StashNumbers $b 1 $tabName en -Incremental
        if (![TK.StashVision]::ChangedComponents) {throw 'Stale tab'}
    }
    $null=Read-StashNumbers $b 1 CURRENCY tw -Incremental
    if (![TK.StashVision]::ChangedComponents) {throw 'Stale language'}
    'Stash worker, unchanged, icon-only, repricing, count edits, merge, removal and tab checks passed'
} finally {Stop-OcrWork; $b.Dispose(); $script:form.Dispose()}

