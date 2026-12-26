# Well of Souls. T1 is the highest available roll tier for the selected base.
function ConvertTo-WellKey([string]$text) {
    # OCR may mix scripts in a single word. Preserve roll markers and units.
    $key=$text.Normalize([Text.NormalizationForm]::FormKC).ToLowerInvariant() -replace '[\s+,]',''
    if ($key -match '[\u3400-\u9fff]') {
        $key=[Microsoft.VisualBasic.Strings]::StrConv($key,256,2052).Replace('於','于')
    }
    return $key
}

function Initialize-WellIndex {
    if ($script:wellByStat) {return}
    $keys=@{}
    $index=@{}
    foreach ($base in $script:wellData.Keys) {
        foreach ($row in ($script:wellData[$base] | ConvertFrom-Json)) {
            $raw=$row[0]
            if (!$keys.ContainsKey($raw)) {$keys[$raw]=ConvertTo-WellKey $raw}
            $key=$keys[$raw]
            if (!$index.ContainsKey($key)) {$index[$key]=@{}}
            $group=$index[$key]
            if (!$group.ContainsKey($base)) {$group[$base]=[Collections.ArrayList]::new()}
            [void]$group[$base].Add($row)
        }
    }
    $script:wellByStat=$index
}

# Resolve all compatible bases in one pass. An ambiguous roll still supplies
# equipment evidence, but cannot by itself produce a tier.
function Get-WellMatches([string]$text) {
    $matchesByBase=@{}
    if (!$text) {return $matchesByBase}
    Initialize-WellIndex
    $plain=ConvertTo-WellKey $text
    $pattern='[0-9]+(?:\.[0-9]+)?'
    $group=$script:wellByStat[($plain -replace $pattern,'#')]
    if (!$group) {return $matchesByBase}
    $values=@(foreach ($num in [regex]::Matches($plain,$pattern)) {
        [double]::Parse($num.Value,[cultureinfo]::InvariantCulture)
    })
    foreach ($base in $group.Keys) {
        foreach ($row in $group[$base]) {
            $bounds=$row[2]
            if ($bounds.Count -ne 2*$values.Count) {continue}
            $ok=$true
            for ($j=0;$j -lt $values.Count;$j++) {
                if ($values[$j] -lt $bounds[2*$j] -or $values[$j] -gt $bounds[2*$j+1]) {$ok=$false;break}
            }
            if (!$ok) {continue}
            $tier=if ($values.Count) {"T$($row[1])"} else {'固定'}
            if ($matchesByBase.ContainsKey($base) -and $matchesByBase[$base] -ne $tier) {$tier='?'}
            $matchesByBase[$base]=$tier
        }
    }
    return $matchesByBase
}

function Get-WellTier($text,$base) {
    if (!$script:wellData.ContainsKey($base)) {return '?'}
    $tier=(Get-WellMatches $text)[$base]
    if ($tier) {return $tier}
    return '?'
}

function Test-WellPanel($bmp) {
    $sc=$bmp.Height/1440.0
    $cx=($bmp.Width-888*$sc)/2
    if ($cx -lt 370*$sc) {return $false}
    $gold=0
    foreach($dx in -110,-95,-80,80,95,110) {
        $p=$bmp.GetPixel([int]($cx+$dx*$sc),[int](296*$sc))
        if($p.R -gt 150 -and $p.G -gt 120 -and $p.R -gt $p.B+35) {$gold++}
    }
    if ($gold -lt 4) {return $false}
    foreach ($dy in 710,818,926) {
        foreach ($dx in -300,300) {
            $p=$bmp.GetPixel([int]($cx+$dx*$sc),[int]($dy*$sc))
            if ([int]$p.R+$p.G+$p.B -gt 180) {return $false}
        }
    }
    return $true
}

function Read-WellChoices($bmp,$base,$language) {
    if (!(Test-WellPanel $bmp)) {return}
    $sc=$bmp.Height/1440.0
    $cx=($bmp.Width-888*$sc)/2
    $box=[Drawing.Rectangle]::new([int]($cx-356*$sc),[int](644*$sc),[int](710*$sc),[int](342*$sc))
    $crop=$bmp.Clone($box,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        if ($language -eq 'en') {
            if (!(Initialize-Poe2Ocr)) {throw 'Windows OCR unavailable'}
            $lines=@(Get-Poe2OcrLines $crop 0 0 2.0)
        } else {$lines=@(Get-ZhLines $crop)}
    } finally {$crop.Dispose()}
    foreach($i in 0..2) {
        $center=(67+108*$i)*$sc
        $parts=@($lines|Where-Object {[Math]::Abs($_.Y+$_.H/2-$center) -lt 54*$sc}|Sort-Object Y,X)
        $text=$parts.Text -join ' '
        [pscustomobject]@{Text=$text;Tier=(Get-WellTier $text $base)}
    }
}

