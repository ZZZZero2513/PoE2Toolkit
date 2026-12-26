param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
if ($Screenshot) {
    $b=[Drawing.Bitmap]::FromFile($Screenshot)
    $crop=$b.Clone([Drawing.Rectangle]::new(0,0,777,997),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {$rows=@(Read-ExpeditionRows $crop)} finally {$crop.Dispose();$b.Dispose();Stop-ZhOcr}
} else {
    $lines=foreach ($t in '1x迅捷合金','1x氟旋合金','1x點金石','1x延展合金','1x防護合金','1x適廳合金','2x符文合金') {
        [pscustomobject]@{Text=$t;X=300;Y=100;H=24}
    }
    $rows=@(Get-ZhRows $lines)
}
if (($rows.ZhKey -join ',') -ne 'swift alloy,cyclonic alloy,orb of alchemy,expansive alloy,protective alloy,adaptive alloy,runic alloy') {throw 'Alloy mismatch'}
if ((($rows|ForEach-Object {$_.Count}) -join ',') -ne '1,1,1,1,1,1,2') {throw 'Counts'}
foreach ($row in $rows) {if ($script:db[$row.ZhKey].Chaos -le 0) {throw $row.Item}}
if (Find-ZhItem '氟旋合金') {throw 'Exact search'}
if (Find-ZhItem '迅旋合金' -Approximate) {throw 'Ambiguous prefix'}
if (Find-ZhItem '氣旋合石' -Approximate) {throw 'Unrelated suffix'}
'7/7 matched, ambiguous alloy rejected'
