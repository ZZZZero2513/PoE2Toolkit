param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
$b=[Drawing.Bitmap]::FromFile($Screenshot)
try {
    foreach ($mode in 'original','masked','inactive','missing categories') {
        $g=[Drawing.Graphics]::FromImage($b)
        if ($mode -eq 'masked') {$g.FillRectangle([Drawing.Brushes]::Black,0,120,890,53)}
        if ($mode -eq 'inactive') {$g.FillRectangle([Drawing.Brushes]::Black,335,215,210,25)}
        if ($mode -eq 'missing categories') {$g.FillRectangle([Drawing.Brushes]::Orange,335,215,210,25);$g.FillRectangle([Drawing.Brushes]::Black,0,260,880,110)}
        $g.Dispose()
        $check=Test-TabletScreen $b
        if ($check.Ok -ne ($mode -in 'original','masked')) {throw "$mode failed $($check.Msg)"}
        if ($check.Ok -and @(Get-TabletOccupancy $b $check.Geo).Count -ne 55) {throw "Occupancy failed"}
        "$mode OK"
    }
} finally {$b.Dispose()}

# Stub only the English heading OCR and count calls to catch tab-name reads.
function Test-TwStashHeading { return $false }
function Get-Poe2OcrLines {
    $script:ocrCalls++
    [pscustomobject]@{Text='STASH'}
}
$script:ocrCalls=0
$english=[Drawing.Bitmap]::new(2560,1440)
try {
    $g=[Drawing.Graphics]::FromImage($english)
    $g.FillRectangle([Drawing.Brushes]::Orange,335,176,205,26)
    $g.Dispose()
    if (!(Test-TabletScreen $english).Ok -or $script:ocrCalls -ne 1) {throw 'English heading-only detection failed'}
    'English simulated header OK'
} finally {$english.Dispose()}
