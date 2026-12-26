# Supply the folder containing the six screenshots for the full OCR replay.
param([string]$Screenshots)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
$script:Language='en'
$cases=@{
    '3597edac-faea-4fb5-a273-2a38bf8f6702'='3完美增幅石,1符文縛者的合金'
    '2a1b1a1e-d03f-4862-aec5-13653a19c04c'='3高階增幅石,1未切割的精魂寶石(等級19),1低階工匠石,3富豪石,2崇高石'
    '931d9106-895a-49e1-98ef-ba67e3060013'='1共生保護符文,1救援保護符文,1殲滅保護符文,1心源保護符文,1斜擦保護符文,1穩定保護符文,1奇術熔劑(等級18),1勇氣保護符文,1增援保護符文,1高階充能符文,1高階保護符文'
    'f7b98d70-73ba-4c08-a04b-bdb62ddf55b1'='1傳奇飾品,3點金石,3崇高石,2蛻變石,1低階保護符文,1低階重生符文,1富豪石'
    '5ba2ea44-f5d9-48e1-9330-a07e1ba5327e'='1迅捷合金,1氣旋合金,1點金石,1延展合金,1防護合金,1適應合金,2符文合金'
    'e1772f2a-8e47-437b-9d67-9ee45a328c7f'='1迅捷合金,2混沌石,3點金石,3崇高石,1點金石,1混沌石,2崇高石,1符文合金,1富豪石,1崇高石'
}
$total=0
try {
    foreach ($id in $cases.Keys) {
        $src=[Drawing.Bitmap]::FromFile((Join-Path $Screenshots "codex-clipboard-$id.png"))
        $rect=if ($src.Width -gt 1200) {[Drawing.Rectangle]::new(11,43,777,997)} else {[Drawing.Rectangle]::new(0,0,777,997)}
        $crop=$src.Clone($rect,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $src.Dispose()
        try {$rows=@(Read-ExpeditionRows $crop)} finally {$crop.Dispose()}
        $expected=$cases[$id].Split(',')
        if ($rows.Count -ne $expected.Count) {throw "Wrong row count $id"}
        for ($i=0;$i -lt $rows.Count;$i++) {
            $row=$rows[$i]
            $actual=([string]$row.Count+$row.Item) -replace '\s',''
            if ($actual -ne $expected[$i]) {throw "Expected $($expected[$i]) got $actual"}
            if (!$row.IsCategory -and (!$row.ZhKey -or !$script:db[$row.ZhKey])) {throw "Missing price for $actual"}
            $total++
        }
    }
    "$total reward names and quantities verified"
} finally {Stop-ZhOcr}
