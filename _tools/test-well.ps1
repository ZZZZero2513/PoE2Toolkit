param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
if($script:wellData.Count -ne 52){throw 'Missing equipment types'}
$script:tabs.SelectedTab=$pageWell
if ($Screenshot) {
    $b=[Drawing.Bitmap]::FromFile($Screenshot)
    try {
        $choices=@(Read-WellChoices $b 'Body_Armours_dex' 'tw')
        $choices|Format-Table
        if (($choices.Tier -join ',') -ne 'T4,T8,T4') {throw 'Wrong choices'}
        function Get-GameWindow {return [IntPtr]1}
        function Get-GameWindowShot {return @{Bmp=$b.Clone();Rect=@{Left=0;Top=0}}}
        $script:Language='tw'
        $script:tabs.SelectedIndex=5
        $script:wellPicker.SelectedIndex=1
        if (!(Invoke-WellHotkey) -or $script:tabs.SelectedTab -ne $pageWell -or $script:wellBase -ne 'Auto') {throw 'Smart F7'}
        if ($script:wellInfo.Text -notmatch 'Body Armours dex') {throw $script:wellInfo.Text}
        if (($script:wellLabels.Text -join ',') -ne 'T4,T8,T4' -or !$script:wellOverlay.Visible) {throw $script:wellInfo.Text}
        if (($script:wellLabels.Top -join ',') -ne '36,144,252') {throw 'Badge placement'}
        $script:wellPicker.SelectedIndex=1
        if ($script:wellOverlay.Visible) {throw 'Stale overlay'}
        Reset-WellWatch
        $script:tabs.SelectedIndex=5
        $shot=@{Bmp=$b;Rect=@{Left=0;Top=0}}
        Update-WellWatch 1 $shot
        if (!$script:wellPending -or $script:wellOverlay.Visible) {throw 'Unstable frame'}
        Update-WellWatch 1 $shot
        if (!$script:wellOverlay.Visible -or $script:tabs.SelectedIndex -ne 5 -or ($script:wellLabels.Text -join ',') -ne 'T4,T8,T4') {throw 'Auto scan'}
        Clear-Well
        1..3|ForEach-Object {Update-WellWatch 1 $shot}
        if ($script:wellOverlay.Visible) {throw 'Repeated scan after F9'}
        $g=[Drawing.Graphics]::FromImage($b)
        $g.FillRectangle([Drawing.Brushes]::Black,754,914,165,33)
        $g.Dispose()
        Update-WellWatch 1 $shot
        if ($script:wellSignature -or $script:wellPending) {throw 'Missing third choice'}
        $b.Dispose()
        $b=[Drawing.Bitmap]::FromFile($Screenshot)
        $shot.Bmp=$b
        Update-WellWatch 1 $shot
        Update-WellWatch 1 $shot
        if (!$script:wellOverlay.Visible) {throw 'Reopen'}
        $g=[Drawing.Graphics]::FromImage($b)
        $g.FillRectangle([Drawing.Brushes]::Black,773,680,27,25)
        $g.Dispose()
        Update-WellWatch 1 $shot
        if ($script:wellOverlay.Visible -or !$script:wellPending) {throw 'Changed row'}
        Update-WellWatch 1 $shot
        if (!$script:wellOverlay.Visible) {throw 'Changed row rescan'}
        if ($script:wellLabels[0].Text -ne '-' -or !$script:wellInfo.Text.Contains('-    ')) {throw 'Missing unknown dash'}
        $g=[Drawing.Graphics]::FromImage($b)
        $g.Clear([Drawing.Color]::Black)
        $g.Dispose()
        Update-WellWatch 1 $shot
        if ($script:wellOverlay.Visible -or $script:wellSignature) {throw 'Panel closed'}
        'Automatic scan, change, suppression and clear OK'
    } finally {$b.Dispose();Stop-ZhOcr}
}
$actual=foreach($text in '+27 to Evasion Rating 24% increased Evasion Rating','+176 to maximum Life','+33 to Spirit','+27閃避值 增加39%閃避值','+225最大生命') {
    Get-WellTier $text 'Body_Armours_dex'
}
if (($actual -join ',') -ne 'T4,T4,T8,?,T1') {throw 'Tier boundaries'}
foreach($base in $script:wellKeys) { $null=Get-WellTier 'unknown' $base }
'Equipment data and tier checks OK'

$single=[pscustomobject]@{Text='+176 to maximum Life';Tier='?'}
$null=Resolve-WellEquipment @($single)
if ($single.Tier -ne '?') {throw 'Ambiguous tier'}
$rows=@(foreach ($t in '+27 to Evasion Rating 24% increased Evasion Rating','+33 to Spirit','+176 to maximum Life') {
    [pscustomobject]@{Text=$t;Tier='?'}
})
if ((Resolve-WellEquipment $rows) -ne 'Body Armours dex' -or ($rows.Tier -join ',') -ne 'T4,T8,T4') {throw 'English inference'}
'English inference and ambiguous tier OK'
