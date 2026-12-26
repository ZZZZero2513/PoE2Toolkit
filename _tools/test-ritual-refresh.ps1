$ErrorActionPreference='Stop'
. "$PSScriptRoot\test-zh-ui.ps1"
function Assert-State($ok,$reason) { if (!$ok) { throw $reason } }
function Hide-RitualOverlay {}
function Show-RitualOverlay {}
function Scan-Ritual([switch]$Automatic,$Frame) {
    Assert-State $Automatic 'Automatic scan requested manual hover'
    $script:scans++
    $script:ritSig=$sigNow
    $script:ritLastSig=$null
    $script:ritRebase=$false
    $script:ritGroups=@(@{C0=0;C1=0;R0=0;R1=0},@{C0=1;C1=1;R0=0;R1=0})
}
$script:db=@{dummy=1}
$script:ritCols=12
$script:scans=0
$a=[double[]]::new(67*120)
$a[0]=40;$a[1]=24;$a[67]=50;$a[68]=27
$b=$a.Clone();$b[0]=90
$c=$b.Clone();$c[67]=0;$c[68]=0
Update-RitualRewards $a $false
Assert-State ($scans -eq 0) 'Transient frame'
Update-RitualRewards $a $false
Assert-State ($scans -eq 1) 'Initial open'
1..4|ForEach-Object {Update-RitualRewards $a $false}
Assert-State ($scans -eq 1) 'Repeat scan'
Update-RitualRewards $b $true
Update-RitualRewards $b $true
Assert-State ($scans -eq 1) 'Defer mode'
Update-RitualRewards $b $false
Update-RitualRewards $b $false
Assert-State ($scans -eq 2) 'Small reroll'
Update-RitualRewards $c $false
Update-RitualRewards $c $false
Assert-State ($scans -eq 2 -and $ritGroups.Count -eq 1 -and $ritGroups[0].C0 -eq 0) 'Purchase'
Clear-Ritual
1..3 | ForEach-Object {Update-RitualRewards $c $false}
Assert-State ($scans -eq 2 -and !$ritGroups.Count) 'Clear'
1..2 | ForEach-Object {Update-RitualRewards $a $false}
Assert-State ($scans -eq 3) 'Refresh after clear'
$d=[double[]]::new(67*96)
1..2|ForEach-Object {Update-RitualRewards $d $false}
Assert-State ($scans -eq 4) 'Layout changed'
'Ritual refresh checks passed'
$script:ritSig=$null
$script:ritLastSig=$null
1..4|ForEach-Object {Update-RitualFrame $a $false $true}
Assert-State ($scans -eq 5) 'Initial scan with pointer in grid'
1..3|ForEach-Object {Update-RitualFrame $a $false $false}
Assert-State ($scans -eq 6) 'Unobstructed follow-up'
1..3|ForEach-Object {Update-RitualFrame $b $false $false}
Assert-State ($scans -eq 7) 'Reroll after hover'
'Automatic Ritual checks passed'
1..3 | ForEach-Object {
    $script:ritRebase=$false
    Update-RitualRetry 0 '110'
    Assert-State ($script:ritRebase -eq ($_ -le 2)) 'Retry bound'
}
Clear-Ritual
Assert-State (!$script:ritRebase -and !$script:ritEmptyRetries) 'Cancel retry'
'Retry checks passed'
$script:ritSig=$a
$script:ritLastSig=$a
$script:ritGroups=@(@{C0=0;C1=0;R0=0;R1=0})
$script:hidden=0
function Hide-RitualOverlay { $script:hidden++ }
$reroll=$a.Clone()
2..8 | ForEach-Object { $reroll[67*$_]=50 }
Update-RitualFrame $reroll $false $false
Assert-State ($hidden -eq 0 -and $scans -eq 7 -and $ritGroups.Count) 'Flash on animation'
1..2 | ForEach-Object { Update-RitualFrame $a $false $false }
Assert-State ($hidden -eq 0 -and $scans -eq 7) 'Transient change caused scan'
Update-RitualFrame $reroll $false $false
Update-RitualFrame $reroll $false $false
Assert-State ($scans -eq 8 -and !$hidden) 'Confirmed reroll'
foreach ($scale in 0.75,1,1.5) {
    $win=[Drawing.Rectangle]::new(-1920,50,2560*$scale,1440*$scale)
    $script:ritRect=[Drawing.Rectangle]::new(($win.X+412*$scale),($win.Y+355*$scale),(839*$scale),(703*$scale))
    $grid=@((405*$scale),(355*$scale),(851*$scale/12),(70.25*$scale),12,10)
    Assert-State (Test-RitualBounds $grid $win) 'Jitter caused layout reset'
    $grid[0]-=$grid[2]
    Assert-State (!(Test-RitualBounds $grid $win)) 'Accepted one-column shift'
}
'Fast reroll passed'
