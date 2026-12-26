param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
$script:expReader=$null
if ($Screenshot) {
    $b=[Drawing.Bitmap]::FromFile($Screenshot)
    $crop=$b.Clone([Drawing.Rectangle]::new(0,0,777,997),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {$rows=@(Read-ExpeditionRows $crop)} finally {$crop.Dispose();$b.Dispose();Stop-ZhOcr}
} else {
    $lines=foreach ($t in '3x高增幅石','1x未切割的精魂寶石（等級19）','1x低工匠石','3x富豪石','2x崇高石') {
        [pscustomobject]@{Text=$t;X=300;Y=100;H=24}
    }
    $rows=@(Get-ZhRows $lines)
}
if (($rows.ZhKey -join ',') -ne "greater orb of augmentation,uncut spirit gem (level 19),lesser jeweller's orb,regal orb,exalted orb") {throw 'Unexpected items'}
if (($rows|ForEach-Object {$_.Count}) -join ',' -ne '3,1,1,3,2') {throw 'Counts'}
if ((Find-ZhItem '增幅石' -Approximate) -ne 'orb of augmentation') {throw 'Base tier'}
if ((Find-ZhItem '高工匠石' -Approximate) -ne "greater jeweller's orb") {throw 'High tier'}
foreach ($row in $rows) {
    $pr=$script:db[$row.ZhKey]
    if ($pr.Chaos -le 0) {throw $row.ZhKey}
    "$($row.ZhKey) $(Format-OverlayPrice @{Chaos=$pr.Chaos*$row.Count;Divine=$pr.Divine*$row.Count} 'Chaos')"
}
if ((Format-OverlayPrice @{Chaos=0.0041;Divine=0.00015} 'Chaos') -eq '0.00c') {throw 'Precision'}
