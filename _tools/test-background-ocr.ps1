param([switch]$English)
$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$code=Get-Content ./poe2-toolkit.ps1 -Raw -Encoding UTF8
if ($English) {
    . "$PSScriptRoot/english-source.ps1"
    $code=Get-EnglishSource (Resolve-Path ./poe2-toolkit.ps1)
}
. ([scriptblock]::Create($code.Substring(0,$code.IndexOf('# ---------- self test ----------')))) -Demo
Load-OverlayPrices $false
$script:expEnabled=$true
$script:expCancel=$false
$script:received=@()
function Show-ExpeditionRows($rows,$silent) {
    $script:received+=@($rows)
    $script:callbackThread=[Threading.Thread]::CurrentThread.ManagedThreadId
}
function Wait-TestWorker {
    $deadline=[datetime]::UtcNow.AddSeconds(35)
    while ($script:ocrActive) {
        if ([datetime]::UtcNow -gt $deadline) {throw 'OCR timeout'}
        Receive-OcrWork
        Start-Sleep -Milliseconds 15
    }
}
$b=[Drawing.Bitmap]::FromFile("$PSScriptRoot/runeshape-tw-test.png")
try {
    $script:Language='tw'
    $ctx=@{Index=$script:nameIndex;Reader='zh';Rect=$script:expRect;Silent=$true}
    Submit-OcrWork Expedition $b $ctx.Clone()
    if (!$script:ocrActive -or $script:received.Count) {throw 'Blocked on recognition'}
    1..4 | ForEach-Object {Submit-OcrWork Expedition $b $ctx.Clone()}
    if ($script:ocrQueue.Count -ne 1 -or !$script:ocrActive.Cancelled) {throw 'Unbounded queue'}
    Wait-TestWorker
    if ($script:callbackThread -ne [Threading.Thread]::CurrentThread.ManagedThreadId -or $script:received.Count -ne 7 -or $script:received[0].ZhKey -ne 'cyclonic alloy') {
        Get-Content "$settingsDir/toolkit.log" -Tail 10
        throw "Wrong Expedition callback $($script:received.Count)"
    }
    Submit-OcrWork Expedition $b $ctx.Clone()
    Clear-Expedition
    Wait-TestWorker
    if ($script:received.Count -ne 7) {throw 'Stale completion'}
    $lines=@(Read-InteractiveOcr $b 10 20 -Zh)
    if (!$lines.Count) {throw 'No tooltip lines'}
    $label=[Drawing.Bitmap]::new(400,120)
    $g=[Drawing.Graphics]::FromImage($label)
    $font=[Drawing.Font]::new('Segoe UI',25)
    try {
        $g.Clear([Drawing.Color]::Black)
        $g.DrawString('Chaos Orb',$font,[Drawing.Brushes]::White,30,30)
    } finally {$font.Dispose();$g.Dispose()}
    try {
        $lines=@(Read-InteractiveOcr $label 100 200 2.0)
        if (($lines.Text -join ' ') -notmatch 'Chaos Orb' -or $lines[0].X -lt 100) {throw "Failed English tooltip $lines"}
    } finally {$label.Dispose()}
    $script:ocrWorker={param($request) Start-Sleep -Milliseconds 350; @{Lines=@('done')}}
    $script:ticks=0
    $timer=[Windows.Forms.Timer]::new()
    $timer.Interval=30
    $timer.Add_Tick({$script:ticks++})
    $timer.Start()
    try { $read=Read-InteractiveOcr $b } finally {$timer.Dispose()}
    if ($script:ticks -lt 2 -or $read -ne 'done') {throw 'UI thread did not service timer'}
    Submit-OcrWork Stash $b @{}
    Submit-OcrWork Expedition $b @{}
    'Background OCR, latest frame, UI dispatch, tooltips and cancellation passed'
} finally {
    Stop-OcrWork
    $b.Dispose()
    $script:form.Dispose()
}
