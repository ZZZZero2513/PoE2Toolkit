param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
foreach ($text in '無法對你造成腐化之血','Corrupted Blood cannot be inflicted on you') {
    if ((Get-WellTier $text 'Boots_dex') -ne '固定') {throw "Missing fixed effect $text"}
    if ((Get-WellTier $text 'Gloves_dex') -ne '?') {throw 'Wrong equipment'}
}
if ((Get-WellTier '無法對你造成' 'Boots_dex') -ne '?') {throw 'Partial name'}
if (!$Screenshot) {return}
$src=[Drawing.Bitmap]::FromFile($Screenshot)
$b=[Drawing.Bitmap]::new(2560,1440)
$g=[Drawing.Graphics]::FromImage($b)
$g.DrawImageUnscaled($src,439,214)
$g.Dispose()
$src.Dispose()
try {
    $choices=@(Read-WellChoices $b 'Auto' 'tw')
    Resolve-WellEquipment $choices
    $choices|Format-Table
    if (($choices.Tier -join ',') -ne 'T5,固定,T4') {throw 'Wrong boot choices'}
} finally {$b.Dispose();Stop-ZhOcr}
