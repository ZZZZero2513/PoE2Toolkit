$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
. "$PSScriptRoot/english-source.ps1"
$code=Get-EnglishSource (Resolve-Path ./poe2-toolkit.ps1)
. ([scriptblock]::Create($code.Substring(0,$code.IndexOf('# ---------- self test ----------')))) -Demo
if (($script:tabs.TabPages.Text -join ',') -ne 'AutoPot,Economy,Ritual,Expedition,Army,Stash,Souls,Settings') {throw 'Navigation changed'}
function Check-Control($c) {
    if ($c -is [Windows.Forms.ComboBox]) {foreach ($entry in $c.Items) {if ("$entry" -match '[\p{IsCJKUnifiedIdeographs}]') {throw "$entry"}}}
    if ($c.Text -match '[\p{IsCJKUnifiedIdeographs}]') {throw $c.Text}
    if ($c -is [Windows.Forms.Button] -and [Windows.Forms.TextRenderer]::MeasureText($c.Text,$c.Font).Width -gt $c.Width) {"Overflow $($c.Text) $($c.Width)"}
    foreach ($child in $c.Controls) {Check-Control $child}
}
$script:tabs.TabPages | ForEach-Object { $_.Text; Check-Control $_ }
foreach ($size in '1280x720','1366x768','1920x1080','1920x1200','2560x1440','3440x1440','3840x2160') {
    $w,$h=$size.Split('x')
    $area=[Drawing.Rectangle]::new(0,0,[int]$w,([int]$h-40))
    Fit-ToolkitWindow $area
    if (!$area.Contains($script:form.Bounds)) {throw "Window exceeds $size"}
}
Write-KitLog 'Authorization: Bearer TESTPRIVATE'
Write-KitLog '{"POESESSID":"TESTPRIVATE.2","access_token":"TESTPRIVATE"}'
Write-KitLog 'diagnostic-marker'
$file=Join-Path $env:LOCALAPPDATA debug.txt
Export-ToolkitDebugLog $file
$data=Get-Content $file -Raw
if ($data -match 'TESTPRIVATE' -or $data -notmatch 'diagnostic-marker' -or $data -notmatch 'English UI=True') {throw 'Check export'}
$script:form.Dispose()
'English UI, sizing and export passed'
