# Exercise the actual paint callbacks on an offscreen bitmap, without touching game input.
$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$code=Get-Content .\poe2-toolkit.ps1 -Raw -Encoding UTF8
$init=$code.Substring(0,$code.IndexOf('# ---------- self test ----------'))
. ([scriptblock]::Create($init)) -Demo
function Write-KitLog($msg) {throw $msg}
$bmp=[Drawing.Bitmap]::new(1000,720)
$graphics=[Drawing.Graphics]::FromImage($bmp)
$eventArgs=[Windows.Forms.PaintEventArgs]::new($graphics,[Drawing.Rectangle]::new(0,0,1000,720))
try {
    $script:wayOverlayGeo=$script:tblOverlayGeo=@{X=0;Y=0;Cell=65;TileW=47}
    $script:tradePrices=@{sample=@{Chaos=0.0041;Ts=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}}
    $script:tblResults=$script:wayResults=@(@{Ok=$true;Key='sample';C=0;R=0},@{Ok=$false;C=1;R=0})
    $script:ritRect=$script:expRect=[Drawing.Rectangle]::new(0,0,500,500)
    $script:ritCols=$script:ritRows=5
    $script:ritGroups=@(@{C0=0;C1=0;R0=0;R1=0;Name='Sample';Price=@{Chaos=1;Divine=0.04}},@{C0=1;C1=1;R0=0;R1=0;Name='Unknown'})
    $script:expItems=@(@{Y=140;Color=$C_UP;Text='1c';Sub='Example'})
    foreach ($name in 'tbl','way','rit','exp') {
        $marker='$script:'+$name+'Overlay.Add_Paint({'
        $start=$code.IndexOf($marker)+$marker.Length
        $callback=[scriptblock]::Create($code.Substring($start,$code.IndexOf([char]10+'})',$start)-$start))
        $graphics.Clear([Drawing.Color]::Black)
        1..5|ForEach-Object {& $callback $null $eventArgs}
        $graphics.Flush()
        Write-Host "$name paint OK"
    }
    foreach ($ctl in $pageSettings.Controls) {
        foreach ($other in $pageSettings.Controls) {
            if ($ctl -ne $other -and $ctl.Bounds.IntersectsWith($other.Bounds)) {throw "Overlap $($ctl.Text) $($other.Text)"}
        }
    }
    'Settings layout OK'
} finally { $eventArgs.Dispose();$graphics.Dispose();$bmp.Dispose();$script:form.Dispose() }
