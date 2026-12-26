param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
$script:expReader=$null
if ($Screenshot) {
    $src=[Drawing.Bitmap]::FromFile($Screenshot)
    $b=$src.Clone([Drawing.Rectangle]::new(11,43,777,997),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $src.Dispose()
    $expected='swift alloy,chaos orb,orb of alchemy,exalted orb,orb of alchemy,chaos orb,exalted orb,runic alloy,regal orb,exalted orb'
    $counts='1,2,3,3,1,1,2,1,1,1'
} else {
    $b=[Drawing.Bitmap]::FromFile("$PSScriptRoot\runeshape-tw-test.png")
    $expected="cyclonic alloy,orb of alchemy,glassblower's bauble,expansive alloy,glassblower's bauble,regal orb,exalted orb"
    $counts='1,3,3,1,2,3,2'
}
try {
    foreach ($pass in 1,2) {
        $rows=@(Read-ExpeditionRows $b)
        if ($script:expReader -ne 'zh' -or $script:Language -ne 'en') {throw 'Language fallback failed'}
        if (($rows.ZhKey -join ',') -ne $expected -or (($rows|ForEach-Object {$_.Count}) -join ',') -ne $counts) {throw 'Reward mismatch'}
        foreach ($r in $rows) {if (!$script:db.ContainsKey($r.ZhKey)) {throw $r.Item}}
        "Pass $pass matched $($rows.Count) rows"
    }
    function Get-ZhLines {return @()}
    function Get-Poe2OcrLines { [pscustomobject]@{Text='2x Chaos Orb';X=400;Y=100;H=20;W=125} }
    $rows=@(Read-ExpeditionRows $b)
    if ($script:expReader -ne 'en' -or $rows[0].Count -ne 2) {throw 'English fallback failed'}
    'English row OK'
} finally { $b.Dispose();Stop-ZhOcr }
