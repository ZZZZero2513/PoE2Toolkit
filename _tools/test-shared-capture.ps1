$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$code=Get-Content ./poe2-toolkit.ps1 -Raw -Encoding UTF8
. ([scriptblock]::Create($code.Substring(0,$code.IndexOf('# ---------- self test ----------')))) -Demo
$Demo=$false
$script:shots=0
$script:checks=0
$script:wellChecks=0
$script:stashAuto=$true
$script:ritEnabled=$false
$script:active=$true
function Get-GameWindow { [IntPtr]1 }
function Test-AutoCapture { $script:active }
function Get-GameWindowShot {
    $script:shots++
    @{Bmp=[Drawing.Bitmap]::new(80,80);Rect=[Drawing.Rectangle]::new(0,0,80,80)}
}
function Show-StashFrame($shot,$result) {
    $script:checks++
    if ($shot.Bmp.Width -ne 80 -or $result.State.Open) {throw 'Invalid worker result'}
}
function Wait-StashTest {
    $t=[datetime]::UtcNow.AddSeconds(10)
    while ($script:ocrActive) {
        if ([datetime]::UtcNow -gt $t) {throw 'Worker timeout'}
        Receive-OcrWork
        Start-Sleep -Milliseconds 10
    }
}
function Update-WellWatch($game,$shot) {}
function Reset-WellWatch {}
Update-RitualWatch -Scheduled
Wait-StashTest
if ($script:shots -ne 1 -or $script:checks -ne 1) {throw 'Shared frame missed'}
Update-RitualWatch -Scheduled
Wait-StashTest
if ($script:shots -ne 2 -or $script:checks -ne 1) {throw 'Stash throttle missed'}
$script:active=$false
1..20|ForEach-Object { Update-RitualWatch -Scheduled }
if ($script:shots -ne 2) {throw 'Background capture'}
$script:active=$true
Update-RitualWatch -Scheduled
Wait-StashTest
if ($script:shots -ne 3 -or $script:checks -ne 2) {throw 'Resume'}
$shot=Get-GameWindowShot
Update-StashScan $true -Frame $shot
Wait-StashTest
if ($shot.Bmp.Width -ne 80 -or $script:shots -ne 4) {throw 'Borrowed frame disposed or duplicated'}
$shot.Bmp.Dispose()
Update-StashScan $false
Wait-StashTest
if ($script:shots -ne 5 -or $script:checks -ne 4) {throw 'Manual scan'}
'Shared frames, throttle, pause, resume and manual scan passed'

Stop-OcrWork
$script:form.Dispose()
