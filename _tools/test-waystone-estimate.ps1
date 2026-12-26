. .\_tools\test-zh-ui.ps1
$script:stashTradePaused=$false # Exercise the estimator in this isolated test only.
$script:requests=@()
function Request-WaystonePrice($q) { $script:requests+=$q.Key }
$script:tradePrices=@{}
$script:wayEstimate=$true
$pool=@{}
function Test-ScanItem([string]$key) {
    $it=[pscustomobject]@{Key=$key;Ok=$true;Source='';Query=$null}
    Set-WaystoneLookup $it @{Key=$key} $pool
    return $it
}
$base='way|t15|rare|iirx|pack15|rare19|eff13|drop55'
$other=$base.Replace('rare19','rare21')
$a=Test-ScanItem $base
$b=Test-ScanItem $other
if ($script:requests.Count -ne 1 -or $b.Source -ne $base) {throw 'Pending group'}
$now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$script:tradePrices[$base]=@{Ts=$now;Chaos=3}
$script:wayResults=@($a,$b)
Update-WaystoneEstimates
if ((Get-WaystonePriceState $b).Chaos -ne 3 -or $script:tradePrices.ContainsKey($other)) {throw 'Estimate isolation'}
foreach($key in $base.Replace('t15','t16'),$base.Replace('rare|','magic|'),$base.Replace('pack15','packx'),$base.Replace('drop55','drop95')) {
    if ((Test-ScanItem $key).Source) {throw "Wrong group $key"}
}
$script:tradePrices[$base].NotFound=$true
Update-WaystoneEstimates
if ($b.Source -or $script:requests[-1] -ne $other) {throw 'No listing fallback'}
$script:tradePrices[$base]=@{Ts=$now;Chaos=3}
$script:tradePrices[$other]=@{Ts=$now;Chaos=8}
$pool[$other]=ConvertFrom-WayPriceKey $other
if ((Test-ScanItem ($base.Replace('rare19','rare20'))).Source) {throw 'Conflicting prices'}
$script:tradePrices[$other].Ts=$now-700
if ((Test-ScanItem ($base.Replace('rare19','rare22'))).Source -ne $base) {throw 'Expired price'}
$script:wayEstimate=$false
if ((Test-ScanItem ($base.Replace('rare19','rare23'))).Source) {throw 'Exact mode'}
'Estimate tests OK'
$script:wayEstimate=$true
$pool=@{}; $script:tradePrices=@{}
foreach ($n in 10,11,12) {
    $key=$base.Replace('pack15',"pack$n").Replace('rare19','rare15')
    $pool[$key]=ConvertFrom-WayPriceKey $key
    $script:tradePrices[$key]=@{Ts=$now;Chaos=$n}
}
$median=Test-ScanItem $base
if ((Get-WaystonePriceState $median).Chaos -ne 11) {throw 'Median'}
$script:tradePrices[$base]=@{Ts=$now;Chaos=15}
$script:wayResults=@($median)
Update-WaystoneEstimates
if ($median.Source -or (Get-WaystonePriceState $median).Chaos -ne 15) {throw 'Exact priority'}
'Consensus and exact override OK'
