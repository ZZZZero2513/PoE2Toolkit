# PoE2 OCR + name-matching helpers.
# Windows.Media.Ocr (WinRT) works in Windows PowerShell 5.1 (STA).
# Dot-source:  . "$PSScriptRoot\poe2-ocr.ps1"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime

Add-Type -TypeDefinition @'
using System;
namespace Poe2Ocr {
    public static class Match {
        static char Can(char c) {
            switch (c) {
                case '0': return 'O';
                case '1': case 'L': case '|': case 'I': return 'I';
                case '5': return 'S';
                case '8': return 'B';
                case '2': return 'Z';
                case '6': return 'G';
                default: return c;
            }
        }
        public static int Dist(string a, string b) {
            int n = a.Length, m = b.Length;
            if (n == 0) return m;
            if (m == 0) return n;
            int[] prev = new int[m + 1];
            int[] cur = new int[m + 1];
            for (int j = 0; j <= m; j++) prev[j] = j;
            for (int i = 1; i <= n; i++) {
                cur[0] = i;
                for (int j = 1; j <= m; j++) {
                    int cost = Can(a[i - 1]) == Can(b[j - 1]) ? 0 : 1;
                    int d1 = prev[j] + 1, d2 = cur[j - 1] + 1, d3 = prev[j - 1] + cost;
                    int v = d1 < d2 ? d1 : d2;
                    cur[j] = v < d3 ? v : d3;
                }
                int[] t = prev; prev = cur; cur = t;
            }
            return prev[m];
        }
        public static double Sim(string a, string b) {
            int max = a.Length > b.Length ? a.Length : b.Length;
            if (max == 0) return 0;
            return 1.0 - (double)Dist(a, b) / max;
        }
        public static string Best(string[] candidates, string text, double threshold) {
            string best = null; double bs = 0;
            for (int i = 0; i < candidates.Length; i++) {
                double s = Sim(candidates[i], text);
                if (s > bs) { bs = s; best = candidates[i]; }
            }
            return bs >= threshold ? best : null;
        }
    }
}
'@

$script:Poe2OcrEngine = $null
$script:Poe2OcrAsTask = $null
$script:Poe2OcrReady = $false