function Clear-Well {
    Cancel-OcrWork Well

    $script:wellOverlay.Hide()
    $script:wellInfo.Text=''
}
function Invoke-WellScan($game=$null,$shot=$null,[switch]$Automatic) {
    Clear-Well
    if (!$game) {$game=Get-GameWindow}
    if (!$game) {$script:wellInfo.Text='未找到游戏窗口';return}
    if (!$shot) {$shot=Get-GameWindowShot $game}
    if (!$shot) {$script:wellInfo.Text='无法读取游戏画面';return}
    try {
        if (!$Automatic) {$script:wellPending=$null; $script:wellSignature=Get-WellSignature $shot}
        $base=if ($Automatic) {'Auto'} else {$script:wellBase}
        Submit-OcrWork Well $shot.Bmp @{Game=$game;Rect=$shot.Rect;Base=$base;Signature=$script:wellSignature}
    } catch {$script:wellInfo.Text=$_.Exception.Message} finally {if (!$Automatic) {$shot.Bmp.Dispose()}}
}

function Read-WellFrame($bmp,$base) {
    $choices=@(Read-WellChoices $bmp $base $script:Language)
    $type=$base.Replace('_',' ')
    if ($base -eq 'Auto') {
        $type=Resolve-WellEquipment $choices $bmp
        if ($choices.Count -and !($choices | Where-Object {$_.Tier -ne '?'}) -and $script:Language -eq 'en') {
            try {
                $alt=@(Read-WellChoices $bmp 'Auto' 'tw')
                $altType=Resolve-WellEquipment $alt $bmp
                if ($alt | Where-Object {$_.Tier -ne '?'}) {$choices=$alt;$type=$altType}
            } catch { }
        }
    }
    return @{Choices=$choices;Type=$type}
}

function Show-WellResult($shot,$result) {
    if ($shot.Signature -ne $script:wellSignature) {return}
    $choices=$result.Choices
    $type=$result.Type
    $game=$shot.Game
    if ($choices.Count -ne 3 -or !($choices|Where-Object {$_.Text})) {$script:wellInfo.Text='请打开灵魂之井并显示三项词缀';return}
    $sc=$shot.Bmp.Height/1440.0
    $x=$shot.Rect.Left+($shot.Bmp.Width-888*$sc)/2+365*$sc
    $script:wellOverlay.SetBounds([int]$x,[int]($shot.Rect.Top+657*$sc),[int](82*$sc),[int](324*$sc))
    foreach ($choice in $choices) {
        if ($choice.Tier -eq '?') {$choice.Tier='-'}
    }
    if (Get-Command Write-KitLog -ErrorAction SilentlyContinue) { Write-KitLog "Well $($shot.Bmp.Size) type=$type $(($choices | ForEach-Object { $_.Tier + ' ' + $_.Text }) -join ' | ')" 'well-result' 2 }
    $script:wellInfo.Text=$type+"`r`n`r`n"+(($choices|ForEach-Object {"$($_.Tier)    $($_.Text)"}) -join "`r`n`r`n")
    foreach($i in 0..2){
        $label=$script:wellLabels[$i]
        $label.SetBounds(0,[int]((36+$i*108)*$sc),[int](80*$sc),[int](36*$sc))
        $label.Text=$choices[$i].Tier
        if ($label.Text -eq '固定' -and $script:Language -eq 'en') {$label.Text='Fixed'}
        $label.ForeColor=if ($label.Text -eq 'T1') {[Drawing.Color]::Gold} elseif ($label.Text -eq '-') {[Drawing.Color]::Silver} else {[Drawing.Color]::Aquamarine}
    }
    $script:wellGame=$game
    $script:wellOverlay.Show()

}

