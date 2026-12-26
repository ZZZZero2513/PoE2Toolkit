param([string]$BeforeImage,[string]$AfterImage)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/test-zh-ui.ps1"
Load-OverlayPrices $false
[void][TK.RitIcons]::Load((Resolve-Path _tools/poe2-ritual-thumbs.bin.gz))
$previous=$null
foreach ($file in $BeforeImage,$AfterImage) {
    $b=[Drawing.Bitmap]::FromFile($file)
    $w=$b.Width;$h=$b.Height
    $lock=$b.LockBits([Drawing.Rectangle]::new(0,0,$w,$h),'ReadOnly','Format24bppRgb')
    try {
        $lum=[TK.RitGrid]::Luma($lock.Scan0,$lock.Stride,$w,$h)
        $g=[TK.RitGrid]::DetectGrid($lum,$w,$h)
        if (!$g -or $g[4] -ne 12) {throw 'Missing grid'}
        $sig=[TK.RitGrid]::CellSig($lock.Scan0,$lock.Stride,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5])
        if ($previous) {
            $diff=[TK.RitGrid]::SigDiff($previous,$sig)
            if (!$diff[1]) {throw 'Missed reroll'}
            "Replaced $($diff[1]), hover $($diff[2])"
        }
        $previous=$sig
        $occ=-join [TK.RitGrid]::Occupancy($lum,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5])
        $sw=[Diagnostics.Stopwatch]::StartNew()
        $result=[TK.RitIcons]::ScanGrid($lock.Scan0,$lock.Stride,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5],$occ)
        $sw.Stop()
        if (!$result) {throw 'No matches'}
        $hash=[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($result)))
        "$($sw.ElapsedMilliseconds) ms $hash"
    } finally {$b.UnlockBits($lock);$b.Dispose()}
}

