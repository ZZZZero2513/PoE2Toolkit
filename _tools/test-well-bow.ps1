param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
foreach($t in '附加3至57閃電傷害','Adds 1 to 55 Lightning Damage','Adds 3 to 60 Lightning Damage') {
    if ((Get-WellTier $t Bows) -ne 'T6') {throw $t}
}
if ((Get-WellTier '附加4至57閃電傷害' Bows) -ne '?') {throw 'Invalid minimum'}
if (!$Screenshot) {return}
$b=[Drawing.Bitmap]::FromFile($Screenshot)
try {
    foreach($w in 1920,2560,3840) {
        $scaled=[Drawing.Bitmap]::new($b,$w,[int]($w*9/16))
        try {if (!(Test-WellBowIcon $scaled)) {throw "Bow icon $w"}} finally {$scaled.Dispose()}
    }
    $c=@(Read-WellChoices $b Auto tw)
    $null=Resolve-WellEquipment $c
    if ($c[0].Tier -ne '?') {throw 'Ambiguous without icon'}
    $script:Language='tw'
    $shot=@{Bmp=$b;Rect=@{Left=0;Top=0}}
    Update-WellWatch 1 $shot
    Update-WellWatch 1 $shot
    $script:wellInfo.Text
    if (!$script:wellOverlay.Visible -or ($script:wellLabels.Text -join ',') -ne 'T6,T1,T6' -or $script:wellInfo.Text -notmatch 'Bows') {throw 'Bow overlay'}
    $g=[Drawing.Graphics]::FromImage($b)
    $g.FillRectangle([Drawing.Brushes]::DarkRed,768,360,136,260)
    $g.FillRectangle([Drawing.Brushes]::Silver,830,370,12,240)
    $g.Dispose()
    if (Test-WellBowIcon $b) {throw 'Solid weapon classified as bow'}
} finally {$b.Dispose();Stop-ZhOcr}
