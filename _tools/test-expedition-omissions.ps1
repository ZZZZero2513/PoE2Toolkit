. .\_tools\test-zh-ui.ps1
$test=New-ZhOmissionIndex @{'完美增幅石'='perfect';'高階增幅石'='high';'低階增幅石'='low';'增幅石'='base';'符文灌注II'='tier2'}
if (!$test.ContainsKey('階增幅石') -or $test['階增幅石']) {throw 'Ambiguous tier'}
if ($test.ContainsKey('增幅石') -or $test.ContainsKey('符文灌注I')) {throw 'Exact or tier changed'}
foreach ($part in '美增幅石','完美幅石','完美增幅') {
    if ((Find-ZhItem $part -Approximate) -ne 'perfect orb of augmentation') {throw $part}
    if (Find-ZhItem $part) {throw 'Changed exact lookup'}
}
$lines=foreach ($t in '3x完美幅石','技能：刀之雨','輔助：符灌注','2x階增幅石','符形組合') {
    [pscustomobject]@{Text=$t;X=300;Y=100;H=24;W=160}
}
$rows=@(Get-ZhRows $lines)
if ($rows.Count -ne 4 -or $rows[0].Count -ne 3 -or $rows[0].Item -ne '完美增幅石' -or $rows[1].Item -ne 'Rain of Blades' -or $rows[2].Item -ne 'Runic Infusion' -or $rows[3].ZhKey) {
    $rows|Format-Table Item,Count,ZhKey
    throw 'Row recovery'
}
'Missing character checks passed'
