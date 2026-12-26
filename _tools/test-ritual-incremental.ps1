param([string]$BeforeImage,[string]$AfterImage)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/test-zh-ui.ps1"
Load-OverlayPrices $false
function Get-GameWindow { [IntPtr]1 }
function Get-GameWindowShot { @{Bmp=[Drawing.Bitmap]::FromFile($BeforeImage);Rect=[Drawing.Rectangle]::new(0,0,2560,1440)} }
function Show-RitualOverlay {}
function Hide-RitualOverlay {}
$script:ritEnabled=$true
Scan-Ritual -Automatic
if (!$script:ritJob) {throw 'Icon scan failed to dispatch'}
$job=$script:ritJob
Clear-Ritual
$null=Wait-RitualMatch $job.Task
Receive-RitualMatch $job.Sig @{Shot=@{Rect=$job.Window}}
if ($script:ritGroups.Count -or $script:ritJob) {throw 'Late result after F9'}
Scan-Ritual -Automatic
$job=$script:ritJob
$null=Wait-RitualMatch $job.Task
Receive-RitualMatch ([double[]]::new($job.Sig.Length)) @{Shot=@{Rect=$job.Window}}
if (!$job.Cancelled -or $script:ritGroups.Count) {throw 'Stale result after reroll'}
Scan-Ritual
if (!$script:ritGroups.Count) {throw 'Manual background scoring failed'}
function Measure-Grid($b,$g,[bool]$incremental) {
    $w=$b.Width;$h=$b.Height
    $lock=$b.LockBits([Drawing.Rectangle]::new(0,0,$w,$h),'ReadOnly','Format24bppRgb')
    try {
        $lum=[TK.RitGrid]::Luma($lock.Scan0,$lock.Stride,$w,$h)
        $occ=-join [TK.RitGrid]::Occupancy($lum,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5])
        $sw=[Diagnostics.Stopwatch]::StartNew()
        $result=[TK.RitIcons]::ScanGrid($lock.Scan0,$lock.Stride,$w,$h,$g[0],$g[1],$g[2],$g[3],12,$g[5],$occ,$incremental)
        $sw.Stop()
        if (!$result) {throw 'Empty result'}
        Write-Host "$($sw.ElapsedMilliseconds)ms matched=$([TK.RitIcons]::MatchedBlocks) reused=$([TK.RitIcons]::ReusedBlocks)"
        return $result
    } finally {$b.UnlockBits($lock)}
}
$b=[Drawing.Bitmap]::FromFile($BeforeImage)
$other=[Drawing.Bitmap]::FromFile($AfterImage)
try {
    $lock=$b.LockBits([Drawing.Rectangle]::new(0,0,$b.Width,$b.Height),'ReadOnly','Format24bppRgb')
    try {
        $lum=[TK.RitGrid]::Luma($lock.Scan0,$lock.Stride,$b.Width,$b.Height)
        $g=[TK.RitGrid]::DetectGrid($lum,$b.Width,$b.Height)
    } finally {$b.UnlockBits($lock)}
    $full=Measure-Grid $b $g $false
    $repeat=Measure-Grid $b $g $true
    if ($full -cne $repeat -or [TK.RitIcons]::MatchedBlocks -or ![TK.RitIcons]::ReusedBlocks) {throw 'Identical frame re-matched'}
    # A change away from the anchor of a multi-cell item must invalidate its footprint.
    $x=[int]($g[0]+4.5*$g[2]);$y=[int]($g[1]+2.5*$g[3])
    $b.SetPixel($x,$y,[Drawing.Color]::Magenta)
    $partial=Measure-Grid $b $g $true
    if (![TK.RitIcons]::MatchedBlocks -or ![TK.RitIcons]::ReusedBlocks) {throw 'Partial invalidation failed'}
    if ($partial -cne (Measure-Grid $b $g $false)) {throw 'Partial mismatch'}
    $reroll=Measure-Grid $other $g $true
    if ($reroll -cne (Measure-Grid $other $g $false)) {throw 'Reroll mismatch'}
    $g[0]+=1
    $null=Measure-Grid $other $g $true
    if ([TK.RitIcons]::ReusedBlocks) {throw 'Layout not invalidated'}
    Update-RitualPool
    $null=Measure-Grid $other $g $true
    if ([TK.RitIcons]::ReusedBlocks) {throw 'Price pool not invalidated'}
} finally {$b.Dispose();$other.Dispose()}
