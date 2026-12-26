$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$code=Get-Content .\poe2-toolkit.ps1 -Encoding UTF8 -Raw
$ast=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$null,[ref]$null)
$init=$code.Substring(0,$code.IndexOf('# ---------- self test ----------'))
. ([scriptblock]::Create($init)) -Demo
if ($script:languageBox.SelectedIndex -ne 0) { throw 'Default language' }
$script:languageBox.SelectedIndex=2
if ((Get-Content $settingsPath -Raw -Encoding UTF8|ConvertFrom-Json).Language -ne 'tw') {throw 'Save failed'}
if ((Get-ItemNameFromText "稀有度：通貨`n神聖石`n--------") -ne 'divine orb') {throw 'Clipboard error'}
if ((Get-ItemNameFromText "Rarity: Currency`nDivine Orb") -ne 'Divine Orb') {throw 'English error'}
'UI and clipboard OK'
foreach ($control in $script:btnTblOpenLogin,$script:btnTblLoginClear,$script:tblLoginStatus,$script:loginFeedback) {
    if (!$pageSettings.Contains($control) -or $pageTablet.Contains($control)) {throw 'Login control on wrong tab'}
    if (!$control.Parent.ClientRectangle.Contains($control.Bounds)) {throw 'Clipped login control'}
}
$before=$script:tblStatus.Text
Set-LoginFeedback 'Testing' $C_DIM
if ($script:loginFeedback.Text -ne 'Testing' -or $script:tblStatus.Text -ne $before) {throw 'Login feedback routing'}
$script:form.Dispose()

# Demo tests have no WinForms message loop. Drain real worker results before assertions.
$submitForTest = ${function:Submit-OcrWork}
function Submit-OcrWork($kind,$bitmap,$context) {
    & $submitForTest $kind $bitmap $context
    $deadline=[datetime]::UtcNow.AddSeconds(35)
    while ($script:ocrActive) {
        if ([datetime]::UtcNow -gt $deadline) {throw 'OCR timeout'}
        Receive-OcrWork
        Start-Sleep -Milliseconds 10
    }
    if (Test-Path "$settingsDir/toolkit.log") {
        $failed=Select-String -LiteralPath "$settingsDir/toolkit.log" -Pattern 'OCR .* failed:'
        if ($failed) {throw "$failed"}
    }
}
