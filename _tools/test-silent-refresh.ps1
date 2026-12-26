$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$code=Get-Content ./poe2-toolkit.ps1 -Raw -Encoding UTF8
. ([scriptblock]::Create($code.Substring(0,$code.IndexOf('# ---------- self test ----------')))) -Demo
$DbFile=Join-Path $env:LOCALAPPDATA 'refresh-test.json'
# Install the fake request only inside the isolated worker.
$overlay = $script:overlayWorker.ToString()
$mock = {
function Invoke-RestMethod {
    @{core=@{rates=@{chaos=10}};items=@(@{id=1;name='Chaos Orb'});lines=@(@{id=1;primaryValue=0.1})}
}
}
$script:overlayWorker=[scriptblock]::Create($overlay.Replace('param($ctx)',"param(`$ctx)`n$mock"))
function Wait-ForPrices {
    $limit=[datetime]::UtcNow.AddSeconds(10)
    while ($script:priceJobs.Count) {
        if ([datetime]::UtcNow -gt $limit) {throw 'Price job timeout'}
        Receive-PriceWork
        Start-Sleep -Milliseconds 10
    }
}
$messages=@(Load-OverlayPrices $true *>&1; Load-OverlayPrices $true *>&1; Wait-ForPrices)

if ($messages.Count -or !(Get-Price 'Chaos Orb')) {throw "Refresh output or load error: $messages"}
if (!(Select-String -LiteralPath (Join-Path $script:settingsDirData toolkit.log) -Pattern 'Price refresh: Currency: total 1')) {throw 'Missing progress log'}
'Silent refresh passed'

Load-OverlayPrices $true
Wait-ForPrices
$prior=[IO.File]::ReadAllText($DbFile)
$script:overlayWorker={throw 'offline'}
Load-OverlayPrices $true
Wait-ForPrices
if ($prior -ne [IO.File]::ReadAllText($DbFile) -or !(Get-Price 'Chaos Orb')) {throw 'Lost fallback'}
$script:economyWorker={
    param($ctx)
    Start-Sleep -Milliseconds 300
    @{core=@{rates=@{chaos=11;exalted=2}};items=@(@{id='chaos';name=$ctx.Category});lines=@(@{id='chaos';primaryValue=0.1})}
}
$script:ecoCategory='Currency'
Refresh-EcoData
if ($script:priceJobs.Economy.Handle.IsCompleted) { throw 'Blocking refresh' }
$script:ecoCategory='Fragments'
Refresh-EcoData
Wait-ForPrices
if ($script:ecoRows[0].Name -ne 'Fragments' -or !$script:ecoRefreshBtn.Enabled) {throw 'Stale category'}
$script:economyWorker={throw 'offline'}
Refresh-EcoData
Wait-ForPrices
if ($script:ecoRows[0].Name -ne 'Fragments' -or !$script:ecoRefreshBtn.Enabled) {throw 'Lost previous rows'}
$url='https://example.invalid/icon.png'
$sha=[Security.Cryptography.SHA1]::Create()
$hash=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($url))).Replace('-','').ToLowerInvariant()
$sha.Dispose()
[void][IO.Directory]::CreateDirectory($script:ecoIconDir)
$bmp=[Drawing.Bitmap]::new(12,12)
$bmp.Save((Join-Path $script:ecoIconDir "$hash.png"),[Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
$script:ecoGrid.Rows[0].Tag=$url
$ctx=@{ Url=$url; Gen=$script:ecoFillGen; Index=0; Directory=$script:ecoIconDir; Loader=${function:Get-EcoIconBitmap}.ToString() }
Start-PriceWork Icon $script:iconWorker $ctx
Wait-ForPrices
if ($script:ecoIconCache[$url].Width -ne 12) {throw 'Missing icon'}
$script:ecoGrid.Rows[0].Cells[0].Value=$null
$script:ecoFillGen++
Start-PriceWork Icon $script:iconWorker $ctx
Wait-ForPrices
if ($script:ecoGrid.Rows[0].Cells[0].Value) {throw 'Stale icon'}
Stop-PriceWork
'Nonblocking category switch and offline fallback passed'

$script:form.Dispose()
