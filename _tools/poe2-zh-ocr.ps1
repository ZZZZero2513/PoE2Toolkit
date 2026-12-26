Add-Type -AssemblyName Microsoft.VisualBasic
function ConvertTo-ZhKey([string]$text) {
    $text = $text.Normalize([Text.NormalizationForm]::FormKC) -replace '[^\p{L}\d]', ''
    return [Microsoft.VisualBasic.Strings]::StrConv($text, 256, 2052)
}

# Index each possible single missing Han character once. A null entry means
# different rewards share the fragment and no looser matcher should retry it.
function New-ZhOmissionIndex($names) {
    $result=@{}
    foreach ($full in $names.Keys) {
        if ($full.Length -lt 4) {continue}
        for ($i=0;$i -lt $full.Length;$i++) {
            if ($full[$i] -notmatch '[\u3400-\u9fff]') {continue}
            $part=$full.Remove($i,1)
            if ($names.ContainsKey($part)) {continue}
            if (!$result.ContainsKey($part)) {
                $result[$part]=$full
            } elseif ($result[$part] -and [string]$names[$result[$part]] -ne [string]$names[$full]) {
                $result[$part]=$null
            }
        }
    }
    return $result
}

function Initialize-ZhNames {
    if ($script:zhNames) { return }
    $data = Get-Content (Join-Path $script:toolsDirData 'poe2-zh-names.json') -Encoding UTF8 -Raw | ConvertFrom-Json
    $index = @{}
    $names = @{}
    $bases = @{}
    foreach ($prop in $data.Items.PSObject.Properties) {
        $item = $prop.Value
        $names[$prop.Name] = $item
        foreach ($lang in 'Cn','Tw') {
            $title = $item.($lang+'Name')
            if ($title -and $item.$lang.StartsWith($title+' ')) {
                $base = ConvertTo-ZhKey $item.$lang.Substring($title.Length)
                if (!$bases.ContainsKey($base)) { $bases[$base] = @() }
                $bases[$base] += @{Id=$prop.Name; Title=(ConvertTo-ZhKey $title)}
            }
        }
        foreach ($alias in @($item.CnName,$item.TwName,$item.Cn,$item.Tw)) {
            if (!$alias) { continue }
            $key = ConvertTo-ZhKey $alias
            if (!$index.ContainsKey($key)) { $index[$key] = @() }
            if ($index[$key] -notcontains $prop.Name) { $index[$key] += $prop.Name }
        }
    }
    $script:zhBases = $bases
    $script:zhIndex = $index
    $script:zhNames = $names
}

function Find-ZhItem([string]$text, [switch]$Approximate) {
    Initialize-ZhNames
    $key = ConvertTo-ZhKey $text
    $hits = $script:zhIndex[$key]
    if (!$hits -and $Approximate -and $key -match '^(?:高阶?|高级|完美)?蜕燮石$') {
        $key=$key.Replace('燮','变')
        $hits=$script:zhIndex[$key]
    }
    if (!$hits -and $Approximate -and $key.Length -ge 3) {
        if (!$script:zhOmissions) { $script:zhOmissions=New-ZhOmissionIndex $script:zhIndex }
        if ($script:zhOmissions.ContainsKey($key)) {
            $full=$script:zhOmissions[$key]
            # A partial price dictionary cannot establish a missing high/low marker.
            if (!$full -or ($key.StartsWith('阶') -and $full -match '^[高低]阶')) {return}
            $hits=$script:zhIndex[$full]
        }
    }
    # In counted Expedition rows RapidOCR merges 殲滅 into 减. Keep this
    # correction specific to the complete rune name, never the shared suffix.
    if (!$hits -and $Approximate -and $key -eq '减保护符文') {
        $hits=$script:zhIndex['歼灭保护符文']
    }
    # RapidOCR can emit both forms of the same glyph (e.g. 玻璃弹彈珠).
    if (!$hits -and $Approximate -and $key -match '([\u3400-\u9fff])\1') {
        $hits = $script:zhIndex[($key -replace '([\u3400-\u9fff])\1','$1')]
    }
    # Counted short alloys can lose one prefix glyph. Require the full suffix,
    # the same length and a unique item across both Chinese dictionaries.
    $shortAlloy=$key -match '^[\u3400-\u9fff]{2}合金$'
    if (!$hits -and $Approximate -and ($key.Length -ge 6 -or $shortAlloy) -and $key -notmatch '\d') {
        $hits = @()
        foreach ($candidate in $script:zhIndex.Keys) {
            if ($shortAlloy -and ($candidate.Length -ne 4 -or !$candidate.EndsWith('合金'))) { continue }
            if ([Math]::Abs($candidate.Length-$key.Length) -le 1 -and [Poe2Ocr.Match]::Dist($candidate,$key) -eq 1) {
                foreach ($id in $script:zhIndex[$candidate]) {
                    if ($hits -notcontains $id) { $hits += $id }
                }
            }
        }
    }
    if ($hits.Count -eq 1) { return $hits[0] }
    if ($hits.Count -gt 1) { Write-KitLog "中文重名，跳过 $text ($hits)" "zh-$key" 60 }
}

