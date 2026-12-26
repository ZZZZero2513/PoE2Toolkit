. .\_tools\test-zh-ui.ps1
$t1 = @"
Item Class: Currency
Rarity: Currency
Divine Orb
--------
Stack Size: 3/10
--------
Right click this item then left click a target to apply it.
"@

$t2 = @"
Item Class: Wands
Rarity: Unique
Runeseeker's Call
Runic Fork
--------
Wand
--------
Quality: +20%
"@

if ((Get-ItemNameFromText $t1) -ne 'Divine Orb' -or (Get-ItemNameFromText $t2) -ne "Runeseeker's Call" -or (Get-ItemNameFromText 'no rarity here')) {throw 'Clipboard parser regression'}
'Parser passed'
