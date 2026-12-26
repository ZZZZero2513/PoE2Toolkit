. .\_tools\test-zh-ui.ps1
function Start-Trade2Worker {throw 'Unexpected worker'}
if (!$script:stashTradePaused -or $script:wayMode.Enabled -or $script:tblMode.Enabled) {throw 'Pause controls'}
$script:tradeQueue.Clear()
foreach ($key in 'way|t15','tablet|test','tbase|test','tmod|test') {
    $item=@{Key=$key;Ok=$true;Base='test'}
    if (!(Test-PausedTradeRequest $item)) {throw $key}
    Request-TabletPrice $item
    Request-WaystonePrice $item
    Ensure-TabletIndexQueries $item
    Set-WaystoneLookup $item $item @{}
    if ((Get-TabletPriceState $item).State -ne 'paused' -or (Get-WaystonePriceState $item).State -ne 'paused') {throw 'Price still active'}
}
if ($script:tradeQueue.Count) { throw 'Unexpected lookup' }
$queue=@('way|t15','tablet|test','tbase|test','tmod|test','skill|test','support|test')|ForEach-Object {@{Key=$_;MinTs=1}}
if ((@($queue|Where-Object {!(Test-PausedTradeRequest $_)}).Key -join ',') -ne 'skill|test,support|test') {throw 'Mixed queue'}
'Stash pricing paused and gem requests permitted'
if ($script:tabs.TabCount -ne 8 -or $script:pageList.Count -ne 8 -or $script:navColors.Count -ne 8) {throw 'Navigation size'}
if ($script:tabs.TabPages.Contains($pageTablet) -or $script:tabs.TabPages.Contains($pageWay)) {throw 'Paused tabs visible'}
foreach($i in 0..7){
    $script:tabs.SelectedIndex=$i
    if ((Get-NavIndexAt ([int](($i+0.5)*$script:nav.Width/8))) -ne $i) {throw "Navigation hit $i"}
}
if ($script:tabs.SelectedTab -ne $pageSettings) {throw 'Settings missing'}
Save-ToolkitSettings
if ((Get-Content $settingsPath -Raw -Encoding UTF8|ConvertFrom-Json).Tab -ne 8) {throw 'Settings ID'}
'Eight visible tabs and Settings OK'
