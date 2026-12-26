# ============================================================================
#  PoE2 tablet tooltip helper (Stash -> frag -> Tablets)
#  - TblVision: fast grayscale/contrast image helpers + fuzzy stat matching
#  - Resolve-TabletTooltip: parse OCR lines of a tablet tooltip into
#    base / unique name / matched explicit stat filters
#  - New-TabletQuery: build the trade2 search body + queue key
#  Dot-sourced by poe2-toolkit.ps1 (after poe2-ocr.ps1).
# ============================================================================
Add-Type -AssemblyName System.Drawing

Add-Type -ReferencedAssemblies 'System.Drawing' -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class TblVision {
    // Detect yellow rare titles or the first blue magic title, skipping short tier numerals.
    public static Rectangle WayHeader(Bitmap src,int top,int width,int height,double sc) {
        int best=0,cx=0,cy=0,bx=0,by=-1;
        BitmapData data=src.LockBits(new Rectangle(0,top,width,height),ImageLockMode.ReadOnly,PixelFormat.Format24bppRgb);
        try {
            byte[] row=new byte[width*3];
            for(int y=0;y<height;y+=2) {
                Marshal.Copy(IntPtr.Add(data.Scan0,y*data.Stride),row,0,row.Length);
                int sum=0,n=0,blue=0,bs=0;
                for(int x=0;x<width;x++) {
                    int b=row[x*3],g=row[x*3+1],r=row[x*3+2];
                    if(r>217 && g>190 && b<120 && g>b+90) {sum+=x;n++;}
                    if(b>210 && r<150 && g>122 && g<175 && b>g+70) {bs+=x;blue++;}
                }
                if(n>best){best=n;cx=sum/n;cy=y+top;}
                if(by<0 && blue>38*sc){by=y+top;bx=bs/blue;}
            }
        } finally {src.UnlockBits(data);}
        int half=250;
        if(best<34*sc) {
            if(by<0) return Rectangle.Empty;
            cx=bx;cy=by;half=330;
        }
        int left=Math.Max(0,cx-(int)(half*sc)),start=Math.Max(top,cy-(int)(68*sc));
        return new Rectangle(left,start,Math.Min(width-left,(int)(2*half*sc)),Math.Min(top+height-start,(int)(365*sc)));
    }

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
    static int Dist(string a, string b) {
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

    // Grayscale + contrast stretch:  v = clamp((gray - 30) * 255 / 170, 0, 255)
    public static Bitmap CropGray(Bitmap src, int rx, int ry, int rw, int rh) {
        if (rx < 0) { rw += rx; rx = 0; }
        if (ry < 0) { rh += ry; ry = 0; }
        if (rx + rw > src.Width) rw = src.Width - rx;
        if (ry + rh > src.Height) rh = src.Height - ry;
        if (rw < 4 || rh < 4) return new Bitmap(4, 4);
        Bitmap dst = new Bitmap(rw, rh, PixelFormat.Format24bppRgb);
        Rectangle sr = new Rectangle(rx, ry, rw, rh);
        BitmapData sd = src.LockBits(sr, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        BitmapData dd = dst.LockBits(new Rectangle(0, 0, rw, rh), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
        try {
            int sstr = sd.Stride, dstr = dd.Stride;
            byte[] sb = new byte[sstr * rh];
            Marshal.Copy(sd.Scan0, sb, 0, sb.Length);
            byte[] db = new byte[dstr * rh];
            for (int y = 0; y < rh; y++) {
                int so = y * sstr, dob = y * dstr;
                for (int x = 0; x < rw; x++) {
                    int i = so + x * 4;
                    int b = sb[i], g = sb[i + 1], r = sb[i + 2];
                    double gray = 0.114 * b + 0.587 * g + 0.299 * r;
                    int v = (int)((gray - 30.0) * 255.0 / 170.0);
                    if (v < 0) v = 0; else if (v > 255) v = 255;
                    int o = dob + x * 3;
                    db[o] = (byte)v; db[o + 1] = (byte)v; db[o + 2] = (byte)v;
                }
            }
            Marshal.Copy(db, 0, dd.Scan0, db.Length);
        } finally {
            src.UnlockBits(sd);
            dst.UnlockBits(dd);
        }
        return dst;
    }

    // Grayscale + hard threshold: keeps bright tooltip text, drops the dim game UI showing through
    public static Bitmap CropBin(Bitmap src, int rx, int ry, int rw, int rh, int thr) {
        if (rx < 0) { rw += rx; rx = 0; }
        if (ry < 0) { rh += ry; ry = 0; }
        if (rx + rw > src.Width) rw = src.Width - rx;
        if (ry + rh > src.Height) rh = src.Height - ry;
        if (rw < 4 || rh < 4) return new Bitmap(4, 4);
        Bitmap dst = new Bitmap(rw, rh, PixelFormat.Format24bppRgb);
        Rectangle sr = new Rectangle(rx, ry, rw, rh);
        BitmapData sd = src.LockBits(sr, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        BitmapData dd = dst.LockBits(new Rectangle(0, 0, rw, rh), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
        try {
            int sstr = sd.Stride, dstr = dd.Stride;
            byte[] sb = new byte[sstr * rh];
            Marshal.Copy(sd.Scan0, sb, 0, sb.Length);
            byte[] db = new byte[dstr * rh];
            for (int y = 0; y < rh; y++) {
                int so = y * sstr, dob = y * dstr;
                for (int x = 0; x < rw; x++) {
                    int i = so + x * 4;
                    double gray = 0.114 * sb[i] + 0.587 * sb[i + 1] + 0.299 * sb[i + 2];
                    byte v = gray >= thr ? (byte)255 : (byte)0;
                    int o = dob + x * 3;
                    db[o] = v; db[o + 1] = v; db[o + 2] = v;
                }
            }
            Marshal.Copy(db, 0, dd.Scan0, db.Length);
        } finally {
            src.UnlockBits(sd);
            dst.UnlockBits(dd);
        }
        return dst;
    }

    public static double MeanGray(Bitmap src, int rx, int ry, int rw, int rh) {
        if (rx < 0) { rw += rx; rx = 0; }
        if (ry < 0) { rh += ry; ry = 0; }
        if (rx + rw > src.Width) rw = src.Width - rx;
        if (ry + rh > src.Height) rh = src.Height - ry;
        if (rw <= 0 || rh <= 0) return 0;
        double sum = 0; int cnt = 0;
        BitmapData sd = src.LockBits(new Rectangle(rx, ry, rw, rh), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        try {
            int st = sd.Stride;
            byte[] sb = new byte[st * rh];
            Marshal.Copy(sd.Scan0, sb, 0, sb.Length);
            for (int y = 0; y < rh; y += 2) {
                int so = y * st;
                for (int x = 0; x < rw; x += 2) {
                    int i = so + x * 3;
                    sum += 0.114 * sb[i] + 0.587 * sb[i + 1] + 0.299 * sb[i + 2];
                    cnt++;
                }
            }
        } finally { src.UnlockBits(sd); }
        return cnt > 0 ? sum / cnt : 0;
    }

    // mean(R - B): separates the orange active sub-tab from the dark inactive ones
    public static double MeanWarmth(Bitmap src, int rx, int ry, int rw, int rh) {
        if (rx < 0) { rw += rx; rx = 0; }
        if (ry < 0) { rh += ry; ry = 0; }
        if (rx + rw > src.Width) rw = src.Width - rx;
        if (ry + rh > src.Height) rh = src.Height - ry;
        if (rw <= 0 || rh <= 0) return 0;
        double sum = 0; int cnt = 0;
        BitmapData sd = src.LockBits(new Rectangle(rx, ry, rw, rh), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        try {
            int st = sd.Stride;
            byte[] sb = new byte[st * rh];
            Marshal.Copy(sd.Scan0, sb, 0, sb.Length);
            for (int y = 0; y < rh; y += 2) {
                int so = y * st;
                for (int x = 0; x < rw; x += 2) {
                    int i = so + x * 3;
                    sum += (sb[i + 2] - sb[i]);
                    cnt++;
                }
            }
        } finally { src.UnlockBits(sd); }
        return cnt > 0 ? sum / cnt : 0;
    }

    // returns "index|score"; index -1 when nothing is close
    public static string BestStat(string lineNorm, string[] norms) {
        if (string.IsNullOrEmpty(lineNorm) || norms == null) return "-1|0";
        int bi = -1; double bs = 0;
        int ll = lineNorm.Length;
        for (int i = 0; i < norms.Length; i++) {
            string t = norms[i];
            if (string.IsNullOrEmpty(t)) continue;
            int tl = t.Length;
            int lim = Math.Max(5, ll / 4);
            if (Math.Abs(tl - ll) > lim) continue;
            double s = Sim(lineNorm, t);
            if (s > bs) { bs = s; bi = i; }
        }
        return bi + "|" + bs.ToString("0.0000", System.Globalization.CultureInfo.InvariantCulture);
    }
}
'@

$script:TblBases = @(
    @{ Base = 'Abyss Tablet'; Norm = 'ABYSSTABLET' },
    @{ Base = 'Breach Tablet'; Norm = 'BREACHTABLET' },
    @{ Base = 'Delirium Tablet'; Norm = 'DELIRIUMTABLET' },
    @{ Base = 'Expedition Tablet'; Norm = 'EXPEDITIONTABLET' },
    @{ Base = 'Irradiated Tablet'; Norm = 'IRRADIATEDTABLET' },
    @{ Base = 'Temple Tablet'; Norm = 'TEMPLETABLET' },
    @{ Base = 'Overseer Tablet'; Norm = 'OVERSEERTABLET' },
    @{ Base = 'Ritual Tablet'; Norm = 'RITUALTABLET' }
)
$script:TblUniques = @(
    @{ Name = 'Clear Skies'; Norm = 'CLEARSKIES'; Base = 'Delirium Tablet' },
    @{ Name = 'Cruel Hegemony'; Norm = 'CRUELHEGEMONY'; Base = 'Overseer Tablet' },
    @{ Name = 'Forgotten By Time'; Norm = 'FORGOTTENBYTIME'; Base = 'Expedition Tablet' },
    @{ Name = 'Freedom of Faith'; Norm = 'FREEDOMOFFAITH'; Base = 'Ritual Tablet' },
    @{ Name = 'Mastered Domain'; Norm = 'MASTEREDDOMAIN'; Base = 'Irradiated Tablet' },
    @{ Name = 'Season of the Hunt'; Norm = 'SEASONOFTHEHUNT'; Base = 'Overseer Tablet' },
    @{ Name = 'The Grand Project'; Norm = 'THEGRANDPROJECT'; Base = 'Irradiated Tablet' },
    @{ Name = 'Unforeseen Consequences'; Norm = 'UNFORESEENCONSEQUENCES'; Base = 'Abyss Tablet' },
    @{ Name = 'Visions of Paradise'; Norm = 'VISIONSOFPARADISE'; Base = 'Irradiated Tablet' },
    @{ Name = 'Wraeclast Besieged'; Norm = 'WRAECLASTBESIEGED'; Base = 'Breach Tablet' }
)

$script:TblStatsLoaded = $false
$script:TblStatIds = @()
$script:TblStatTexts = @()
$script:TblStatNorms = @()
$script:TblBaseMods = @{}

# uppercase A-Z and '#' (digit runs collapse to a single '#'), everything else dropped
function ConvertTo-TabletStatNorm {
    param([string]$Text)
    if (-not $Text) { return '' }
    $t = $Text.ToUpperInvariant()
    $sb = New-Object System.Text.StringBuilder
    $lastHash = $false
    foreach ($ch in $t.ToCharArray()) {
        if (($ch -ge '0' -and $ch -le '9') -or ($ch -eq '#')) {
            if (-not $lastHash) { [void]$sb.Append('#'); $lastHash = $true }
        } elseif ($ch -ge 'A' -and $ch -le 'Z') {
            [void]$sb.Append($ch); $lastHash = $false
        }
    }
    return $sb.ToString()
}

function Initialize-TabletStats {
    param([string]$Dir)
    if ($script:TblStatsLoaded) { return $true }
    if (-not $Dir) {
        if ($PSScriptRoot) { $Dir = $PSScriptRoot }
        elseif ($global:Poe2ToolsDir) { $Dir = [string]$global:Poe2ToolsDir }
        else { $Dir = (Join-Path (Get-Location).Path '_tools') }
    }
    $p = Join-Path $Dir 'poe2-trade-stats.txt'
    if (-not (Test-Path -LiteralPath $p)) { return $false }
    $ids = New-Object System.Collections.ArrayList
    $txs = New-Object System.Collections.ArrayList
    $nms = New-Object System.Collections.ArrayList
    try {
        foreach ($ln in [System.IO.File]::ReadAllLines($p, [System.Text.Encoding]::UTF8)) {
            if (-not $ln) { continue }
            $i = $ln.IndexOf("`t")
            if ($i -le 0) { continue }
            $id = $ln.Substring(0, $i).Trim()
            $tx = $ln.Substring($i + 1).Trim()
            if (-not $id -or -not $tx) { continue }
            $norm = ConvertTo-TabletStatNorm $tx
            if (-not $norm) { continue }
            [void]$ids.Add($id); [void]$txs.Add($tx); [void]$nms.Add($norm)
        }
    } catch { return $false }
    if ($ids.Count -eq 0) { return $false }
    $script:TblStatIds = [string[]]$ids.ToArray([string])
    $script:TblStatTexts = [string[]]$txs.ToArray([string])
    $script:TblStatNorms = [string[]]$nms.ToArray([string])
    try {
        $mp = Join-Path $Dir 'poe2-tablet-mods.json'
        if (Test-Path -LiteralPath $mp) {
            $mj = ConvertFrom-Json ([System.IO.File]::ReadAllText($mp, [System.Text.Encoding]::UTF8))
            $bm = @{}
            foreach ($e in @($mj.Mods)) {
                $bn = [string]$e.Base
                if (-not $bm.ContainsKey($bn)) { $bm[$bn] = New-Object System.Collections.ArrayList }
                [void]$bm[$bn].Add(@{ Kind = [string]$e.Kind; Name = [string]$e.Name; StatId = [string]$e.StatId; Template = [string]$e.Template; Norm = [string]$e.Norm; HasValue = [bool]$e.HasValue; Negate = [bool]($e.PSObject.Properties['Negate'] -and $e.Negate) })
            }
            foreach ($k in @($bm.Keys)) { $script:TblBaseMods[$k] = @($bm[$k].ToArray()) }
        }
    } catch { }
    $script:TblStatsLoaded = $true
    return $true
}

# fix OCR number look-alikes (e.g. "1O%" -> "10%", "l7%" -> "17%")
function Repair-TabletOcrNumbers {
    param([string]$Text)
    if (-not $Text) { return $Text }
    $t = $Text
    try {
        $rx = New-Object System.Text.RegularExpressions.Regex('(?<![A-Za-z0-9])([0-9OoIl\|SBZGs]+)(\s*%)')
        $t = $rx.Replace($t, {
            param($m)
            $tok = $m.Groups[1].Value
            $tok = $tok.Replace('O', '0').Replace('o', '0').Replace('I', '1').Replace('l', '1').Replace('|', '1').Replace('S', '5').Replace('B', '8').Replace('Z', '2').Replace('G', '6').Replace('s', '5')
            return $tok + $m.Groups[2].Value
        })
    } catch { }
    return $t
}

# Re-OCR a single tooltip line at 4x after hard binarization.
# Thresholding drops the dim stash UI showing through the translucent tooltip
# (stack counts, tabs) which otherwise confuses the OCR engine.
function Read-TabletLineText {
    param($Bmp, $Line, [double]$Scale = 1.0)
    if ($null -eq $Bmp -or $null -eq $Line) { return '' }
    try {
        $x = [int][Math]::Max(0, (([double]$Line.X - 14) * $Scale))
        $y = [int][Math]::Max(0, (([double]$Line.Y - 8) * $Scale))
        $w = [int]([Math]::Max(24, ([double]$Line.W + 28) * $Scale))
        $h = [int]([Math]::Max(14, ([double]$Line.H + 16) * $Scale))
        $crop = [TblVision]::CropBin($Bmp, $x, $y, $w, $h, 100)
        $ls = @(Get-Poe2OcrLines $crop 0 0 4.0)
        $crop.Dispose()
        $txt = ''
        foreach ($l in $ls) { $txt += ' ' + [string]$l.Text }
        return (Repair-TabletOcrNumbers $txt.Trim())
    } catch { return '' }
}

# Re-OCR a single tooltip line at high scale (4x) and return its first number.
function Read-TabletLineValue {
    param($Bmp, $Line, [double]$Scale = 1.0)
    try {
        $txt = Read-TabletLineText $Bmp $Line $Scale
        if (-not $txt) { return $null }
        $mv = [regex]::Match($txt, '(\d+(?:[.,]\d+)?)\s*%')
        if (-not $mv.Success) { $mv = [regex]::Match($txt, '(\d+(?:[.,]\d+)?)') }
        if (-not $mv.Success) { return $null }
        $d = 0.0
        $vs = $mv.Groups[1].Value.Replace(',', '.')
        if ([double]::TryParse($vs, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    } catch { }
    return $null
}

function Resolve-TabletTooltip {
    param($Lines, $Bmp = $null, [double]$Scale = 1.0)
    $out = [pscustomobject]@{
        Ok = $false; Base = ''; Unique = ''; Title = ''; Name = ''; Rarity = ''; Mods = @(); Error = ''
    }
    if (-not $Lines) { $out.Error = 'no lines'; return $out }
    if (-not (Initialize-TabletStats)) { $out.Error = 'stat templates missing'; return $out }
    $tl = New-Object System.Collections.ArrayList
    foreach ($ln in @($Lines)) {
        if ($null -eq $ln) { continue }
        $t = [string]$ln.Text
        if (-not $t) { continue }
        $cx = [double]$ln.X + [double]$ln.W / 2.0
        if ($cx -lt 90 -or $cx -gt 900) { continue }
        if ([double]$ln.Y -gt 1250) { continue }
        [void]$tl.Add($ln)
    }
    if ($tl.Count -lt 2) { $out.Error = 'no text'; return $out }
    $sorted = @($tl | Sort-Object @{Expression={[double]$_.Y}}, @{Expression={[double]$_.X}})

    # --- base type line -----------------------------------------------------
    $bi = -1; $bScore = 0.0; $base = $null
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        $norm = ConvertTo-Poe2Norm ([string]$sorted[$i].Text)
        if ($norm.Length -lt 8) { continue }
        foreach ($b in $script:TblBases) {
            $s = [TblVision]::Sim($b.Norm, $norm)
            if ($s -gt $bScore) { $bScore = $s; $bi = $i; $base = $b }
        }
    }
    if ($bScore -lt 0.78) {
        # magic tablets embed the base in the item name, e.g. "IRRADIATED TABLET OF THE SUMMONING"
        $bScore = 0.0
        for ($i = 0; $i -lt $sorted.Count; $i++) {
            $norm = ConvertTo-Poe2Norm ([string]$sorted[$i].Text)
            if ($norm.Length -lt 8) { continue }
            foreach ($b in $script:TblBases) {
                if ($norm.Contains($b.Norm)) {
                    if (0.9 -gt $bScore) { $bScore = 0.9; $bi = $i; $base = $b }
                }
            }
        }
    }
    if ($bi -lt 0 -or $bScore -lt 0.78) { $out.Error = 'base not found'; return $out }
    $out.Base = [string]$base.Base
    $baseY = [double]$sorted[$bi].Y

    # --- title line (item name sits ~20-45px above the base line, centered) ---
    $title = ''
    $baseCx = [double]$sorted[$bi].X + [double]$sorted[$bi].W / 2.0
    $ti = -1; $tGap = 999.0
    for ($i = 0; $i -lt $bi; $i++) {
        $ln0 = $sorted[$i]
        $gap = $baseY - [double]$ln0.Y
        if ($gap -lt 12 -or $gap -gt 52) { continue }
        $pcx = [double]$ln0.X + [double]$ln0.W / 2.0
        if ([Math]::Abs($pcx - $baseCx) -gt 90) { continue }
        $tn0 = ConvertTo-Poe2Norm ([string]$ln0.Text)
        if ($tn0.Length -lt 3 -or $tn0 -eq $base.Norm -or $tn0.Contains($base.Norm)) { continue }
        if ($gap -lt $tGap) { $tGap = $gap; $ti = $i }
    }
    if ($ti -ge 0) { $title = ([string]$sorted[$ti].Text).Trim() }
    if (-not $title -and $null -ne $Bmp) {
        # panel OCR sometimes misses the dim gold rare name; re-OCR the band above the base line
        try {
            $by0 = [int][Math]::Max(0, [Math]::Floor($baseY) - 58)
            $bw0 = [int][Math]::Min($Bmp.Width, 900)
            $band = [TblVision]::CropBin($Bmp, 0, $by0, $bw0, 54, 110)
            try {
                $bl = @(Get-Poe2OcrLines $band 0 $by0 3.0)
                $bestY2 = -1.0
                foreach ($b in $bl) {
                    $bt = ([string]$b.Text).Trim()
                    if ($bt.Length -lt 3) { continue }
                    $by2 = [double]$b.Y
                    if ($by2 -gt ($baseY - 8)) { continue }
                    $bcx = [double]$b.X + [double]$b.W / 2.0
                    if ([Math]::Abs($bcx - $baseCx) -gt 130) { continue }
                    if ($by2 -gt $bestY2) { $bestY2 = $by2; $title = $bt }
                }
            } finally { try { $band.Dispose() } catch { } }
        } catch { }
    }
    $out.Title = $title
    if ($title) {
        $tn = ConvertTo-Poe2Norm $title
        $bestU = 0.0; $uniq = $null
        foreach ($u in $script:TblUniques) {
            $s = [TblVision]::Sim($u.Norm, $tn)
            if ($s -gt $bestU) { $bestU = $s; $uniq = $u }
        }
        if ($uniq -and $bestU -ge 0.82) { $out.Unique = [string]$uniq.Name }
    }
    if ($out.Unique) { $out.Name = $out.Unique }
    elseif ($title) { $out.Name = $title }
    else { $out.Name = $out.Base }

    # --- rarity: unique (matched unique name) / rare (title line) / magic (base embedded in affixes) / normal ---
    $rarity = 'normal'
    $bnN = [string]$base.Norm
    $blN = ConvertTo-Poe2Norm ([string]$sorted[$bi].Text)
    $bpos = $blN.IndexOf($bnN)
    if ($bpos -ge 0) { $extraN = $blN.Substring(0, $bpos) + $blN.Substring($bpos + $bnN.Length) } else { $extraN = $blN }
    if ($extraN.Length -ge 3) { $rarity = 'magic' }
    elseif ($out.Unique) { $rarity = 'unique' }
    elseif ($title) { $rarity = 'rare' }
    $out.Rarity = $rarity

    # --- 'N USES REMAINING' line --------------------------------------------
    $iU = -1
    for ($j = $bi + 1; $j -lt $sorted.Count; $j++) {
        $n = ConvertTo-Poe2Norm ([string]$sorted[$j].Text)
        if (-not $n) { continue }
        if ($n -match 'USES' -or [TblVision]::Sim('USESREMAINING', $n) -ge 0.72) { $iU = $j; break }
        if ([double]$sorted[$j].Y -gt $baseY + 140) { break }
    }
    if ($iU -lt 0) { $iU = $bi }

    # --- flavor / footer line (mods end before it) ---------------------------
    $iF = $sorted.Count
    for ($j = $iU + 1; $j -lt $sorted.Count; $j++) {
        $n = ConvertTo-Poe2Norm ([string]$sorted[$j].Text)
        if (-not $n) { continue }
        if ($n.Contains('CANBEUSED') -or $n.Contains('PERSONALMAPDEVICE') -or $n.Contains('MODIFIERSTOAMAP') -or $n.Contains('MAPDEVICE')) { $iF = $j; break }
    }

    # --- explicit mod lines ---------------------------------------------------
    $mods = New-Object System.Collections.ArrayList
    $seenId = @{}
    $curList = $null
    if ($script:TblBaseMods.ContainsKey([string]$base.Base)) { $curList = $script:TblBaseMods[[string]$base.Base] }
    for ($j = $iU + 1; $j -lt $iF; $j++) {
        $raw = ([string]$sorted[$j].Text).Trim()
        if (-not $raw) { continue }
        $fixed = Repair-TabletOcrNumbers $raw
        $norm = ConvertTo-TabletStatNorm $fixed
        if ($norm.Length -lt 6) { continue }
        $val = $null
        $mv = [regex]::Match($fixed, '(\d+(?:[.,]\d+)?)\s*%')
        if ($mv.Success) {
            $vs = $mv.Groups[1].Value.Replace(',', '.')
            $d = 0.0
            if ([double]::TryParse($vs, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $val = $d }
        }
        if ($null -eq $val -and $null -ne $Bmp) {
            # whole-panel OCR garbles the roll on some lines (37% -> 070/0, 74% -> 74041);
            # re-OCR this line at 4x with a hard threshold to get clean text + number
            $lt = Read-TabletLineText $Bmp $sorted[$j] $Scale
            if ($lt) {
                $ltf = Repair-TabletOcrNumbers $lt
                $m2 = [regex]::Match($ltf, '(\d+(?:[.,]\d+)?)\s*%')
                if ($m2.Success) {
                    $vs2 = $m2.Groups[1].Value.Replace(',', '.')
                    $d2 = 0.0
                    if ([double]::TryParse($vs2, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d2)) { $val = $d2 }
                }
                $raw = $lt; $fixed = $ltf; $norm = ConvertTo-TabletStatNorm $fixed
            }
        }
        if ($null -eq $val) {
            $mv3 = [regex]::Match($fixed, '(\d+(?:[.,]\d+)?)')
            if ($mv3.Success) {
                $vs3 = $mv3.Groups[1].Value.Replace(',', '.')
                $d3 = 0.0
                if ([double]::TryParse($vs3, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d3)) { $val = $d3 }
            }
        }
        # implausible roll value -> keep the stat filter without a numeric bound
        if ($null -ne $val -and ($val -lt 0 -or $val -gt 1000)) { $val = $null }
        $chosen = $null; $cScore = 0.0
        if ($null -ne $curList) {
            foreach ($c in $curList) {
                $s2 = [TblVision]::Sim([string]$c.Norm, $norm)
                if ($s2 -gt $cScore) { $cScore = $s2; $chosen = $c }
            }
        }
        $sid = ''; $tpl = ''; $sc = 0.0; $hasHash = $false; $negMod = $false
        if ($null -ne $chosen -and $cScore -ge 0.72) {
            $sid = [string]$chosen.StatId; $tpl = [string]$chosen.Template
            $sc = $cScore
            $hasHash = ([bool]$chosen.HasValue -or $tpl.Contains('#'))
            $negMod = [bool]$chosen.Negate
        } else {
            $res = [TblVision]::BestStat($norm, $script:TblStatNorms)
            $idx = -1
            $pp = $res.Split('|')
            if ($pp.Count -ge 2) { $idx = [int]$pp[0]; $sc = [double]::Parse($pp[1], [System.Globalization.CultureInfo]::InvariantCulture) }
            if ($idx -lt 0 -or $sc -lt 0.80) { continue }
            $tpl = $script:TblStatTexts[$idx]
            $sid = $script:TblStatIds[$idx]
            $hasHash = $tpl.Contains('#')
        }
        if (-not $negMod) { $negMod = ([string]$fixed) -match '(?i)reduced|less|fewer|slower' }
        if ($hasHash -and $null -eq $val) { continue }
        if (-not $hasHash) { $val = $null }
        if (-not $sid) { continue }
        if ($seenId.ContainsKey($sid)) { continue }
        $seenId[$sid] = 1
        [void]$mods.Add([pscustomobject]@{
            Text = $raw; StatId = $sid; Template = $tpl; Value = $val; Score = $sc; Negate = $negMod
        })
    }
    $out.Mods = @($mods)
    $out.Ok = $true
    return $out
}

function New-TabletQuery {
    param($Parsed)
    $base = [string]$Parsed.Base
    $q = @{ status = @{ option = 'securable' }; type = $base }
    $key = ''
    if ($Parsed.Unique) {
        $q['name'] = [string]$Parsed.Unique
        $key = ('tablet|{0}|u|{1}' -f $base.ToLowerInvariant(), ([string]$Parsed.Unique).ToLowerInvariant())
    } else {
        $byId = @{}
        foreach ($m in @($Parsed.Mods)) {
            if (-not $m.StatId) { continue }
            $id = [string]$m.StatId
            $neg = $false
            if ($m.PSObject.Properties['Negate'] -and $m.Negate) { $neg = $true }
            else { $neg = ([string]$m.Text) -match '(?i)reduced|less|fewer|slower' }
            $f = @{ id = $id }
            if ($null -ne $m.Value) {
                $v = [double]$m.Value
                if ($neg) { $f['value'] = @{ max = (-1.0 * $v) } } else { $f['value'] = @{ min = $v } }
                $sig = ('{0}:{1}{2}' -f $id, $(if ($neg) { 'x' } else { 'n' }), $v)
            } else {
                $sig = ($id + ':*')
            }
            if (-not $byId.ContainsKey($id)) { $byId[$id] = @{ Filter = $f; Sig = $sig } }
        }
        $ids = @($byId.Keys | Sort-Object)
        if ($ids.Count -gt 0) {
            $fl = @()
            $sg = @()
            foreach ($id in $ids) { $fl += $byId[$id].Filter; $sg += $byId[$id].Sig }
            $q['stats'] = @(@{ type = 'and'; filters = @($fl) })
            $key = ('tablet|{0}|m|{1}' -f $base.ToLowerInvariant(), ($sg -join ';'))
        } else {
            $key = ('tablet|{0}|m|' -f $base.ToLowerInvariant())
        }
    }
    $body = @{ query = $q; sort = @{ price = 'asc' } } | ConvertTo-Json -Depth 10 -Compress
    return [pscustomobject]@{ Key = $key; Body = $body; Base = $base; Unique = [string]$Parsed.Unique; Name = [string]$Parsed.Name; Mods = @($Parsed.Mods) }
}

# Traditional Chinese trade2 stat text is indexed by the same ID as the English templates.
function ConvertTo-TwTabletPattern([string]$text) {
    $text = $text.Normalize([Text.NormalizationForm]::FormKC) -replace '\(金幣堆\)|\(金币堆\)',''
    $text = $text -replace '一(?=個|个|名|道|群|次)','1' -replace '#|\d+','0'
    return ((ConvertTo-ZhKey $text) -replace '减少','增加' -replace '减慢','加快')
}

function Initialize-TwTablets {
    if ($script:twTabletIndex) { return }
    if (!(Initialize-TabletStats $script:toolsDirData)) { throw '無法載入碑牌詞綴' }
    Initialize-ZhNames
    $map = Get-Content (Join-Path $script:toolsDirData 'poe2-tablet-tw.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $index = @{}
    foreach ($base in $script:TblBaseMods.Keys) {
        $index[$base] = @(foreach ($mod in $script:TblBaseMods[$base]) {
            foreach ($alias in $map.($mod.StatId)) {
                if (!$alias) { continue }
                [pscustomobject]@{Pattern=(ConvertTo-TwTabletPattern $alias); Mod=$mod}
            }
        })
    }
    $script:twTabletIndex = $index
}

function Find-TwTabletMod([string]$base,[string]$text) {
    $raw = Repair-TabletOcrNumbers ($text.Normalize([Text.NormalizationForm]::FormKC) -replace '\s','')
    $pattern = ConvertTo-TwTabletPattern $raw
    if ($pattern.Length -lt 5) { return }
    $best = $null; $score = 0.0; $runner = 0.0
    foreach ($entry in $script:twTabletIndex[$base]) {
        if ([Math]::Abs($entry.Pattern.Length - $pattern.Length) -gt 5) { continue }
        $sim = [TblVision]::Sim($entry.Pattern,$pattern)
        if ($sim -gt $score) {
            if ($best -and $best.StatId -ne $entry.Mod.StatId) { $runner = $score }
            $score = $sim; $best = $entry.Mod
        } elseif ($best -and $best.StatId -ne $entry.Mod.StatId -and $sim -gt $runner) { $runner=$sim }
    }
    if (!$best -or $score -lt 0.78 -or ($score -lt 1 -and $score-$runner -lt 0.06)) { return }
    $value = $null
    if ($best.Template.Contains('#')) {
        $roll = $raw -replace '一(?=個|个|名|道|群|次)','1'
        $roll = $roll -replace '[,，]?最[多高]100%','' -replace '4道額外深淵','道額外深淵'
        $num = [regex]::Match($roll,'(?<!\d)\d+(?=%)')
        if (!$num.Success) { $num = [regex]::Match($roll,'\d+') }
        if (!$num.Success -or $num.Value.Length -gt 3 -or [int]$num.Value -lt 1) { return }
        $value = [int]$num.Value
    }
    return [pscustomobject]@{Text=$text;StatId=$best.StatId;Template=$best.Template;Value=$value;Score=$score;Negate=$best.Negate}
}

function Resolve-TwTabletTooltip($lines,[double]$scale=1.0) {
    Initialize-TwTablets
    $out = [pscustomobject]@{Ok=$false;Base='';Unique='';Name='';Title='';Rarity='';Mods=@();Error='未識別碑牌基底'}
    $rows = @($lines | Where-Object { $_.Text -match '[\u3400-\u9fff]' } | Sort-Object Y)
    foreach ($line in $rows) {
        $t = (ConvertTo-ZhKey $line.Text) -replace '碑[脾排]','碑牌'
        foreach ($b in $script:TblBases) {
            $alias = ConvertTo-ZhKey $script:zhNames[$b.Base].TwName
            if ($alias -and $t.Contains($alias)) {
                $out.Base=$b.Base
                $out.Name=$script:zhNames[$b.Base].TwName
                $out.Rarity=if ($t -eq $alias) {'normal'} else {'magic'}
                $baseY=$line.Y; $cx=$line.X+$line.W/2
                break
            }
        }
        if ($out.Base) { break }
    }
    if (!$out.Base) { return $out }
    $body = @($rows | Where-Object {[Math]::Abs($_.X+$_.W/2-$cx) -lt 95*$scale})
    $title = $body | Where-Object {$baseY-$_.Y -ge 14*$scale -and $baseY-$_.Y -le 46*$scale} | Select-Object -Last 1
    if ($title -and $out.Rarity -eq 'normal') {
        $out.Title=$title.Text
        $out.Rarity='rare'
        # Random rare titles are not trade filters. Display the canonical localized base.
        foreach ($u in $script:TblUniques) {
            if ($u.Base -ne $out.Base) { continue }
            $name = if ($u.Name -eq 'Forgotten By Time') { '時間之遺' } else { $script:zhNames[$u.Name].TwName }
            if ($name -and (ConvertTo-ZhKey $name) -eq (ConvertTo-ZhKey $title.Text)) {
                $out.Unique=$u.Name; $out.Name=$name; $out.Rarity='unique'
                $out.Ok=$true; $out.Error=''; return $out
            }
        }
    }
    $uses = $body | Where-Object {$_.Y -gt $baseY -and $_.Y-$baseY -lt 210*$scale -and $_.Text -match '次使用|剩.{0,3}\d+次|使用次數'} | Select-Object -First 1
    if (!$uses) { $out.Error='未讀到剩餘使用次數'; return $out }
    $seen=@{}
    $modRows=@()
    foreach ($line in $body) {
        if ($line.Y -le $uses.Y) {continue}
        if ($line.Text -match '地[圖图][裝装]置|可以使用|個人的地|个人的地|已[汙污]染') {break}
        if ($line.Y-$uses.Y -gt 315*$scale) {break}
        if ($line.Text.Length -ge 4) { $modRows+=$line }
    }
    for ($j=0;$j -lt $modRows.Count;$j++) {
        $raw=$modRows[$j].Text
        $mod=Find-TwTabletMod $out.Base $raw
        if (!$mod -and $j+1 -lt $modRows.Count) {
            $mod=Find-TwTabletMod $out.Base ($raw+$modRows[$j+1].Text)
            if ($mod) { $j++ }
        }
        if (!$mod -or $seen[$mod.StatId]) { $out.Error="無法確認詞綴：$raw"; return $out }
        $seen[$mod.StatId]=$true
        $out.Mods+=$mod
    }
    if ($out.Mods.Count -gt 0 -and $out.Rarity -eq 'normal') {
        $out.Rarity=if ($out.Mods.Count -gt 2) {'rare'} else {'magic'}
    }
    if (($out.Rarity -eq 'rare' -and $out.Mods.Count -lt 2) -or ($out.Rarity -eq 'magic' -and !$out.Mods.Count)) {
        $out.Error='碑牌詞綴不完整'; return $out
    }
    $out.Ok=$true; $out.Error=''
    return $out
}

function Read-TwTabletTooltip($bmp,[int]$gx,[int]$gy,[double]$scale,[int]$attempt=1) {
    # Tooltips near the left edge are clamped. Keep the entire panel, including the rightmost column.
    $x0 = [int][Math]::Max(0,$gx-485*$scale)
    $y0 = [int][Math]::Max(0,$gy-590*$scale)
    $width = [int][Math]::Min($bmp.Width-$x0,970*$scale)
    $height = [int][Math]::Min($bmp.Height-$y0,$gy-$y0+1)
    if ($attempt -eq 1) {
        $crop = $bmp.Clone([Drawing.Rectangle]::new($x0,$y0,$width,$height),[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    } else {
        $crop = [TblVision]::CropGray($bmp,$x0,$y0,$width,$height)
    }
    try { $lines=@(Get-ZhLines $crop $x0 $y0) } finally { $crop.Dispose() }
    return Resolve-TwTabletTooltip $lines $scale
}
