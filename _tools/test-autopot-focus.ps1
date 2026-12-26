# Run from the toolkit root in Windows PowerShell 5.1 -STA. No game or real keypresses.
$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$code=Get-Content .\poe2-toolkit.ps1 -Encoding UTF8 -Raw
$init=$code.Substring(0,$code.IndexOf('# ---------- self test ----------'))
. ([scriptblock]::Create($init)) -Demo
if ($script:hdrVer.Text -ne "v$script:toolkitVersion") {throw 'Header version mismatch'}
$width=[Windows.Forms.TextRenderer]::MeasureText($script:hdrVer.Text,$script:hdrVer.Font).Width
if ($width -gt $script:hdrVer.Width) {throw 'Header text clipped'}
Write-Host $script:hdrVer.Text $width 'px'
$body=(Get-Command Update-AutoPotTick).Definition
$body=$body.Replace('[TK.Mem]::ReadStats($script:apHandle, $script:apBase)','$script:fakeStats')
$body=$body.Replace('[RW.U]::GetForegroundWindow()','[IntPtr]1')
$body=$body.Replace('[void][RW.U]::GetWindowThreadProcessId($fg, [ref]$fgpid)','$fgpid = $script:fakePid')
$body=$body.Replace('[TK.Mem]::SendVk([byte]$vk)','$script:presses++')
if ($body -match 'SendVk|ReadStats|GetForegroundWindow|GetWindowThreadProcessId') {throw 'Unmocked dependencies'}
$tick=[scriptblock]::Create($body)
$script:fakeStats=@{HpCur=1;HpMax=100;MpCur=100;MpMax=100;EsCur=0;EsMax=0}
$script:apHandle=[IntPtr]1
$script:apArmed=$true
$script:apPid=123
$script:apClock=@{ElapsedMilliseconds=10000}
$script:apLastAct=0
$script:chkLife.Checked=$true
$script:presses=0
$script:changes=0
$script:apStatus.Add_TextChanged({$script:changes++})
$script:fakePid=456
foreach ($i in 1..50) {
    $script:apClock.ElapsedMilliseconds+=100
    & $tick
    if ($script:apStatus.Text -notlike '*暂停按键*') {throw 'Paused status lost'}
}
if ($script:changes -ne 1 -or $script:presses -or $script:apLastAct) {throw 'Changed while backgrounded'}
$script:fakePid=123
& $tick
if ($script:apStatus.Text -notlike '已开始*' -or $script:presses -ne 1) {throw 'Resume failed'}
$script:fakePid=0
& $tick
if ($script:apStatus.Text -notlike '*暂停按键*' -or $script:changes -ne 3) {throw 'Focus loss during cooldown'}
$script:apArmed=$false
& $tick
if ($script:apStatus.Text -notlike '*未开始*') {throw 'Disarmed state'}
$script:apHandle=[IntPtr]::Zero
$script:form.Dispose()
'PASS: stable pause for 50 ticks, resume, focus loss during cooldown, disarm'
