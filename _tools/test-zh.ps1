$ErrorActionPreference='Stop'
$script:toolsDirData=$PSScriptRoot
. "$PSScriptRoot\poe2-ocr.ps1"
. "$PSScriptRoot\poe2-zh-ocr.ps1"
function Write-KitLog($message) { Write-Host $message }
function Assert-Equal($actual,$expected) { if ($actual -ne $expected) { throw "Expected $expected got $actual" } }
Assert-Equal (Find-ZhItem '神聖石') 'divine orb'
Assert-Equal (Find-ZhItem '神圣石') 'divine orb'
Assert-Equal (Find-ZhItem '夜临') $null
$script:Language='tw'
Assert-Equal (Get-ZhDisplay 'Divine Orb') '神聖石'
$script:db=@{'divine orb'=1}
$lines=@(@{Text='3×';X=0;Y=10;W=25;H=20},@{Text='神圣石';X=35;Y=10;W=55;H=20;Score=1})
Assert-Equal (Get-ZhRows $lines).Count 3
Assert-Equal (Find-RitualTitle $lines 55 20).Name 'divine orb'
$bmp=New-Object Drawing.Bitmap 520,100
$graphics=[Drawing.Graphics]::FromImage($bmp)
$font=New-Object Drawing.Font 'Microsoft YaHei',28
try {
    $graphics.Clear([Drawing.Color]::White)
    $graphics.DrawString('2x完美混沌石',$font,[Drawing.Brushes]::Black,20,20)
    1..2 | ForEach-Object {
        $ocr=@(Get-ZhLines $bmp 100 200)
        $ocr | Format-Table
        $row=Get-ZhRows $ocr
        Assert-Equal $row.Count 2
        Assert-Equal $row.ZhKey 'perfect chaos orb'
        if ($row.ScreenY -lt 200) { throw 'Missing offset' }
    }
} finally { Stop-ZhOcr; $graphics.Dispose(); $font.Dispose(); $bmp.Dispose() }

Assert-Equal (Find-ZhItem '玻璃弹彈珠' -Approximate) "glassblower's bauble"
Assert-Equal (Find-ZhItem '奇術熔劑（等級17）') 'thaumaturgic flux (level 17)'
$bmp=[Drawing.Bitmap]::FromFile("$PSScriptRoot\runeshape-tw-test.png")
try {
    $rows=@(Get-ZhRows @(Get-ZhLines $bmp))
    Assert-Equal $rows.Count 7
    Assert-Equal ($rows.Count -as [string]) '7'
    Assert-Equal (($rows | ForEach-Object {$_.Count}) -join ',') '1,3,3,1,2,3,2'
    Assert-Equal ($rows.ZhKey -join ',') "cyclonic alloy,orb of alchemy,glassblower's bauble,expansive alloy,glassblower's bauble,regal orb,exalted orb"
    $prices=(Get-Content "$PSScriptRoot\poe2-ritual-prices.json" -Encoding UTF8 -Raw|ConvertFrom-Json).Items
    foreach ($item in $prices) {
        $entry=$script:zhNames[$item.Name]
        if (!$entry.CnName -or !$entry.TwName) { throw "Missing entry $($item.Name)" }
    }
    foreach ($row in $rows) {
        $price=$prices | Where-Object {$_.Name -eq $row.ZhKey}
        if (!$price) {throw "Missing price $($row.Item)"}
        Write-Host $row.Count $row.Item ($price.Chaos*$row.Count)
    }
} finally { Stop-ZhOcr; $bmp.Dispose() }
$script:db['omen of bartering']=1
$partial=@{Text='價之兆'; X=459;Y=300;W=114;H=31;Score=0.73}
$detail=@{Text='物品的金價值會被商人估算'; X=327;Y=432;W=376;H=27;Score=0.88}
Assert-Equal (Find-RitualTitle @($partial) 511 672) $null
Assert-Equal (Find-RitualTitle @($partial,$detail) 511 672).Name 'omen of bartering'
$detail.X=880
Assert-Equal (Find-RitualTitle @($partial,$detail) 511 672) $null
$script:db["enezun's charge"]=1
$titleLine=@{Text='艾尼尊的衡锋';X=869;Y=14;W=166;H=27;Score=0.75}
$baseLine=@{Text='失衡法杖';X=893;Y=38;W=114;H=27;Score=0.71}
Assert-Equal (Find-RitualTitle @($titleLine) 585 535) $null
Assert-Equal (Find-RitualTitle @($titleLine,$baseLine) 585 535).Name "enezun's charge"
$baseLine.Text='藍玉戒指'
Assert-Equal (Find-RitualTitle @($titleLine,$baseLine) 585 535) $null
