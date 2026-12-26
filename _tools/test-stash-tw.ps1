# Run from the toolkit root with Windows PowerShell 5.1 -STA.
. "$PSScriptRoot\test-zh-ui.ps1"
$script:db=@{}
$inputRows=@('59,486,1086','507,306,459','282,747,4','374,747,1','464,747,1','553,747,7')
foreach ($y in 846,927) {
    foreach ($x in 174,256,337,419,500,580,662) { $inputRows+="$x,$y,999" }
}
$items=@(Get-StashCurrencyItems ($inputRows -join [Environment]::NewLine) 1)
if ($items.Count -ne 6 -or @($items|Where-Object {$_.Generic -or $_.Count -eq 999}).Count) { throw 'Custom grid leaked into price calculation' }
if ((Get-ZhDisplay $items[0].Name tw) -ne '崇高石' -or (Get-ZhDisplay $items[1].Name tw) -ne '神聖石') { throw 'Currency label mismatch' }
'Fixed slots, shard slots, custom grid exclusion and Traditional Chinese names passed'
$cases=@{
 RITUAL="157,918,6`n238,467,3`n238,917,6`n261,783,1`n319,467,2`n319,917,3`n458,666,8`n478,351,10`n558,350,6"
 BREACH="147,891,4`n192,801,4`n328,890,2`n373,801,8`n597,891,4"
 ABYSS="197,874,25`n374,874,2`n417,478,9`n417,655,5`n462,874,2`n638,875,5`n726,875,5"
}
foreach ($item in (Get-Content "$PSScriptRoot\poe2-ritual-prices.json" -Raw -Encoding UTF8|ConvertFrom-Json).Items) {$script:db[$item.Name]=$item}
foreach ($k in $cases.Keys) {
 $items=@(Get-StashAnchoredItems $cases[$k] 1 $script:stashAnchors[$k])
 if ($items.Count -ne $cases[$k].Split("`n").Count -or @($items|Where-Object {$_.Generic -or !$_.Price}).Count) {throw "Unpriced stack on $k"}
 if ($k -eq 'BREACH' -and $items[2].Name -ne 'Refined Carapace Catalyst') {throw 'Breach mapping'}
 Write-Host $k $items.Count
}