function Test-WellLargeIcon($bmp) {
    # A single inventory cell is ~70px at 1440p. Require visible artwork
    # on both sides of that cell, inside the red or blue slot and away from its frame.
    if (!$bmp -or !(Test-WellPanel $bmp)) {return $false}
    $sc=$bmp.Height/1440.0
    $cx=($bmp.Width-888*$sc)/2
    foreach ($side in -1,1) {
        $ink=0
        foreach ($offset in 46,50,54) {
            $y=[int]((490+$side*$offset)*$sc)
            for ($dx=-60;$dx -le 60;$dx+=3) {
                $p=$bmp.GetPixel([int]($cx+$dx*$sc),$y)
                if ($p.G -gt 30 -or ($p.G -gt 15 -and [Math]::Max([int]$p.R,[int]$p.B) -lt 2*$p.G)) {$ink++}
            }
        }
        if ($ink -lt 20) {return $false}
    }
    return $true
}

function Test-WellBowIcon($bmp) {
    if (!$bmp -or !(Test-WellPanel $bmp)) {return $false}
    # Follow a narrow string separated from the limb. Fit its slope from
    # the upper and lower sections rather than assuming a specific bow skin.
    $sc=$bmp.Height/1440.0
    $cx=($bmp.Width-888*$sc)/2
    $points=@(for ($dy=-100;$dy -le 100;$dy+=5) {
        $y=[int](490*$sc+$dy*$sc)
        $first=-1; $last=-1; $gap=0
        for ($x=[int]($cx-66*$sc);$x -le $cx+66*$sc;$x++) {
            if ($bmp.GetPixel($x,$y).G -le 45) {continue}
            if ($first -lt 0) {$first=$x}
            $dx=($x-$first)/$sc
            if ($dx -gt 3 -and $dx -lt 10) {$gap++}
            $last=$x
        }
        if ($first -ge 0 -and !$gap -and $last-$first -ge 13*$sc) {
            [pscustomobject]@{X=($first-$cx)/$sc; Y=$dy; Span=($last-$first)/$sc}
        }
    })
    if ($points.Count -lt 25) {return $false}
    $wide=@($points|Where-Object {$_.Span -ge 34})
    if ($wide.Count -lt 10) {return $false}
    foreach ($top in $points) {
        if ($top.Y -gt -65) {break}
        foreach ($bottom in $points) {
            if ($bottom.Y -lt 65) {continue}
            $slope=($bottom.X-$top.X)/($bottom.Y-$top.Y)
            if ([math]::Abs($slope) -gt 0.55) {continue}
            $aligned=0
            foreach ($point in $points) {
                if ([math]::Abs($point.X-$top.X-$slope*($point.Y-$top.Y)) -le 2.5) {$aligned++}
            }
            if ($aligned -ge 25) {return $true}
        }
    }
    return $false
}


