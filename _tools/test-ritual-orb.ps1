param([string]$Screenshot)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/test-zh-ui.ps1"
Load-OverlayPrices $false
[void][TK.RitIcons]::Load((Resolve-Path _tools/poe2-ritual-thumbs.bin.gz))
$b=[Drawing.Bitmap]::FromFile($Screenshot)
function Read-OrbCell($bmp,$x,$y,$side) {
    $lock=$bmp.LockBits([Drawing.Rectangle]::new(0,0,$bmp.Width,$bmp.Height),'ReadOnly','Format24bppRgb')
    try {[TK.RitIcons]::ScanGrid($lock.Scan0,$lock.Stride,$bmp.Width,$bmp.Height,$x,$y,$side,$side,1,1,'1')}
    finally {$bmp.UnlockBits($lock)}
}
try {
    foreach ($tier in 1,2,3) {
        $x=if ($tier -eq 1) {30} else {111}
        $cell=$b.Clone([Drawing.Rectangle]::new($x,18,70,70),$b.PixelFormat)
        try {
            # The supplied III slot is empty. Add the third stroke to the filled II fixture.
            if ($tier -eq 3) {
                $graphics=[Drawing.Graphics]::FromImage($cell)
                $graphics.FillRectangle([Drawing.Brushes]::White,48,48,2,14)
                $graphics.Dispose()
            }
            $expected=@('exalted orb','greater exalted orb','perfect exalted orb')[$tier-1]
            foreach ($side in 53,70,105) {
                $scaled=[Drawing.Bitmap]::new($cell,$side,$side)
                try {
                    $result=Read-OrbCell $scaled 0 0 $side
                    if (($result -split ',')[4] -ne $expected -or [double]($result -split ',')[5] -lt .5) {throw "$expected at $side -> $result"}
                    "$side $expected OK"
                } finally {$scaled.Dispose()}
            }
        } finally {$cell.Dispose()}
    }
} finally {$b.Dispose()}
