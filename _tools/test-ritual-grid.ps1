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
        $result=[TK.RitIcons]::ScanGrid($lock.Scan0,$lock.Stride,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5],$occ)
        $expected=@('0,3,0,3,omen of amelioration','0,4,0,4,omen of dextral exaltation',
            '0,5,0,5,omen of the ancients','0,6,0,6,omen of greater exaltation',
            '0,7,1,8,darkray vectors','0,9,0,9,call of the brotherhood','1,9,1,9,omen of resurgence')
        foreach ($item in $expected) {
            if ($result -notmatch ("(?m)^"+[regex]::Escape($item)+",0\.[5-9]")) {throw "Missing $item"}
        }
        'All seven uncovered rewards matched'
    } finally {$b.UnlockBits($lock);$b.Dispose()}
}

