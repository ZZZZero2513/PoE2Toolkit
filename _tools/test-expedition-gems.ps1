param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
$expected=@('Rain of Blades','Runic Infusion','Runic Extraction','Fist Of Kalguur','Wardbound Minions','Voltaic Barrier','Hollow Shell','Explosive Transmutation','Animus Splinters')
if ($Screenshot) {
    $src=[Drawing.Bitmap]::FromFile($Screenshot)
    $crop=$src.Clone([Drawing.Rectangle]::new(11,43,777,997),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {$rows=@(Read-ExpeditionRows $crop)} finally {$src.Dispose();$crop.Dispose();Stop-ZhOcr}
} else {
    $lines=foreach ($t in '1x斯卡沃的侵蝕符文','維里西姆堆','技能：刀刃之雨','輔助：符文灌注','輔助：符文提取','輔助：卡爾葛之拳','技能：戰縛召喚物','技能：伏打電盾','技能：空無披甲','技能：爆炸轉化','技能：意志斷片') {
        [pscustomobject]@{Text=$t;X=400;Y=230;H=24;W=165}
    }
    $rows=@(Get-ZhRows $lines)
}
if ($rows.Count -ne 11 -or !$rows[0].ZhKey -or !$rows[1].IsCategory) {throw 'Non-gem rewards'}
function Start-Trade2Worker {}
function Save-Trade2Queue {}
$script:tradeQueue.Clear()
foreach ($pass in 1,2) {
    for ($i=0;$i -lt 9;$i++) {
        $r=$rows[$i+2]
        $kind=if ($i -in 1,2,3) {'support'} else {'skill'}
        if ($r.Item -cne $expected[$i] -or $r.GemKind -ne $kind -or $r.GemLevel -ne 0) {throw $r.Text}
        $state=Get-Trade2GemPrice $r.GemKind $r.Item $r.GemLevel
        if ($state.Status -ne 'pending') {throw 'Queue'}
    }
}
if ($script:tradeQueue.Count -ne 9) {throw 'Duplicate queries'}
if ((ConvertFrom-TwGemRow '技能等級20：刀刃之雨' $rows[0]).GemLevel -ne 20) {throw 'Level'}
if ((ConvertFrom-TwGemRow '輔助：中毒 Ⅱ' $rows[0]).Item -ne 'Poison II') {throw 'Roman numeral'}
if ((ConvertFrom-TwGemRow '輔助：刀刃之雨' $rows[0]).GemKind) {throw 'Wrong type'}
if ((ConvertFrom-TwGemRow '技能：未知' $rows[0]).GemKind) {throw 'Unknown'}
if ((ConvertFrom-Poe2GemRow 'Skill Level 20: Rain of Blades').Level -ne 20) {throw 'English'}
foreach ($k in 'skill','support') {
    $prefix=if ($k -eq 'skill') {'技能：'} else {'輔助：'}
    foreach ($label in $script:twGemIndex[$k].Keys) {
        if ((ConvertFrom-TwGemRow ($prefix+$label) $rows[0]).Item -ne $script:twGemIndex[$k][$label]) {throw $label}
    }
    "$k $($script:twGemIndex[$k].Count)"
}
'9 unique gem searches across two passes OK'
