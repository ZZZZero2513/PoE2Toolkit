param($lang='en')
$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
. "$PSScriptRoot/english-source.ps1"
$code=if ($lang -eq 'en') {Get-EnglishSource (Resolve-Path ./poe2-toolkit.ps1)} else {Get-Content ./poe2-toolkit.ps1 -Encoding UTF8 -Raw}
. ([scriptblock]::Create($code.Substring(0,$code.IndexOf('# ---------- self test ----------')))) -Demo
$script:form.Opacity=0
$script:miniBar.Opacity=0
try {
    $script:form.Show()
    if (!$script:miniCheck.Checked -or $script:miniBar.Visible) {throw 'Defaults'}
    $script:form.WindowState='Minimized'
    if (!$script:miniBar.Visible -or !$script:miniBar.TopMost -or $script:miniBar.ShowInTaskbar) {throw 'Bar missing'}
    $script:miniHide.PerformClick()
    if ($script:miniBar.Visible -or $script:form.WindowState -ne 'Minimized') {throw 'Hide'}
    $script:form.WindowState='Normal'
    $script:miniLeft=30000
    $script:miniTop=-20000
    $script:form.WindowState='Minimized'
    if (![Windows.Forms.Screen]::FromControl($script:miniBar).WorkingArea.Contains($script:miniBar.Bounds)) {throw 'Offscreen'}
    $script:miniRestore.PerformClick()
    if ($script:miniBar.Visible -or $script:form.WindowState -ne 'Normal') {throw 'Restore'}
    $script:form.WindowState='Minimized'
    $script:miniSettings.PerformClick()
    if ($script:tabs.SelectedTab -ne $pageSettings -or !$pageSettings.ClientRectangle.Contains($script:miniCheck.Bounds)) {throw 'Settings'}
    $script:miniLeft=40
    $script:miniTop=30
    $script:miniCheck.Checked=$false
    $saved=Get-Content $settingsPath -Raw -Encoding UTF8|ConvertFrom-Json
    if ($saved.ShowMiniBar -ne $false -or $saved.MiniBarLeft -ne 40 -or $saved.MiniBarTop -ne 30) {throw 'Save'}
    $script:form.WindowState='Minimized'
    if ($script:miniBar.Visible) {throw 'Disabled'}
    $script:form.WindowState='Normal'
    $script:miniCheck.Checked=$true
    $script:form.WindowState='Minimized'
    if (!$script:miniBar.Visible) {throw 'Re-enable'}
} finally { $script:form.Close() }
if (!$script:miniBar.IsDisposed) {throw 'Dispose'}
"Floating bar checks passed ($lang)"
