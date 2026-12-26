param([string]$Image)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/test-zh-ui.ps1"
$b=[Drawing.Bitmap]::FromFile($Image)
$rect=[Drawing.Rectangle]::new(0,0,$b.Width,$b.Height)
try {
    $rig=Read-InteractiveOcr $b -Army @{Mode='Scan';Rect=$rect}
    $units=@($rig.Cells | Where-Object {$_.Occ -and $_.Sig})
    if (!$units.Count) {throw 'No sampled cells'}
    $reserve=@($units|Where-Object {$_.Kind -eq 'R'})
    if (!$reserve.Count) {throw 'Need reserve rows'}
    $seen=[Collections.ArrayList]::new()
    [void]$seen.Add($reserve[0].Sig)
    $again=Read-InteractiveOcr $b -Army @{Mode='Scan';Rect=$rect;Seen=$seen;Units=$units}
    $first=@($again.Cells|Where-Object {$_.Duplicate})[0]
    if (!$first -or !$first.Similar.Contains($reserve[0].Sig)) {throw 'Duplicate matching failed'}
    $found=Read-InteractiveOcr $b -Army @{Mode='Reserve';Rect=$rect;Unit=$reserve[0];Threshold=0.87}
    if ($found.Found.Key -ne $reserve[0].Key) {throw 'Reserve match failed'}
    $map=Read-InteractiveOcr $b -Army @{Mode='Map';Rect=$rect;Units=$units;Threshold=0.87}
    if (!$map.Match.C2U.Count) {throw "Map failed $($map.Debug)"}
    $tooltip=Read-InteractiveOcr $b -Army @{Mode='Tooltip';Rect=$rect;X=500;Y=500}
    if (!$tooltip.ContainsKey('Info')) {throw 'Tooltip failed'}
    "Army sample, duplicate, reserve, $($map.Match.C2U.Count) mappings and tooltip worker checks passed"
} catch {Get-Content "$settingsDir/toolkit.log" -Tail 6;throw}
finally {Stop-OcrWork; $b.Dispose(); $script:form.Dispose()}
