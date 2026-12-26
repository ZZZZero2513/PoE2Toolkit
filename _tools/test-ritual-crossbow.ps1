param([string]$BeforeImage)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/test-zh-ui.ps1"
Load-OverlayPrices $false
[void][TK.RitIcons]::Load((Resolve-Path _tools/poe2-ritual-thumbs.bin.gz))
foreach ($file in $BeforeImage) {
    $b=[Drawing.Bitmap]::FromFile($file)
    $w=$b.Width;$h=$b.Height
    $lock=$b.LockBits([Drawing.Rectangle]::new(0,0,$w,$h),'ReadOnly','Format24bppRgb')
    try {
        $lum=[TK.RitGrid]::Luma($lock.Scan0,$lock.Stride,$w,$h)
        $g=[TK.RitGrid]::DetectGrid($lum,$w,$h)
        if (!$g -or $g[4] -ne 12) {throw 'Missing grid'}
        if ($g[5] -ne 10 -or [math]::Abs($g[1]+10*$g[3]-1057) -gt 2) {throw "Grid drift $g"}
        $occ=-join [TK.RitGrid]::Occupancy($lum,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5])
        # Simulate the dark blue gaps being marked empty by the initial luma pass.
        foreach ($index in 28,52,77,89) {$occ=$occ.Remove($index,1).Insert($index,'0')}
        $result=[TK.RitIcons]::ScanGrid($lock.Scan0,$lock.Stride,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5],$occ)
        foreach ($weapon in '3,0,4,3,gatecrasher','4,4,5,7,mist whisper') {
            if ($result -notmatch ("(?m)^"+$weapon+",0\.[5-9]")) {throw "Missing weapon $weapon"}
        }
        if ($result -match "(?m)^(3,[123]|4,[0123567]|5,[4567]),") {throw 'Weapon split into individual cells'}
        'Both crossbows matched'
    } finally {$b.UnlockBits($lock);$b.Dispose()}
}
