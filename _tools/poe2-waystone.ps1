# ============================================================================
#  PoE2 waystone tooltip helper (Stash -> Map / waystone tab, Endgame Filters)
#  - Resolve-WaystoneTooltip: parse OCR lines of a waystone tooltip into
#    tier + summary stats (Item Rarity / Pack Size / Monster Rarity /
#    Monster Effectiveness / Waystone Drop Chance). Explicit modifiers ignored.
#  - New-WaystoneQuery: build the trade2 search body (Endgame map_filters) + key
#  Dot-sourced by poe2-toolkit.ps1 (after poe2-ocr.ps1 / poe2-tablet.ps1).
# ============================================================================
$script:WayLabels = @(
    @{ Code = 'iir';  Key = 'map_iir';            Label = 'ITEMRARITY';          Short = '物品' },
    @{ Code = 'pack'; Key = 'map_packsize';       Label = 'PACKSIZE';            Short = '怪群' },
    @{ Code = 'rare'; Key = 'map_rare_monsters';  Label = 'MONSTERRARITY';       Short = '怪稀有' },
    @{ Code = 'eff';  Key = 'map_magic_monsters'; Label = 'MONSTEREFFECTIVENESS'; Short = '效果' },
    @{ Code = 'drop'; Key = 'map_bonus';          Label = 'WAYSTONEDROPCHANCE';  Short = '掉落' }
)

