param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
foreach ($n in 18,19,20,21,22) {
    $expected=if ($n -eq 18) {'T5'} elseif ($n -eq 22) {'T3'} else {'T4'}
    foreach ($text in "獲得等同於傷害$n%的額外冰冷傷害","獲得等同於傷害$n%的额外冰冷傷害","获得等同于伤害$n%的额外冰冷伤害","Gain $n% of Damage as Extra Cold Damage") {
        if ((Get-WellTier $text Wands) -ne $expected) {throw $text}
    }
}
foreach ($text in '獲得等同於傷害31%的額外冰冷傷害','獲得等同於傷害21的額外冰冷傷害','獲得等同於傷害2.1%的額外冰冷傷害') {
    if ((Get-WellTier $text Wands) -ne '?') {throw $text}
}
$count=0
foreach($group in $script:wellByStat.Values) {
    foreach($rows in $group.Values) {
        foreach($row in $rows) {
            if ((ConvertTo-WellKey $row[0]) -ne (ConvertTo-WellKey (ConvertTo-WellKey $row[0]))) {throw $row[0]}
            $count++
        }
    }
}
"Checked normalization of $count indexed entries"
if (!$Screenshot) {return}
$b=[Drawing.Bitmap]::FromFile($Screenshot)
try {
    $script:Language='tw'
    $shot=@{Bmp=$b;Rect=@{Left=0;Top=0}}
    Update-WellWatch 1 $shot
    Update-WellWatch 1 $shot
    if (!$script:wellOverlay.Visible -or ($script:wellLabels.Text -join ',') -ne 'T1,T3,T4' -or $script:wellInfo.Text -notmatch 'Wands') {throw $script:wellInfo.Text}
    $script:wellInfo.Text
} finally {$b.Dispose();Stop-ZhOcr}
