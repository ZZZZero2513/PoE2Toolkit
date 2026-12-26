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
        if (!$g -or [Math]::Abs($g[0]-410) -gt 5 -or [Math]::Abs($g[1]-355) -gt 3 -or $g[4] -ne 12 -or $g[5] -ne 10) {throw "Grid shifted $g"}
        $frame=[TK.RitGrid]::WatchLuma($lock.Scan0,$lock.Stride,$w,$h)
        for ($i=0;$i -lt 100;$i++) {
            $next=[TK.RitGrid]::WatchLuma($lock.Scan0,$lock.Stride,$w,$h)
            if (![object]::ReferenceEquals($frame,$next)) {throw 'Frame buffer churn'}
            if (![TK.RitGrid]::IsDeferMode($lock.Scan0,$lock.Stride,$w,$h,$g[0],$g[1],$g[2],$g[3])) {throw 'Missed defer'}
        }
        $Demo=$false
        $script:ritEnabled=$true
        $script:ritSig=@(1);$script:ritGroups=@('old')
        $script:ritRect=[Drawing.Rectangle]::new(411,355,840,702)
        $script:ritOverlay=[pscustomobject]@{Visible=$true}
        function Get-GameWindow { [IntPtr]1 }
        function Get-GameWindowShot { @{Bmp=[Drawing.Bitmap]::FromFile($BeforeImage);Rect=[Drawing.Rectangle]::new(0,0,$w,$h)} }
        function Hide-RitualOverlay { $script:ritOverlay.Visible=$false }
        function Show-RitualOverlay { $script:ritOverlay.Visible=$true }
        function Update-WellWatch {}
        function Reset-WellWatch {}
        Update-RitualWatch
        if (!$script:ritAltarOpen -or !$script:ritOverlay.Visible -or $script:ritGroups[0] -ne 'old' -or $script:ritRect.X -ne 411) {throw 'Defer lost or moved labels'}
        Clear-Ritual
        Update-RitualWatch
        if ($script:ritOverlay.Visible) {throw 'Defer ignored F9'}
        $script:ritRect=[Drawing.Rectangle]::new(339,355,842,702)
        $script:ritGroups=@('wrong')
        $script:ritSig=@(1)
        $script:ritOverlay.Visible=$true
        Update-RitualWatch
        if ($script:ritGroups.Count -or $script:ritRect.X -lt 405) {throw 'Kept shifted scan'}
        Update-RitualWatch
        if (!$script:ritJob -or $script:ritOverlay.Visible) {throw 'Expected background scan'}
        $deadline=[datetime]::UtcNow.AddSeconds(10)
        while ($script:ritJob -and [datetime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 40
            Update-RitualWatch
        }
        if (!$script:ritOverlay.Visible -or !$script:ritGroups.Count -or $script:ritRect.X -lt 405) {throw 'Rescan did not restore labels'}
        Suspend-RitualPrices
        if ($script:ritGroups.Count -or $script:ritSig) {throw 'Stale prices'}
        "Deferred grid $g and 100 frame checks passed"
    } finally {$b.UnlockBits($lock);$b.Dispose()}
}
