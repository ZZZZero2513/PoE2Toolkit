param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
foreach($n in 13,16,17) {
    $expected=if ($n -eq 17) {'T6'} else {'T7'}
    if ((Get-WellTier "+$n 點敏捷" 'Gloves_dex') -ne $expected) {throw 'DEX tier boundary'}
}
foreach($n in 2,3,4) {
    $expected=if ($n -eq 4) {'T7'} else {'T8'}
    if ((Get-WellTier "每個被擊殺的敵人，獲得${n}魔力" 'Gloves_dex') -ne $expected) {throw 'Mana tier boundary'}
    if ((Get-WellTier "Gain $n Mana per enemy killed" 'Gloves_dex') -ne $expected) {throw 'English mana tier boundary'}
}
if (!$Screenshot) {return}
$b=[Drawing.Bitmap]::FromFile($Screenshot)
try {
    $c=@(Read-WellChoices $b Auto tw)
    $null=Resolve-WellEquipment $c
    if ($c[0].Tier -ne '?') {throw 'Ambiguous without icon'}
    $null=Resolve-WellEquipment $c $b
    $c|Format-Table
    if (($c.Tier -join ',') -ne 'T7,T1,T8') {throw 'Glove tier detection'}
    $script:Language='tw'
    $shot=@{Bmp=$b;Rect=@{Left=0;Top=0}}
    Update-WellWatch 1 $shot
    Update-WellWatch 1 $shot
    if (($script:wellLabels.Text -join ',') -ne 'T7,T1,T8') {throw 'Automatic overlay'}
    $g=[Drawing.Graphics]::FromImage($b)
    foreach($y in 420,526) {$g.FillRectangle([Drawing.Brushes]::DarkRed,770,$y,132,34)}
    $g.Dispose()
    if (Test-WellLargeIcon $b) {throw 'Small icon misclassified'}
} finally {$b.Dispose();Stop-ZhOcr}
