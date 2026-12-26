param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$slots=$script:stashAnchors['DELIRIUM']
if ($slots.Count -ne 29) {throw 'Slot count'}
$numbers=($slots|ForEach-Object {"$($_[0]),$($_[1]),1"}) -join "`n"
$items=@(Get-StashAnchoredItems ($numbers+"`n418,494,999`n123,446,2") 1 $slots -FixedOnly)
if ($items.Count -ne 29 -or ($items|Measure-Object Count -Sum).Sum -ne 29 -or @($items|Where-Object {!$_.Price}).Count) {throw 'Mapping, center slots or duplicates'}
'All 29 slots have prices'
if (!$Screenshot) {return}
$src=[Drawing.Bitmap]::FromFile($Screenshot)
$b=[Drawing.Bitmap]::new(2560,1440)
$g=[Drawing.Graphics]::FromImage($b)
$g.DrawImageUnscaled($src,0,0)
$g.FillRectangle([Drawing.Brushes]::Black,0,120,890,53)
$g.Dispose();$src.Dispose()
try {
 foreach ($w in 2560,1920,3840,3440,2304) {
    $h=switch($w){3440 {1440} 2304 {1440} default {[int]($w*9/16)}}
    $c=[Drawing.Bitmap]::new($w,$h)
    $g=[Drawing.Graphics]::FromImage($c)
    $g.DrawImage($b,0,0,[int]($h*16/9),$h)
    $g.Dispose()
    try {
        $st=Get-StashScreenState $c
        if ($st.Tab -ne 'Delirium' -or $st.Language -ne 'tw') {throw "Layout $w"}
        $sc=$h/1440.0
        $nums=Read-StashNumbers $c $sc 'DELIRIUM' $st.Language
        $items=@(Get-StashAnchoredItems $nums $sc $slots -FixedOnly)
        $counts=@{}
        foreach ($it in $items) { $counts[$it.Name]=$it.Count }
        $observed=foreach ($slot in $slots) {[int]$counts[$slot[2]]}
        if (($observed -join ',') -ne '0,0,0,26,37,21,18,15,3,2,0,0,1,2,2,0,26,7,7,3,2,1,0,0,0,0,2,0,1') {throw "$w $observed"}
        $script:stashLanguage='tw'
        Show-StashResult $items 'Delirium'
        "$w $($items.Count) stacks $(($items|Measure-Object Count -Sum).Sum) items $script:stashOvText"
    } finally {$c.Dispose()}
 }
} finally {$b.Dispose(); Stop-ZhOcr}