function Initialize-Poe2Ocr {
    if ($script:Poe2OcrReady) { return $true }
    try {
        [void][Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
        [void][Windows.Media.Ocr.OcrEngine, Windows.Media.Ocr, ContentType=WindowsRuntime]
        [void][Windows.Globalization.Language, Windows.Globalization, ContentType=WindowsRuntime]
        $script:Poe2OcrAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $eng = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
        if (-not $eng) {
            $lang = New-Object Windows.Globalization.Language("en-US")
            $eng = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
        }
        if (-not $eng) { return $false }
        $script:Poe2OcrEngine = $eng
        $script:Poe2OcrReady = $true
        return $true
    } catch { return $false }
}

function Await-Poe2Ocr {
    param($WinRtTask, [Type]$ResultType)
    $asTask = $script:Poe2OcrAsTask.MakeGenericMethod($ResultType)
    $netTask = $asTask.Invoke($null, @($WinRtTask))
    $netTask.Wait(-1) | Out-Null
    return $netTask.Result
}

# OCR a region (in bitmap pixel coords) of a System.Drawing.Bitmap.
# Returns an ArrayList of PSCustomObject: Text, X, Y, W, H (bitmap coords), plus X/Y offset by $OffX/$OffY (screen/region coords).
function Get-Poe2OcrLines {
    param(
        [System.Drawing.Bitmap]$Bmp,
        [int]$OffX = 0,
        [int]$OffY = 0,
        [double]$Scale = 2.0
    )
    $out = New-Object System.Collections.ArrayList
    if (-not (Initialize-Poe2Ocr)) { return $out }
    $w = $Bmp.Width; $h = $Bmp.Height
    if ($w -lt 4 -or $h -lt 4) { return $out }
    $bw = [int][Math]::Max(1, [Math]::Round($w * $Scale))
    $bh = [int][Math]::Max(1, [Math]::Round($h * $Scale))
    $big = New-Object System.Drawing.Bitmap $bw, $bh
    $g = [System.Drawing.Graphics]::FromImage($big)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.PixelOffsetMode = 'HighQuality'
    $g.DrawImage($Bmp, 0, 0, $bw, $bh)
    $g.Dispose()
    $bytes = $null
    $bd = $big.LockBits((New-Object System.Drawing.Rectangle 0, 0, $bw, $bh), 'ReadOnly', 'Format32bppArgb')
    try {
        $bytes = New-Object byte[] ($bd.Stride * $bd.Height)
        [System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $bytes, 0, $bytes.Length)
    } finally { $big.UnlockBits($bd) }
    $big.Dispose()
    $buf = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions]::AsBuffer($bytes)
    $sb = [Windows.Graphics.Imaging.SoftwareBitmap]::CreateCopyFromBuffer($buf, [Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8, $bw, $bh, [Windows.Graphics.Imaging.BitmapAlphaMode]::Premultiplied)
    $res = Await-Poe2Ocr ($script:Poe2OcrEngine.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
    foreach ($ln in $res.Lines) {
        $minX = [double]::MaxValue; $minY = [double]::MaxValue
        $maxX = 0.0; $maxY = 0.0
        foreach ($wd in $ln.Words) {
            $r = $wd.BoundingRect
            if ($r.X -lt $minX) { $minX = $r.X }
            if ($r.Y -lt $minY) { $minY = $r.Y }
            if (($r.X + $r.Width) -gt $maxX) { $maxX = $r.X + $r.Width }
            if (($r.Y + $r.Height) -gt $maxY) { $maxY = $r.Y + $r.Height }
        }
        if ($minX -eq [double]::MaxValue) { continue }
        [void]$out.Add([pscustomobject]@{
            Text = $ln.Text
            X    = [double]($OffX + $minX / $Scale)
            Y    = [double]($OffY + $minY / $Scale)
            W    = [double](($maxX - $minX) / $Scale)
            H    = [double](($maxY - $minY) / $Scale)
        })
    }
    return $out
}

# Uppercase alphanumeric only (removes spaces/punctuation so OCR word-splitting differences do not matter)
function ConvertTo-Poe2Norm {
    param([string]$s)
    if (-not $s) { return "" }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToUpperInvariant().ToCharArray()) {
        if ([char]::IsLetterOrDigit($ch)) { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

# Build a lookup index from the price DB (hashtable: lowercase name -> price object)
function Build-Poe2NameIndex {
    param([hashtable]$Db)
    $norm = New-Object 'System.Collections.Generic.Dictionary[string,string]'
    $byLen = @{}
    $keys = New-Object System.Collections.ArrayList
    foreach ($k in $Db.Keys) {
        $n = ConvertTo-Poe2Norm $k
        if (-not $n) { continue }
        if (-not $norm.ContainsKey($n)) { $norm[$n] = $k }
        $L = $n.Length
        if (-not $byLen.ContainsKey($L)) { $byLen[$L] = New-Object System.Collections.ArrayList }
        [void]$byLen[$L].Add($n)
        [void]$keys.Add($n)
    }
    return @{ Norm = $norm; ByLen = $byLen; All = $keys }
}

# Find the DB name best matching OCR text. Returns lowercase DB key or $null.
function Find-Poe2NameMatch {
    param($Index, [string]$Text, [double]$Threshold = 0.86)
    $n = ConvertTo-Poe2Norm $Text
    if (-not $n) { return $null }
    if ($Index.Norm.ContainsKey($n)) { return $Index.Norm[$n] }
    if ($n.Length -lt 5) { return $null }
    $cands = New-Object System.Collections.ArrayList
    for ($l = [Math]::Max(1, $n.Length - 2); $l -le $n.Length + 2; $l++) {
        if ($Index.ByLen.ContainsKey($l)) {
            foreach ($c in $Index.ByLen[$l]) { [void]$cands.Add($c) }
        }
    }
    if ($cands.Count -eq 0) { return $null }
    $best = [Poe2Ocr.Match]::Best([string[]]$cands.ToArray(), $n, $Threshold)
    if ($best) { return $Index.Norm[$best] }
    return $null
}

# Scan OCR lines for an item name (single line, then adjacent-line joins for wrapped names).
# If CursorX/CursorY are given, only lines whose center is within $MaxDist px of the cursor are considered.
# Returns @{ Name = <db lower key>; Exact = <bool>; Line = <line> } or $null.
function Find-Poe2ItemInLines {
    param(
        $Lines,
        $Index,
        [double]$Threshold = 0.90,
        [int]$CursorX = -99999,
        [int]$CursorY = -99999,
        [int]$MaxDistX = 520,
        [int]$MaxDistY = 900
    )
    if (-not $Lines -or $Lines.Count -eq 0) { return $null }
    $hasCursor = ($CursorX -ne -99999)
    $near = {
        param($ln)
        if (-not $hasCursor) { return $true }
        $cx = $ln.X + $ln.W / 2; $cy = $ln.Y + $ln.H / 2
        if ([Math]::Abs($cx - $CursorX) -gt $MaxDistX) { return $false }
        if ([Math]::Abs($cy - $CursorY) -gt $MaxDistY) { return $false }
        return $true
    }
    # pass 1: single lines (exact)
    foreach ($ln in $Lines) {
        $t = $ln.Text.Trim()
        if ($t.Length -lt 3) { continue }
        if (-not (& $near $ln)) { continue }
        $nn = ConvertTo-Poe2Norm $t
        if ($Index.Norm.ContainsKey($nn)) { return @{ Name = $Index.Norm[$nn]; Exact = $true; Line = $ln } }
    }
    # pass 2: adjacent joins of two lines (exact; only when line boxes look like one wrapped title)
    for ($i = 0; $i -lt $Lines.Count - 1; $i++) {
        $a = $Lines[$i]; $b = $Lines[$i + 1]
        if (-not (& $near $a)) { continue }
        if ([Math]::Abs($a.X - $b.X) -gt 120) { continue }
        if (($b.Y - ($a.Y + $a.H)) -gt 40) { continue }
        $joined = $a.Text.Trim() + " " + $b.Text.Trim()
        $nn = ConvertTo-Poe2Norm $joined
        if ($nn.Length -ge 8 -and $Index.Norm.ContainsKey($nn)) { return @{ Name = $Index.Norm[$nn]; Exact = $true; Line = $a } }
    }
    # pass 3: fuzzy single lines
    foreach ($ln in $Lines) {
        $t = $ln.Text.Trim()
        if ($t.Length -lt 5) { continue }
        if (-not (& $near $ln)) { continue }
        $m = Find-Poe2NameMatch $Index $t $Threshold
        if ($m) { return @{ Name = $m; Exact = $false; Line = $ln } }
    }
    # pass 4: fuzzy two-line joins (stricter: joined strings are prone to false positives)
    $thr2 = [Math]::Max($Threshold, 0.93)
    for ($i = 0; $i -lt $Lines.Count - 1; $i++) {
        $a = $Lines[$i]; $b = $Lines[$i + 1]
        if (-not (& $near $a)) { continue }
        if ([Math]::Abs($a.X - $b.X) -gt 120) { continue }
        if (($b.Y - ($a.Y + $a.H)) -gt 40) { continue }
        $joined = $a.Text.Trim() + " " + $b.Text.Trim()
        $nn = ConvertTo-Poe2Norm $joined
        if ($nn.Length -lt 8) { continue }
        $m = Find-Poe2NameMatch $Index $joined $thr2
        if ($m) { return @{ Name = $m; Exact = $false; Line = $a } }
    }
    return $null
}

# ---------------------------------------------------------------------------
# Runeshape / Expedition list rows:  "1x Rune of Vital Flame", "2x Artificer's Orb"
# OCR often reads "1x" as "lx" or "IX"; handle that in the count group.
# OCR also sometimes drops the count prefix entirely (typically the first rows);
# such lines come back with HasCount = $false and Count = 1, and the caller can
# recover the real count from the small area left of the item name.
# Returns @{ Count = int; Item = string; HasCount = bool } or $null.
function ConvertFrom-Poe2ListRow {
    param([string]$Text)
    if (-not $Text) { return $null }
    $t = $Text.Trim()
    $m = [regex]::Match($t, '^[^0-9A-Za-z]*([0-9Il|]{1,3})\s*[xX×*]\s+(.+)$')
    if (-not $m.Success) {
        # "4x" misread as "4k"/"4K"
        $m = [regex]::Match($t, '^[^0-9A-Za-z]*([0-9Il|]{1,3})\s*[kK]\s+(.+)$')
    }
    if ($m.Success) {
        $raw = $m.Groups[1].Value
        $cnt = 0
        foreach ($ch in $raw.ToCharArray()) {
            if ($ch -eq 'I' -or $ch -eq 'l' -or $ch -eq '|') { $cnt = $cnt * 10 + 1 }
            elseif ([char]::IsDigit($ch)) { $cnt = $cnt * 10 + [int][string]$ch }
        }
        if ($cnt -lt 1) { $cnt = 1 }
        $item = $m.Groups[2].Value.Trim().TrimEnd('|').Trim()
        if ($item.Length -lt 2) { return $null }
        return @{ Count = $cnt; Item = $item; HasCount = $true }
    }
    # No count prefix (OCR dropped "3x"/"1x"): keep as a candidate row; the name is validated by the caller.
    $bare = $t.Trim().TrimEnd('|').Trim()
    if ($bare.Length -lt 4) { return $null }
    return @{ Count = 1; Item = $bare; HasCount = $false }
}

# Runeshape reward rows that name a skill/support gem instead of "Nx <item>":
#   "Skill Level 20: Conductive Runes"   (level-20 skill gem)
#   "Skill: Conductive Runes"            (skill gem, no level shown)
#   "Support: Concussive Runes"          (support gem; support gems have no level)
# Returns @{ Kind = 'skill'|'support'; Level = int (0 when none); Name = string } or $null.
function ConvertFrom-Poe2GemRow {
    param([string]$Text)
    if (-not $Text) { return $null }
    $t = $Text.Trim()
    $m = [regex]::Match($t, '^(Skill|Support)\b\s*(?:Level\s*([0-9Il|]{1,2}))?\s*[:\-;.,]*\s*(.+?)\s*$', 'IgnoreCase')
    if (-not $m.Success) { return $null }
    $kind = 'skill'
    if ($m.Groups[1].Value -ieq 'Support') { $kind = 'support' }
    $lvl = 0
    if ($m.Groups[2].Success -and $m.Groups[2].Value) {
        foreach ($ch in $m.Groups[2].Value.ToCharArray()) {
            if ($ch -eq 'I' -or $ch -eq 'l' -or $ch -eq '|') { $lvl = $lvl * 10 + 1 }
            elseif ([char]::IsDigit($ch)) { $lvl = $lvl * 10 + [int][string]$ch }
        }
    }
    $name = $m.Groups[3].Value.Trim().TrimEnd('|').Trim()
    if ($name.Length -lt 3) { return $null }
    if ($kind -eq 'support') { $lvl = 0 }
    return @{ Kind = $kind; Level = $lvl; Name = $name }
}

# Extract the item count from OCR text of the small area just left of a row's item name
# ("3x", "lx (", "1x I" ...). Returns 0 when no numeric token is found.
function ConvertFrom-Poe2CountText {
    param([string]$Text)
    if (-not $Text) { return 0 }
    $m = [regex]::Match($Text, '([0-9Il|]{1,3})\s*[xX×*]?')
    if (-not $m.Success) { return 0 }
    $raw = $m.Groups[1].Value
    $cnt = 0
    foreach ($ch in $raw.ToCharArray()) {
        if ($ch -eq 'I' -or $ch -eq 'l' -or $ch -eq '|') { $cnt = $cnt * 10 + 1 }
        elseif ([char]::IsDigit($ch)) { $cnt = $cnt * 10 + [int][string]$ch }
    }
    if ($cnt -lt 1) { return 0 }
    return $cnt
}

# Parse OCR lines of a Runeshape list region into rows:
# returns ArrayList of @{ Count; Item; Text; ScreenY; ScreenX; H; HasCount }
# When NameIndex is given, lines without a count prefix are kept only if the
# item name matches the price DB (this drops the "Runeshape Combinations" header
# and other stray text).
function Parse-Poe2ListRows {
    param($Lines, $NameIndex = $null)
    $rows = New-Object System.Collections.ArrayList
    if (-not $Lines) { return $rows }
    foreach ($ln in $Lines) {
        $parsed = ConvertFrom-Poe2ListRow $ln.Text
        if (-not $parsed) { continue }
        if (-not $parsed.HasCount) {
            if (-not $NameIndex) { continue }
            if (-not (Find-Poe2NameMatch $NameIndex $parsed.Item 0.85)) { continue }
        }
        [void]$rows.Add([pscustomobject]@{
            Count    = $parsed.Count
            Item     = $parsed.Item
            Text     = $ln.Text.Trim()
            ScreenX  = $ln.X
            ScreenY  = $ln.Y + $ln.H / 2
            H        = $ln.H
            HasCount = $parsed.HasCount
        })
    }
    return $rows
}