function Get-ZhDisplay([string]$name, [string]$displayLanguage=$script:Language) {
    if ($displayLanguage -ne 'en' -and $name) {
        Initialize-ZhNames
        $entry = $script:zhNames[$name]
        if ($displayLanguage -eq 'tw' -and $entry.TwName) { return $entry.TwName }
        if ($entry.CnName) { return $entry.CnName }
        if ($entry.TwName) { return $entry.TwName }
    }
    return $name
}

function Stop-ZhOcr {
    $proc = $script:zhWorker
    if ($proc) {
        try { if (!$proc.HasExited) { $proc.Kill() } } finally { $proc.Dispose(); $script:zhWorker = $null }
    }
}

function Get-ZhLines($bitmap, $x=0, $y=0, [switch]$Tooltip) {
    $stream = New-Object IO.MemoryStream
    try {
        if (!$script:zhWorker -or $script:zhWorker.HasExited) {
            Stop-ZhOcr
            $info = New-Object Diagnostics.ProcessStartInfo
            $info.FileName = 'python.exe'
            $info.Arguments = '"' + (Join-Path $script:toolsDirData 'poe2-zh-ocr.py') + '"'
            $info.UseShellExecute = $false
            $info.CreateNoWindow = $true
            $info.RedirectStandardInput = $info.RedirectStandardOutput = $true
            $script:zhWorker = [Diagnostics.Process]::Start($info)
        }
        $bitmap.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
        $payload = [Convert]::ToBase64String($stream.ToArray())
        if ($Tooltip) { $payload = 'T:' + $payload }
        $write = $script:zhWorker.StandardInput.WriteLineAsync($payload)
        if (!$write.Wait(6000)) { throw 'OCR input timeout' }
        $read = $script:zhWorker.StandardOutput.ReadLineAsync()
        if (!$read.Wait(10000)) { throw 'OCR timeout' }
        if (!$read.Result) { if ($script:englishUI) {throw 'Check Python and rapidocr_onnxruntime'}; throw '请检查 Python 和 rapidocr_onnxruntime' }
        $response = $read.Result | ConvertFrom-Json
        if ($response.error) { throw $response.error }
        foreach ($line in $response.lines) {
            $line.X += $x
            $line.Y += $y
            $line
        }
    } catch {
        Stop-ZhOcr
        Write-KitLog "中文 OCR 失败: $_" 'zh-ocr' 30
        throw
    } finally { $stream.Dispose() }
}

function Find-RitualTitle($lines,$cx,$cy) {
    if ($script:Language -eq 'en') { return Find-Poe2ItemInLines $lines $script:nameIndex 0.90 $cx $cy 520 900 }
    # Reject fuzzy titles and competing matches. A truncated title requires independent evidence.
    $found = @{}
    foreach ($line in $lines) {
        if ($line.Score -lt 0.65 -or [Math]::Abs($line.X+$line.W/2-$cx) -gt 520 -or [Math]::Abs($line.Y+$line.H/2-$cy) -gt 900) { continue }
        $key = Find-ZhItem $line.Text
        # RapidOCR often drops 還. Require the item-specific gold/vendor line in the same tooltip.
        if (!$key -and (ConvertTo-ZhKey $line.Text) -match '^([选遗遵])?价之兆$') {
            foreach ($detail in $lines) {
                $dy = ($detail.Y - $line.Y) / [Math]::Max(1,[int]$line.H)
                $dx = [Math]::Abs($detail.X + $detail.W/2 - $line.X - $line.W/2)
                if ($dy -lt 2 -or $dy -gt 8 -or $dx -gt 3*$line.H -or $detail.Score -lt 0.65) { continue }
                if ((ConvertTo-ZhKey $detail.Text) -match '金价值.{0,4}商人') {
                    $key = Find-ZhItem '還價之兆'
                    break
                }
            }
        }
        if ($key -and $script:db.ContainsKey($key)) { $found[$key] = $true }
        # A unique equipment base directly beneath a title can confirm a one-glyph OCR error.
        $title = ConvertTo-ZhKey $line.Text
        if ($key -or $title.Length -lt 5 -or $title.Length -gt 16 -or $line.H -le 0) { continue }
        foreach ($below in $lines) {
            $gap = ($below.Y - $line.Y) / $line.H
            if ($gap -lt 0.65 -or $gap -gt 1.6 -or $below.Score -lt 0.65) { continue }
            if ([Math]::Abs($below.X + $below.W/2 - $line.X - $line.W/2) -gt $line.H) { continue }
            foreach ($candidate in $script:zhBases[(ConvertTo-ZhKey $below.Text)]) {
                if ($candidate.Title.Length -eq $title.Length -and [Poe2Ocr.Match]::Dist($candidate.Title,$title) -eq 1 -and $script:db.ContainsKey($candidate.Id)) {
                    $found[$candidate.Id] = $true
                }
            }
        }
    }
    if ($found.Count -eq 1) { return @{Name=@($found.Keys)[0]} }
}