function ConvertTo-WayLetters {
    param([string]$Text)
    if (-not $Text) { return '' }
    $t = $Text.ToUpperInvariant()
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $t.ToCharArray()) {
        if ($ch -ge 'A' -and $ch -le 'Z') { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

# returns the stat code ('iir','pack','rare','eff','drop') or '' when the line is not a summary stat line
function Get-WayLabelCode {
    param([string]$Letters)
    if (-not $Letters -or $Letters.Length -lt 4) { return '' }
    if ($Letters.Contains('EFFECTIVENESS') -or $Letters.Contains('EFFECTIVENES') -or $Letters.Contains('MONSTEREFFECT')) { return 'eff' }
    if ($Letters.Contains('DROPCHANCE') -or ($Letters.Contains('DROP') -and $Letters.Contains('CHANCE'))) { return 'drop' }
    if ($Letters.Contains('PACKSIZE')) { return 'pack' }
    if ($Letters.Contains('RARITY')) {
        if ($Letters.Contains('MONSTER')) { return 'rare' }
        if ($Letters.Contains('ITEM')) { return 'iir' }
    }
    if ($Letters.EndsWith('SIZE')) { return 'pack' }
    $best = ''; $bs = 0.0
    foreach ($l in $script:WayLabels) {
        foreach ($cand in @($l.Label, ($l.Label -replace 'MONSTER', ''))) {
            if (-not $cand) { continue }
            $s = [TblVision]::Sim($cand, $Letters)
            if ($s -gt $bs) { $bs = $s; $best = [string]$l.Code }
        }
    }
    if ($bs -ge 0.78) { return $best }
    return ''
}

function Get-WayLineNumber {
    param([string]$Text)
    if (-not $Text) { return $null }
    $t = $Text
    try { $t = Repair-TabletOcrNumbers $t } catch { }
    $m = [regex]::Match($t, '([+-]?\s*\d{1,3})\s*%')
    if ($m.Success) {
        $v = 0
        if ([int]::TryParse(($m.Groups[1].Value -replace '\s', ''), [ref]$v)) { return $v }
    }
    $m2 = [regex]::Match($t, '(\d{1,3})')
    if ($m2.Success) {
        $v2 = 0
        if ([int]::TryParse($m2.Groups[1].Value, [ref]$v2)) { return $v2 }
    }
    return $null
}

function Test-WayTitleText([string]$t) {
    # a rare/unique name line: 2+ alphabetic words, e.g. "FETID GAMBIT". Rejects OCR noise from
    # the stash UI around the tooltip (roman tier numerals, tab names, numbers, hints).
    $v = ([string]$t).Trim().ToUpperInvariant()
    if ($v.Length -lt 5 -or $v.Length -gt 44) { return $false }
    if ($v -notmatch "^[A-Z][A-Z'\- ]+$") { return $false }
    if ($v -notmatch ' ') { return $false }
    $bad = @('WAYSTONE', 'TIER', 'SALE', 'CURRENCY', 'MAP', 'FRAG', 'RITUAL', 'GEM', 'SOCKET', 'ESSENCE', 'DELIRIUM', 'EXPEDITION', 'BREACH', 'ABYSS', 'ALT', 'INSPECT', 'CTRL', 'QUICK', 'MOVE', 'SHIFT', 'PRICE', 'CHECK', 'STASH', 'INVENTORY', 'TRADE', 'HIGHLIGHT', 'ITEMS', 'SEARCH', 'OK')
    foreach ($w in ($v -split ' ')) { if ($bad -contains $w) { return $false } }
    if ($v -match '^[IVX]+( [IVX]+)*$') { return $false }
    return $true
}

function Resolve-WaystoneTooltip {
    param($Lines, $Bmp = $null, [double]$Scale = 1.0)
    $out = [pscustomobject]@{
        Ok = $false; Tier = 0; Name = ''; Title = ''; Rarity = ''; Summary = ''
        Iir = $null; Pack = $null; Rare = $null; Eff = $null; Drop = $null; Error = ''
    }
    if (-not $Lines) { $out.Error = 'no lines'; return $out }
    $tl = New-Object System.Collections.ArrayList
    foreach ($ln in @($Lines)) {
        if ($null -eq $ln) { continue }
        $t = [string]$ln.Text
        if (-not $t) { continue }
        $cx = [double]$ln.X + [double]$ln.W / 2.0
        if ($cx -lt 60 -or $cx -gt 1000) { continue }
        if ([double]$ln.Y -gt 1300) { continue }
        [void]$tl.Add($ln)
    }
    if ($tl.Count -lt 2) { $out.Error = 'no text'; return $out }
    $sorted = @($tl | Sort-Object @{Expression={[double]$_.Y}}, @{Expression={[double]$_.X}})
    $n = $sorted.Count

    # --- tier line: "WAYSTONE (TIER 15)" / "... WAYSTONE TIER 15 ..." ----------
    $tier = 0; $tierIdx = -1
    for ($i = 0; $i -lt $n; $i++) {
        $raw = [string]$sorted[$i].Text
        $letters = ConvertTo-WayLetters $raw
        if (-not $letters) { continue }
        if (-not ($letters.Contains('TIER') -or $letters.Contains('WAYSTONE'))) { continue }
        $txt = $raw
        try { $txt = Repair-TabletOcrNumbers $raw } catch { }
        $m = [regex]::Match($txt, '(?i)T\s*I\s*E\s*R\s*[\(\[\{]?\s*:?\s*(\d{1,2})')
        if (-not $m.Success) { $m = [regex]::Match($txt, '(\d{1,2})') }
        if ($m.Success) {
            $v = 0
            if ([int]::TryParse($m.Groups[1].Value, [ref]$v) -and $v -ge 1 -and $v -le 16) { $tier = $v; $tierIdx = $i; break }
        }
        if ($null -ne $Bmp -and $letters.Contains('TIER')) {
            try {
                $lt = Read-TabletLineText $Bmp $sorted[$i] $Scale
                if ($lt) {
                    $lt2 = Repair-TabletOcrNumbers $lt
                    $m2 = [regex]::Match($lt2, '(?i)T\s*I\s*E\s*R\s*[\(\[\{]?\s*:?\s*(\d{1,2})')
                    if (-not $m2.Success) { $m2 = [regex]::Match($lt2, '(\d{1,2})') }
                    if ($m2.Success) {
                        $v2 = 0
                        if ([int]::TryParse($m2.Groups[1].Value, [ref]$v2) -and $v2 -ge 1 -and $v2 -le 16) { $tier = $v2; $tierIdx = $i; break }
                    }
                }
            } catch { }
        }
    }
    if ($tier -le 0) { $out.Error = 'tier not found'; return $out }
    $out.Tier = $tier

    # --- title line (line right above the tier/base line) ---------------------
    $title = ''
    if ($tierIdx -gt 0) {
        $baseY = [double]$sorted[$tierIdx].Y
        $baseCx = [double]$sorted[$tierIdx].X + [double]$sorted[$tierIdx].W / 2.0
        $ti = -1; $tGap = 999.0
        for ($i = 0; $i -lt $tierIdx; $i++) {
            $ln0 = $sorted[$i]
            $gap = $baseY - [double]$ln0.Y
            if ($gap -lt 8 -or $gap -gt 60) { continue }
            $pcx = [double]$ln0.X + [double]$ln0.W / 2.0
            if ([Math]::Abs($pcx - $baseCx) -gt 140) { continue }
            if (-not (Test-WayTitleText ([string]$ln0.Text))) { continue }
            $tn0 = ConvertTo-Poe2Norm ([string]$ln0.Text)
            if ($tn0.Length -lt 3) { continue }
            if ($gap -lt $tGap) { $tGap = $gap; $ti = $i }
        }
        if ($ti -ge 0) { $title = ([string]$sorted[$ti].Text).Trim() }
    }
    if (-not $title) {
        # magic/rare waystones embed the name in the tier line, e.g. "DESTRUCTIVE WAYSTONE (TIER 15) OF HEXWARDING"
        $tl2 = (ConvertTo-WayLetters ([string]$sorted[$tierIdx].Text)) -replace 'WAYSTONE', '' -replace 'TIER', ''
        $tierTxt = ([string]$sorted[$tierIdx].Text).Trim()
        if ($tl2.Length -ge 3 -and $tierTxt -match '[A-Za-z].*[A-Za-z]') { $title = $tierTxt }
    }
    $out.Title = $title

    # --- item rarity: normal (plain base line) / magic (affixes in the tier line) /
    #     rare (separate two-word name line above the base line) ------------------
    $tierExtra = (ConvertTo-WayLetters ([string]$sorted[$tierIdx].Text)) -replace 'WAYSTONE', '' -replace 'TIER', ''
    $rarity = 'normal'
    if ($tierExtra.Length -ge 3) { $rarity = 'magic' }
    elseif ($title) { $rarity = 'rare' }
    $out.Rarity = $rarity

    # --- summary stats ----------------------------------------------------------
    $vals = @{ iir = $null; pack = $null; rare = $null; eff = $null; drop = $null }
    $used = @{}
    for ($i = 0; $i -lt $n; $i++) {
        if ($used.ContainsKey($i)) { continue }
        $raw = ([string]$sorted[$i].Text).Trim()
        if (-not $raw) { continue }
        $letters = ConvertTo-WayLetters $raw
        $code = Get-WayLabelCode $letters
        $val = $null; $srcText = $raw
        if ($code) { $val = Get-WayLineNumber $raw }
        else {
            # label and value may be split into two OCR lines
            if ($i + 1 -lt $n) {
                $g = [double]$sorted[$i + 1].Y - [double]$sorted[$i].Y
                $cxA = [double]$sorted[$i].X + [double]$sorted[$i].W / 2.0
                $cxB = [double]$sorted[$i + 1].X + [double]$sorted[$i + 1].W / 2.0
                if ($g -ge 0 -and $g -le 30 -and [Math]::Abs($cxA - $cxB) -le 220) {
                    $raw2 = ([string]$sorted[$i + 1].Text).Trim()
                    $letters2 = $letters + (ConvertTo-WayLetters $raw2)
                    $code2 = Get-WayLabelCode $letters2
                    if ($code2) {
                        $code = $code2
                        $srcText = $raw + ' ' + $raw2
                        $val = Get-WayLineNumber $srcText
                        if ($null -ne $val) { $used[$i + 1] = 1 }
                    }
                }
            }
        }
        if ($code -and $null -eq $val -and $null -ne $Bmp) {
            # whole-panel OCR can miss the roll / drop the label -> re-OCR this line binarized 4x
            try {
                $lt = Read-TabletLineText $Bmp $sorted[$i] $Scale
                if ($lt) {
                    $lt2 = Repair-TabletOcrNumbers $lt
                    $codeL = Get-WayLabelCode (ConvertTo-WayLetters $lt2)
                    if ($codeL) { $code = $codeL }
                    $val = Get-WayLineNumber $lt2
                    $srcText = $lt2
                }
            } catch { }
        }
        if (-not $code) {
            # short numeric line that didn't match a label (whole-panel OCR garbled the
            # label/roll, e.g. "WAYSTONE DROP CHANCE: +55%" -> "+550/0"): re-OCR binarized 4x
            if ($null -ne $Bmp -and $raw.Length -le 48 -and ($raw -match '\d')) {
                try {
                    $lt = Read-TabletLineText $Bmp $sorted[$i] $Scale
                    if ($lt) {
                        $lt2 = Repair-TabletOcrNumbers $lt
                        $code2 = Get-WayLabelCode (ConvertTo-WayLetters $lt2)
                        if ($code2) {
                            $code = $code2
                            $val = Get-WayLineNumber $lt2
                        }
                    }
                    if (-not $code) {
                        # the whole-panel OCR may only have captured the numeric tail; grab a
                        # wide window to the left of the fragment so the label comes along too
                        $so = $sorted[$i]
                        $wx = [int]([double]$so.X - 540.0 * $Scale)
                        if ($wx -lt 0) { $wx = 0 }
                        $wy = [int]([double]$so.Y - 8.0 * $Scale)
                        if ($wy -lt 0) { $wy = 0 }
                        $ww = [int]([double]$so.W + 600.0 * $Scale)
                        $wh = [int]([double]$so.H + 16.0 * $Scale)
                        $c1 = [TblVision]::CropBin($Bmp, $wx, $wy, $ww, $wh, 100)
                        if ($null -ne $c1) {
                            $c2 = [System.Drawing.Bitmap]::new($c1.Width * 4, $c1.Height * 4)
                            $g = [System.Drawing.Graphics]::FromImage($c2)
                            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                            $g.DrawImage($c1, 0, 0, $c2.Width, $c2.Height)
                            $g.Dispose(); $c1.Dispose()
                            $lx = @(Get-Poe2OcrLines $c2 0 0 1.0)
                            $c2.Dispose()
                            foreach ($lw in $lx) {
                                $tt = Repair-TabletOcrNumbers ([string]$lw.Text)
                                $cw = Get-WayLabelCode (ConvertTo-WayLetters $tt)
                                if ($cw) {
                                    $vw = Get-WayLineNumber $tt
                                    if ($null -ne $vw) { $code = $cw; $val = $vw }
                                    break
                                }
                            }
                        }
                    }
                } catch { }
            }
        }
        if (-not $code) { continue }
        if ($null -eq $val -or $val -lt 0 -or $val -gt 400) { continue }
        if ($vals.ContainsKey($code) -and $null -eq $vals[$code]) { $vals[$code] = [int]$val }
    }
    $out.Iir = $vals['iir']; $out.Pack = $vals['pack']; $out.Rare = $vals['rare']; $out.Eff = $vals['eff']; $out.Drop = $vals['drop']
    $got = 0
    foreach ($k in @('iir', 'pack', 'rare', 'eff', 'drop')) { if ($null -ne $vals[$k]) { $got++ } }
    if ($got -eq 0) {
        if ($rarity -eq 'normal') {
            # plain waystone: no rolled summary stats -> price by tier + rarity Normal
            $out.Name = 'Waystone'
            $out.Summary = ('T{0} 普通' -f $tier)
            $out.Ok = $true
            return $out
        }
        $out.Error = 'waystone stats not found'; return $out
    }
    $name = if ($title) { $title } else { 'Waystone' }
    $out.Name = $name
    $parts = @()
    foreach ($l in $script:WayLabels) {
        $v = $vals[$l.Code]
        if ($null -ne $v) { $parts += ('{0}{1}' -f $l.Short, $v) }
    }
    $out.Summary = ('T{0} {1}' -f $tier, ($parts -join ' '))
    $out.Ok = $true
    return $out
}

function New-WaystoneQuery {
    param($Parsed)
    $tier = [int]$Parsed.Tier
    $fl = @{}
    $fl['map_tier'] = @{ min = $tier; max = $tier }
    $sig = @()
    foreach ($l in $script:WayLabels) {
        $prop = switch ([string]$l.Code) { 'iir' { 'Iir' } 'pack' { 'Pack' } 'rare' { 'Rare' } 'eff' { 'Eff' } 'drop' { 'Drop' } }
        $v = $Parsed.$prop
        if ($null -ne $v) {
            $fl[[string]$l.Key] = @{ min = [int]$v }
        }
    }
    foreach ($k in @('iir', 'pack', 'rare', 'eff', 'drop')) {
        $prop = switch ($k) { 'iir' { 'Iir' } 'pack' { 'Pack' } 'rare' { 'Rare' } 'eff' { 'Eff' } 'drop' { 'Drop' } }
        $v = $Parsed.$prop
        if ($null -eq $v) { $sig += ($k + 'x') } else { $sig += ($k + [string]$v) }
    }
    $tf = @{ category = @{ option = 'map.waystone' } }
    $rarity = [string]$Parsed.Rarity
    if ($rarity) { $tf['rarity'] = @{ option = $rarity } }
    $q = @{
        status = @{ option = 'securable' }
        filters = @{
            type_filters = @{ filters = $tf }
            map_filters = @{ filters = $fl }
        }
    }
    $body = @{ query = $q; sort = @{ price = 'asc' } } | ConvertTo-Json -Depth 12 -Compress
    $rTag = if ($rarity) { $rarity } else { 'any' }
    $key = ('way|t{0}|{1}|{2}' -f $tier, $rTag, ($sig -join '|'))
    $name = [string]$Parsed.Name
    if (-not $name) { $name = ('Waystone T{0}' -f $tier) }
    return [pscustomobject]@{ Key = $key; Body = $body; Base = 'Waystone'; Unique = ''; Name = $name; Tier = $tier; Summary = [string]$Parsed.Summary }
}

# Match the fixed two rows of tier selectors independently of the user tab name.
function Test-WaystoneTiers($bmp,[double]$sc) {
    foreach ($y in 217,304) {
        $hits=0
        for ($i=0; $i -lt 8; $i++) {
            $x=[int]((100+94*$i)*$sc)
            $w=[int](34*$sc); $h=[int](5*$sc)
            $top=[TblVision]::MeanGray($bmp,$x,[int]($y*$sc),$w,$h)
            $rim=[TblVision]::MeanGray($bmp,$x,[int](($y+46)*$sc),$w,$h)
            if ($top -lt 34 -and $rim -gt $top+18) { $hits++ }
        }
        if ($hits -lt 6) { return $false }
    }
    return $true
}

function Get-TwWaystoneRarity($bmp,$line) {
    # Sample the tier text itself, ignoring the decorative frame and random name.
    $gold=0; $blue=0; $white=0
    for ($y=[int]$line.Y; $y -lt $line.Y+$line.H; $y+=2) {
        for ($x=[int]$line.X; $x -lt $line.X+$line.W; $x+=2) {
            $p=$bmp.GetPixel($x,$y)
            if ($p.R -gt 205 -and $p.G -gt 185 -and $p.B -lt 145) { $gold++ }
            elseif ($p.B -gt 195 -and $p.B -gt $p.R+45) { $blue++ }
            elseif ($p.R -gt 160 -and $p.G -gt 160 -and $p.B -gt 160) { $white++ }
        }
    }
    if ($gold -ge 8 -and $gold -gt $blue) { return 'rare' }
    if ($blue -ge 8) { return 'magic' }
    if ($white -ge 8) { return 'normal' }
    return ''
}

function Resolve-TwWaystoneTooltip($lines,$bmp,[double]$scale=1) {
    $out=[pscustomobject]@{Ok=$false;Error='未辨識到換界石階級';Rarity='';Tier=0;Name='換界石';Summary=''
        Iir=$null;Pack=$null;Rare=$null;Eff=$null;Drop=$null}
    $header=$null
    foreach ($line in @($lines | Sort-Object Y)) {
        $t=([string]$line.Text).Normalize([Text.NormalizationForm]::FormKC) -replace '\s',''
        if (!$header) {
            $center=$line.X+$line.W/2
            if ($t -match '[換换]界石$') {
                foreach ($adj in $lines) {
                    $gap=$adj.X-($line.X+$line.W)
                    if ($gap -ge -12*$scale -and $gap -lt 40*$scale -and [math]::Abs($adj.Y-$line.Y) -lt 10*$scale) {
                        $center=($line.X+$adj.X+$adj.W)/2
                        $t+=([string]$adj.Text).Normalize([Text.NormalizationForm]::FormKC) -replace '\s',''
                        break
                    }
                }
            }
            if ($t -notmatch '(?:[換换]界石\(?[階阶偕級级]?[級级]|Waystone\(Tier)([0-9]{1,2})(?!\d)') { continue }
            $out.Tier=[int]$Matches[1]
            if ($out.Tier -lt 1 -or $out.Tier -gt 16) { return $out }
            $header=$line
            $out.Rarity=Get-TwWaystoneRarity $bmp $line
            if (!$out.Rarity) { $out.Error='無法確認換界石稀有度'; return $out }
            continue
        }
        if ($line.Y-$header.Y -gt 265*$scale) { break }
        if ([math]::Abs(($line.X+$line.W/2)-$center) -gt 105*$scale) { continue }
        $code=switch -Regex ($t) {
            '^物品稀有度' {'iir';break}
            '^[怪圣]群大小' {'pack';break}
            '^怪物稀有度' {'rare';break}
            '^怪物效能' {'eff';break}
            '^[換换]界石掉落[機机]率' {'drop';break}
        }
        if (!$code) {
            if ($t -match '^[^:;]{1,10}[:;]\+.*%|(?:稀有度|效能|群大小|掉落[機机]率)[:;]\+') { $out.Error="無法確認屬性 $t"; return $out }
            continue
        }
        if ($t -notmatch '%') {
            foreach ($adj in $lines) {
                $gap=$adj.X-($line.X+$line.W)
                if ($gap -ge -12*$scale -and $gap -lt 45*$scale -and [math]::Abs($adj.Y-$line.Y) -lt 10*$scale -and $adj.Text -match '^\+?\d+%$') {
                    $t+=$adj.Text; break
                }
            }
        }
        if ($t -notmatch '^[^0-9+%-]+[+]?(\d{1,3})%$' -or [int]$Matches[1] -gt 400 -or $null -ne $out.$code) {
            $out.Error="無法確認數值 $t"; return $out
        }
        $out.$code=[int]$Matches[1]
        if ($code -eq 'drop') { break }
    }
    if (!$header) { return $out }
    $parts=@(foreach ($label in $script:WayLabels) {
        $v=$out.($label.Code)
        if ($null -ne $v) { "$($label.Short)$v%" }
    })
    if (!$parts.Count -and $out.Rarity -ne 'normal') { $out.Error='未辨識到換界石屬性'; return $out }
    $out.Summary="T$($out.Tier) " + ($parts -join ' ')
    $out.Ok=$true; $out.Error=''
    return $out
}

function Read-TwWaystoneTooltip($bmp,$gy,$scale,$attempt) {
    $y=[int][math]::Max(0,$gy-850*$scale)
    $w=[int][math]::Min($bmp.Width,1250*$scale)
    $h=[int][math]::Min($bmp.Height-$y,$gy-$y+70*$scale)
    $box=[Drawing.Rectangle]::new(0,$y,$w,$h)
    if ($attempt -eq 1) {
        $fast=[TblVision]::WayHeader($bmp,$y,$w,$h,$scale)
        if (!$fast.IsEmpty) { $box=$fast }
        $crop=$bmp.Clone($box,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    } else { $crop=[TblVision]::CropGray($bmp,0,$y,$w,$h) }
    try { $lines=@(Get-ZhLines $crop $box.X $box.Y -Tooltip:($attempt -eq 1 -and !$fast.IsEmpty)) } finally { $crop.Dispose() }
    $result=Resolve-TwWaystoneTooltip $lines $bmp $scale
    if ($attempt -eq 1 -and !$fast.IsEmpty -and ($result.Rarity -notin 'rare','magic' -or $null -eq $result.Drop)) {
        $result.Ok=$false; $result.Error='需要完整辨識'
    }
    return $result
}

# Only real trade keys may act as samples. Estimates never enter trade-prices.json.
function ConvertFrom-WayPriceKey([string]$key) {
    if ($key -notmatch '^way\|t(\d+)\|(normal|magic|rare)\|iir(\d+|x)\|pack(\d+|x)\|rare(\d+|x)\|eff(\d+|x)\|drop(\d+|x)$') {return}
    $v=@(foreach ($i in 3..7) {if ($Matches[$i] -eq 'x') {-1} else {[int]$Matches[$i]}})
    return @{Key=$key; Group="$($Matches[1])|$($Matches[2])"; Values=$v}
}

function Find-WayPriceSample($target,$pool,$prices,[long]$now,$ttl) {
    if (!$target) {return}
    $near=@()
    $pending=$null; $best=100
    foreach ($s in $pool.Values) {
        if ($s.Group -ne $target.Group -or $s.Key -eq $target.Key) {continue}
        $distance=0; $close=$true
        for ($i=0;$i -lt 5;$i++) {
            $a=$target.Values[$i]; $b=$s.Values[$i]
            if (($a -lt 0) -ne ($b -lt 0)) {$close=$false; break}
            $d=[math]::Abs($a-$b)
            if ($i -eq 4) {$d=$d/3.0}
            if ($d -gt 7) {$close=$false; break}
            $distance+=$d
        }
        if (!$close -or $distance -gt 15) {continue}
        $rec=$prices[$s.Key]
        if ($rec -and ($now-$rec.Ts) -lt $ttl) {
            if (!$rec.NotFound -and $rec.Chaos -gt 0) {
                $near+=[pscustomobject]@{Key=$s.Key;Distance=$distance;Price=[double]$rec.Chaos}
            }
        } elseif ($s.Pending -and $distance -le 6 -and $distance -lt $best) {
            $pending=$s.Key; $best=$distance
        }
    }
    if (!$near.Count) {return $pending}
    $nearest=@($near|Sort-Object Distance,Key|Select-Object -First 3)
    $sorted=@($nearest|Sort-Object Price)
    if ($sorted[-1].Price -gt $sorted[0].Price*1.20) {return}
    if ($nearest[0].Distance -le 6) {return $nearest[0].Key}
    if ($sorted.Count -eq 3) {return $sorted[1].Key}
}
