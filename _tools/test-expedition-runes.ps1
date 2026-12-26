param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
$expected=@{'减保護符文'='warding rune of annihilation';'高充能符文'='greater charging rune';'高保護符文'='greater ward rune';'低保護符文'='lesser ward rune'}
foreach ($name in $expected.Keys) {
    if ((Find-ZhItem $name -Approximate) -ne $expected[$name]) {throw "Wrong rune $name"}
}
if (Find-ZhItem '减保護符文') {throw 'Unexpected exact match'}
if ($Screenshot) {
    $b=[Drawing.Bitmap]::FromFile($Screenshot)
    $crop=$b.Clone([Drawing.Rectangle]::new(11,43,777,997),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {$rows=@(Read-ExpeditionRows $crop)} finally {$crop.Dispose();$b.Dispose();Stop-ZhOcr}
    if ($rows.Count -ne 11 -or $rows[2].ZhKey -ne 'warding rune of annihilation' -or $rows[9].ZhKey -ne 'greater charging rune' -or $rows[10].ZhKey -ne 'greater ward rune') {throw 'Unexpected rows'}
    foreach ($r in $rows) {
        if (!$r.ZhKey -or $script:db[$r.ZhKey].Chaos -le 0 -or $r.Count -ne 1) {throw "Missing price $($r.Text)"}
        "$($r.ZhKey) $($script:db[$r.ZhKey].Chaos)"
    }
}
'Runes OK'
