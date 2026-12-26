param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
if ($Screenshot) {
    $b=[Drawing.Bitmap]::FromFile($Screenshot)
    $crop=$b.Clone([Drawing.Rectangle]::new(11,43,777,997),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {$rows=@(Read-ExpeditionRows $crop)} finally {$crop.Dispose();$b.Dispose();Stop-ZhOcr}
} else {
    $lines=foreach ($t in '傅奇飾品','3x點金石','3x崇高石','2x蜕燮石','1x低保護符文','1x低重生符文','1x富豪石') {
        [pscustomobject]@{Text=$t;X=300;Y=100;H=24}
    }
    $rows=@(Get-ZhRows $lines)
}
if ($rows.Count -ne 7 -or !$rows[0].IsCategory -or $rows[0].ZhKey -or $rows[0].Item -ne '傳奇飾品') {throw 'Generic reward'}
if ($rows[3].Count -ne 2 -or $rows[3].ZhKey -ne 'orb of transmutation') {throw 'Transmutation count'}
foreach ($row in $rows[1..6]) {if ($script:db[$row.ZhKey].Chaos -le 0) {throw $row.Text}}
if ((Find-ZhItem '高蜕燮石' -Approximate) -ne 'greater orb of transmutation') {throw 'Tier'}
'6 priced and 1 generic OK'