function Get-WellIconEvidence($bmp,$candidates) {
    if (!$bmp -or !(Test-WellPanel $bmp)) {return}
    $sc=$bmp.Height/1440.0
    $cx=($bmp.Width-888*$sc)/2
    $box=[Drawing.Rectangle]::new([int]($cx-70*$sc),[int](349*$sc),[int](140*$sc),[int](280*$sc))
    $bits=$bmp.LockBits($box,[Drawing.Imaging.ImageLockMode]::ReadOnly,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {$features=[TK.WellIcon]::Describe($bits.Scan0,$bits.Stride,$box.Width,$box.Height)}
    finally {$bmp.UnlockBits($bits)}
    if (!$script:wellIcons) {
        $script:wellIcons=@{}
        foreach($line in [IO.File]::ReadLines((Join-Path $script:toolsDirData 'well-icons.txt'))) {
            $id,$code=$line.Split(' ')
            if (!$script:wellIcons.ContainsKey($id)) {$script:wellIcons[$id]=[Collections.ArrayList]::new()}
            [void]$script:wellIcons[$id].Add([Convert]::FromBase64String($code))
        }
    }
    $best=0; $second=0; $winner=''
    foreach ($id in $candidates) {
        $score=0
        foreach ($ref in $script:wellIcons[$id]) {
            $score=[math]::Max([double]$score,[TK.WellIcon]::Score($features,$ref))
        }
        if ($score -gt $best) {$second=$best;$best=$score;$winner=$id}
        elseif ($score -gt $second) {$second=$score}
    }
    if ($best -ge 0.88 -and $best-$second -ge 0.075) {return $winner}
    # One-handed variants in these families occupy at most three rows.
    # Require artwork beyond both ends of that footprint to infer four rows.
    $family=@($candidates|ForEach-Object {$_ -replace '^(One|Two)_Hand_',''}|Sort-Object -Unique)
    if ($family.Count -eq 1 -and $family[0] -in 'Swords','Axes','Maces' -and $candidates -contains "Two_Hand_$($family[0])") {
        foreach ($side in -1,1) {
            $ink=0
            for($dy=114;$dy -le 130;$dy+=2) {
                for($dx=-65;$dx -le 65;$dx+=2) {
                    if ($bmp.GetPixel([int]($cx+$dx*$sc),[int]((489+$side*$dy)*$sc)).G -gt 40) {$ink++}
                }
            }
            if ($ink -lt 6) {return}
        }
        return "Two_Hand_$($family[0])"
    }
}


function Resolve-WellEquipment($choices,$bmp=$null) {
    $candidates=@($script:wellKeys)
    $known=0
    $results=@(foreach ($choice in $choices) {
        $choice.Tier='?'
        $byBase=Get-WellMatches $choice.Text
        if ($byBase.Count) {
            $known++
            $candidates=@($candidates | Where-Object {$byBase.ContainsKey($_)})
        }
        $byBase
    })
    if ($known -ge 2 -and $candidates.Count -gt 1 -and $bmp) {
        $identified=Get-WellIconEvidence $bmp $candidates
        if ($identified) {$candidates=@($identified)}
    }
    if ($known -ge 2 -and $candidates.Count -gt 1 -and $candidates -contains 'Bows' -and (Test-WellBowIcon $bmp)) {
        $candidates=@('Bows')
    }
    # Size is a tie-breaker only. Never eliminate every compatible base.
    if ($candidates -contains 'Rings' -or $candidates -contains 'Amulets') {
        $larger=@($candidates | Where-Object {$_ -notin 'Rings','Amulets'})
        if ($larger.Count -and (Test-WellLargeIcon $bmp)) {$candidates=$larger}
    }
    if (!$known -or !$candidates.Count) {return '无法确认装备'}
    for ($i=0;$i -lt $results.Count;$i++) {
        if (!$results[$i].Count) {continue}
        $tiers=@($candidates|ForEach-Object {$results[$i][$_]}|Sort-Object -Unique)
        if ($tiers.Count -eq 1) {$choices[$i].Tier=$tiers[0]}
    }
    if ($candidates.Count -eq 1) {return $candidates[0].Replace('_',' ')}
    return "匹配 $($candidates.Count) 种装备"
}

function Invoke-WellHotkey {
    if ($script:ritScanning -or $script:armyScanning -or $script:armyFilling -or $script:tblScanning -or $script:wayScanning) {return $false}
    $game=Get-GameWindow
    if (!$game) {return $false}
    $shot=Get-GameWindowShot $game
    if (!$shot) {return $false}
    if (!(Test-WellPanel $shot.Bmp)) {$shot.Bmp.Dispose();return $false}
    $script:tabs.SelectedTab=$pageWell
    $script:wellPicker.SelectedIndex=0
    Invoke-WellScan $game $shot
    return $true
}

function Get-WellSignature($shot) {
    $bmp=$shot.Bmp
    if (!(Test-WellPanel $bmp)) {return}
    $sc=$bmp.Height/1440.0
    $cx=($bmp.Width-888*$sc)/2
    $box=[Drawing.Rectangle]::new([int]($cx-330*$sc),[int](657*$sc),[int](660*$sc),[int](324*$sc))
    $bits=$bmp.LockBits($box,[Drawing.Imaging.ImageLockMode]::ReadOnly,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {$hash=[TK.RitGrid]::WellText($bits.Scan0,$bits.Stride,$box.Width,$box.Height)}
    finally {$bmp.UnlockBits($bits)}
    if ($hash) {return "$hash/$($bmp.Width)/$($bmp.Height)/$($shot.Rect.Left)/$($shot.Rect.Top)/$script:Language"}
}
function Reset-WellWatch {
    if ($script:wellSignature -or $script:wellPending -or $script:wellOverlay.Visible) {Clear-Well}
    $script:wellPending=$null
    $script:wellSignature=$null
}
function Update-WellWatch($game,$shot) {
    $sig=Get-WellSignature $shot
    if (!$sig) {Reset-WellWatch;return}
    if ($sig -eq $script:wellSignature) {return}
    if ($sig -ne $script:wellPending) {
        Clear-Well
        $script:wellSignature=$null
        $script:wellPending=$sig
        return
    }
    $script:wellPending=$null
    $script:wellSignature=$sig
    Invoke-WellScan $game $shot -Automatic
}
