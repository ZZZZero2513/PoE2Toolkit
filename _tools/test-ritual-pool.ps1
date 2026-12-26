param([string]$Screenshot)
. .\_tools\test-zh-ui.ps1
Load-OverlayPrices $false
[void][TK.RitIcons]::Load((Resolve-Path _tools/poe2-ritual-thumbs.bin.gz))
foreach ($name in 'Deathrattle','Divine Orb','Omen of Sanctification') {
    if (!(Test-RitualPrice (Get-Price $name))) {throw "Missing $name"}
}
foreach ($name in "Uhtred's Omen",'Gnawed Rib') {
    if (!(Get-Price $name) -or (Test-RitualPrice (Get-Price $name))) {throw "Wrong pool for $name"}
}
if ([TK.RitIcons]::FootprintOf('Deathrattle') -ne '2,3') {throw 'Focus dimensions'}
if (!$Screenshot) {return}
$b=[Drawing.Bitmap]::FromFile($Screenshot)
$ld=$b.LockBits([Drawing.Rectangle]::new(0,0,$b.Width,$b.Height),'ReadOnly','Format24bppRgb')
try {
 $occ=(@(5,5,6,6,6,4,4,4,4,1)|ForEach-Object {('1'*$_).PadRight(12,'0')}) -join ''
 $occ=$occ.Remove(25,1).Insert(25,'0')
 $raw=[TK.RitIcons]::ScanGrid($ld.Scan0,$ld.Stride,$b.Width,$b.Height,0,0,70,70,12,10,$occ)
 # The captured overlay obscures some pixels. Check the entire Focus and its neighbours.
 if ($raw -notmatch '(?m)^2,6,3,8,deathrattle,0\.[5-9]' -or $raw -match '(?m)^[23],8,' -or $raw -notmatch 'shiversting,') {throw $raw}
 'Ritual Focus passed'
} finally {$b.UnlockBits($ld);$b.Dispose()}
