param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
$b=[Drawing.Bitmap]::FromFile($Screenshot)
try {
    $script:Language='en'
    $shot=@{Bmp=$b;Rect=@{Left=0;Top=0}}
    Reset-WellWatch
    Update-WellWatch 1 $shot
    Update-WellWatch 1 $shot
    $script:wellInfo.Text
    if (!$script:wellOverlay.Visible -or ($script:wellLabels.Text -join ',') -ne 'T1,T1,T1' -or !$script:wellInfo.Text.StartsWith('Amulets')) {throw 'Amulet tiers'}
    foreach ($h in 1080,1440,2160) {
        $scaled=[Drawing.Bitmap]::new($b,[int]($h*16/9),$h)
        try {if (Test-WellLargeIcon $scaled) {throw "Blue background at $h"}} finally {$scaled.Dispose()}
    }
} finally {$b.Dispose();Reset-WellWatch}
