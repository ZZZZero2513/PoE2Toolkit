param([string]$Sword,[string]$Boots)
. .\_tools\test-zh-ui.ps1
foreach ($case in @(
    @{Path=$Sword;Lang='tw';Base='Two Hand Swords';Tiers='T9,T1,T8'},
    @{Path=$Boots;Lang='en';Base='Boots int';Tiers='T4,T5,T4'}
)) {
    if (!$case.Path) {continue}
    $b=[Drawing.Bitmap]::FromFile($case.Path)
    try {
        Reset-WellWatch
        $script:Language=$case.Lang
        $shot=@{Bmp=$b;Rect=@{Left=0;Top=0}}
        Update-WellWatch 1 $shot
        Update-WellWatch 1 $shot
        $script:wellInfo.Text
        if (!$script:wellOverlay.Visible -or ($script:wellLabels.Text -join ',') -ne $case.Tiers -or !$script:wellInfo.Text.StartsWith($case.Base)) {throw $case.Base}
        $rows=@(Read-WellChoices $b Auto $case.Lang)
        foreach($width in 1920,3840) {
            $scaled=[Drawing.Bitmap]::new($b,$width,[int]($width*9/16))
            try {
                $type=Resolve-WellEquipment $rows $scaled
                if ($type -ne $case.Base) {throw "$width $type"}
            } finally {$scaled.Dispose()}
        }
        $g=[Drawing.Graphics]::FromImage($b)
        $g.FillRectangle([Drawing.Brushes]::DarkRed,766,349,140,280)
        $g.Dispose()
        $null=Resolve-WellEquipment $rows $b
        if($rows[0].Tier -ne '?') {throw 'Missing artwork assigned a tier'}
    } finally {$b.Dispose();Stop-ZhOcr}
}
