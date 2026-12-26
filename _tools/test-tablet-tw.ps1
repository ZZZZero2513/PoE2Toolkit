. .\_tools\test-zh-ui.ps1
Initialize-TwTablets
$aliases=Get-Content "$PSScriptRoot\poe2-tablet-tw.json" -Raw -Encoding UTF8|ConvertFrom-Json
$checked=0
foreach ($base in $script:TblBaseMods.Keys) {
 foreach($m in $script:TblBaseMods[$base]){
   $raw=@($aliases.($m.StatId))[-1].Replace('#','7')
   $hit=Find-TwTabletMod $base $raw
   if($hit.StatId -ne $m.StatId -or ($m.Template.Contains('#') -and $hit.Value -ne 7)){throw "$base $raw $($m.StatId) $($hit.StatId) $($hit.Value)"}
   $checked++
 }
}
Write-Host "Checked $checked base/modifier combinations"
function Sample-Lines([string[]]$texts) {
 $y=0
 foreach ($t in $texts) {
  [pscustomobject]@{Text=$t;X=20;W=300;Y=$y;H=22}
  $y+=32
 }
}
foreach($base in $script:TblBases){
 $name=$script:zhNames[$base.Base].TwName
 $res=Resolve-TwTabletTooltip (Sample-Lines @($name,'剩餘10次使用','可以使用於個人的地圖裝置'))
 if(!$res.Ok -or $res.Rarity -ne 'normal' -or $res.Base -ne $base.Base){throw "Base $name"}
}
foreach($u in $script:TblUniques){
 $name=if($u.Name -eq 'Forgotten By Time'){'時間之遺'}else{$script:zhNames[$u.Name].TwName}
 $res=Resolve-TwTabletTooltip (Sample-Lines @($name,$script:zhNames[$u.Base].TwName,'剩餘10次使用'))
 if(!$res.Ok -or $res.Unique -ne $u.Name){throw "Unique $name"}
}
$res=Resolve-TwTabletTooltip (Sample-Lines @('先鋒的祭祀碑牌','剩餘10次使用','減少25%地圖內的祭祀神壇重骰所需的貢禮數量'))
if(!$res.Ok -or $res.Rarity -ne 'magic' -or ((New-TabletQuery $res).Body|ConvertFrom-Json).query.stats[0].filters[0].value.max -ne -25){throw 'Negative roll'}
$res=Resolve-TwTabletTooltip (Sample-Lines @('虛空挑戰','輻照碑牌','剩餘10次使用','增加25%地圖內找到的物品稀有度','無法識別的詞綴'))
if ($res.Ok){throw 'Partial tooltip accepted'}
$bmp=[Drawing.Bitmap]::FromFile("$PSScriptRoot\tablet-tw-test.png")
try {
 $result=Read-TwTabletTooltip $bmp 344 415 1
 if (!$result.Ok -or $result.Rarity -ne 'rare' -or $result.Base -ne 'Irradiated Tablet') {throw "OCR: $($result.Error)"}
 $q=New-TabletQuery $result
 Write-Host $q.Key
 if ($q.Key -ne 'tablet|irradiated tablet|m|explicit.stat_1276056105:n25;explicit.stat_3240183538:n1;explicit.stat_3371085671:n1;explicit.stat_3873704640:n37') {throw 'Incorrect filters'}
} finally {Stop-ZhOcr; $bmp.Dispose()}
