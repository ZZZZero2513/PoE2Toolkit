. .\_tools\test-zh-ui.ps1
$b=[Drawing.Bitmap]::new(2560,1440)
$g=[Drawing.Graphics]::FromImage($b)
try {
    $script:wayMisses=0
    $script:wayResults=@('saved')
    foreach ($expected in 'hold','hold','hide') {
        if ((Get-WaystoneVisibility $b) -ne $expected) {throw 'Transient miss'}
    }


    foreach ($y in 263,350) { $g.FillRectangle([Drawing.Brushes]::White,90,$y,730,5) }
    $script:wayPageId=Get-WaystonePageId $b 1.0
    if ((Get-WaystoneVisibility $b) -ne 'show') {throw 'Restore'}
    $g.FillRectangle([Drawing.Brushes]::White,305,416,20,25)
    if ((Get-WaystoneVisibility $b) -ne 'hold' -or (Get-WaystoneVisibility $b) -ne 'hide') {throw 'Page change'}
    $g.Clear([Drawing.Color]::Black)
    $g.FillRectangle([Drawing.Brushes]::Green,37,850,5,140)
    1..5|ForEach-Object { if ((Get-WaystoneVisibility $b) -ne 'hold') {throw 'Tooltip'} }
    if ($script:wayResults[0] -ne 'saved') {throw 'Lost results'}
    Clear-Waystone
    if ($script:wayResults.Count) {throw 'Manual clear'}
    'Overlay tests OK'
} finally {$g.Dispose();$b.Dispose()}