# Exact trade types indexed by gem kind. Keep roman numeral tiers in the name.
function Initialize-TwGemIndex {
    if ($script:twGemIndex) {return}
    $raw=Get-Content (Join-Path $script:toolsDirData 'poe2-gems-tw.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $index=@{skill=@{};support=@{}}
    foreach ($kind in 'skill','support') {
        foreach ($pair in $raw.$kind.PSObject.Properties) {
            $key=$pair.Name.Normalize([Text.NormalizationForm]::FormKC) -replace '\s',''
            $index[$kind][$key]=[string]$pair.Value
        }
    }
    $script:twGemIndex=$index
}

function ConvertFrom-TwGemRow($text,$line) {
    $t=$text.Normalize([Text.NormalizationForm]::FormKC) -replace '\s',''
    if ($t -notmatch '^(技能|輔助|辅助)(?:寶石|宝石)?(?:[（(]?等[級级](\d{1,2})[）)]?)?[:;](.+)$') {return}
    $kind=if ($Matches[1] -eq '技能') {'skill'} else {'support'}
    $name=$Matches[3]
    $level=[int]$Matches[2]
    if ($name -match '^(.+)\(等[級级](\d{1,2})\)$') {
        $name=$Matches[1]
        if ($level -and $level -ne [int]$Matches[2]) {return}
        $level=[int]$Matches[2]
    }
    if ($kind -eq 'support') {$level=0}
    Initialize-TwGemIndex
    if (!$script:twGemIndex[$kind].ContainsKey($name) -and $name.Length -ge 3) {
        if (!$script:twGemOmissions) {$script:twGemOmissions=@{}}
        if (!$script:twGemOmissions[$kind]) {
            $script:twGemOmissions[$kind]=New-ZhOmissionIndex $script:twGemIndex[$kind]
        }
        $full=$script:twGemOmissions[$kind][$name]
        if ($full) {$name=$full}
    }
    $tradeName=$script:twGemIndex[$kind][$name]
    $row=[ordered]@{Count=1;Item=$name;Text=$line.Text;DisplayName=$name
        ScreenX=$line.X;ScreenY=$line.Y+$line.H/2;H=$line.H;HasCount=$true;IsGem=$true;ZhKey=$null}
    if ($tradeName -and $level -le 20) {
        $row.Item=$tradeName
        $row.GemKind=$kind
        $row.GemLevel=$level
    }
    return [pscustomobject]$row
}

function Get-ZhRows($lines) {
    foreach ($line in $lines) {
        if ($line.Text -notmatch '[\u3400-\u9fff]') { continue }
        $text = $line.Text.Normalize([Text.NormalizationForm]::FormKC).Trim()
        if ($text -match '^(技能|輔助|辅助)') {
            $gem=ConvertFrom-TwGemRow $text $line
            if ($gem) { $gem; continue }
        }
        if ($text -eq '維里西姆堆') {
            [pscustomobject]@{Count=1;Item=$text;Text=$text;ZhKey=$null;IsCategory=$true;CategoryHint=$(if ($script:englishUI) {'Quantity unspecified'} else {'數量未指定'})
                ScreenX=$line.X;ScreenY=$line.Y+$line.H/2;H=$line.H;HasCount=$false}
            continue
        }
        $count = 1
        $hasCount = $text -match '^[^\p{L}\d]*([0-9Il|]{1,3})\s*[x×*]\s*(.+)$'
        if ($hasCount) {
            $count = [int]($Matches[1] -creplace '[Il|]','1')
            $text = $Matches[2]
        } else {
            foreach ($prefix in $lines) {
                $gap = $line.X - $prefix.X - $prefix.W
                if ($gap -ge -4 -and $gap -lt 65 -and [Math]::Abs($prefix.Y+$prefix.H/2-$line.Y-$line.H/2) -lt $line.H/2 -and $prefix.Text -match '^\s*(\d{1,3})\s*[x×*]\s*$') {
                    $count = [int]$Matches[1]; $hasCount = $true; break
                }
            }
        }
        # Generic rewards have no individual trade listing or quantity prefix.
        if ((ConvertTo-ZhKey $text) -match '^[传傅]奇饰品$') {
            [pscustomobject]@{Count=$count; Item='傳奇飾品'; ZhKey=$null; Text='傳奇飾品'; IsCategory=$true
                ScreenX=$line.X; ScreenY=$line.Y+$line.H/2; H=$line.H; HasCount=$hasCount}
            continue
        }
        $id = Find-ZhItem $text -Approximate:$hasCount
        if (!$id -and !$hasCount) { continue }
        if ($id -and $hasCount -and $script:zhOmissions -and $script:zhOmissions[(ConvertTo-ZhKey $text)]) {
            $text=Get-ZhDisplay $id 'tw'
        }
        [pscustomobject]@{Count=$count; Item=$text; ZhKey=$id; Text=$line.Text; ScreenX=$line.X
            ScreenY=$line.Y+$line.H/2; H=$line.H; HasCount=$hasCount}
    }
}




