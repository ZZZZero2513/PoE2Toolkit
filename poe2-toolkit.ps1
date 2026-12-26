# ============================================================================
#  PoE2 Toolkit — unified app (Auto-Pot, Economy prices, Ritual overlay,
#  Expedition overlay) for Path of Exile 2.
#  Windows PowerShell 5.1 (run with -STA) — OCR needs STA.
#  Hotkeys act on the currently selected tab (see each tab's hint line).
# ============================================================================
param(
    [string]$League = "Conquerors of Wraeclast",
    [string]$DbFile = "",
    [ValidateSet("Chaos", "Exalted", "Divine")]
    [string]$PriceMode = "Chaos",
    [int]$RefreshSeconds = 180,
    [int]$Tab = 0,
    [switch]$Demo,
    [switch]$ScanTablets,
    [switch]$SelfTest
)

$script:englishUI = $false
$script:toolkitVersion = '2.2.16'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Core
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:tkitPath = ""
try { $script:tkitPath = [string]$MyInvocation.MyCommand.Path } catch { }
$root = ""
if ($script:tkitPath) { $root = Split-Path -Parent $script:tkitPath }
if (-not $root -or -not (Test-Path -LiteralPath (Join-Path $root "_tools"))) {
    try {
        $procPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $procDir = Split-Path -Parent $procPath
        if ($procDir -and (Test-Path -LiteralPath (Join-Path $procDir "_tools"))) { $root = $procDir; $script:tkitPath = $procPath }
    } catch { }
}
if (-not $root) { $root = (Get-Location).Path }
try {
    $tf = Join-Path $env:TEMP ("tk_" + [guid]::NewGuid().ToString("N") + ".tmp")
    [System.IO.File]::WriteAllText($tf, "x")
    Remove-Item -LiteralPath $tf -ErrorAction SilentlyContinue
} catch {
    try {
        $altTmp = Join-Path $root "_tmp"
        [void](New-Item -ItemType Directory -Path $altTmp -Force -ErrorAction Stop)
        $env:TEMP = $altTmp; $env:TMP = $altTmp
    } catch { }
}
if (-not $DbFile) { $DbFile = Join-Path $root "_tools\poe2-ritual-prices.json" }
$ocrLib = Join-Path $root "_tools\poe2-ocr.ps1"
if (Test-Path -LiteralPath $ocrLib) {
    # a ps2exe build inherits the machine's script execution policy for dot-sourced files
    # (Restricted/RemoteSigned blocks "-File"-less dot-sourcing of the unsigned ocr helper),
    # so fall back to loading the file text as a scriptblock (not subject to the policy).
    try { . $ocrLib }
    catch {
        try {
            $ocrCode = [System.IO.File]::ReadAllText($ocrLib, [System.Text.Encoding]::UTF8)
            . ([scriptblock]::Create($ocrCode))
        } catch { }
    }
}

$global:Poe2ToolsDir = Join-Path $root "_tools"
$tabletLib = Join-Path $root "_tools\poe2-tablet.ps1"
if (Test-Path -LiteralPath $tabletLib) {
    try { . $tabletLib }
    catch {
        try {
            $tblCode = [System.IO.File]::ReadAllText($tabletLib, [System.Text.Encoding]::UTF8)
            . ([scriptblock]::Create($tblCode))
        } catch { }
    }
}
$wayLib = Join-Path $root "_tools\poe2-waystone.ps1"
if (Test-Path -LiteralPath $wayLib) {
    try { . $wayLib }
    catch {
        try {
            $wayCode = [System.IO.File]::ReadAllText($wayLib, [System.Text.Encoding]::UTF8)
            . ([scriptblock]::Create($wayCode))
        } catch { }
    }
}

$settingsDir = Join-Path $env:LOCALAPPDATA "poe2-toolkit"
$settingsPath = Join-Path $settingsDir "settings.json"
$script:settingsDirData = $settingsDir
$script:settingsFileData = $settingsPath
$script:tblSessFileData = Join-Path $settingsDir "trade-session.dat"
$script:toolsDirData = Join-Path $root "_tools"
. (Join-Path $script:toolsDirData 'poe2-trade-policy.ps1')
$global:settingsDirData = $settingsDir
$global:settingsFileData = $settingsPath
$global:toolsDirData = (Join-Path $root "_tools")
if (!(Test-Path $settingsDir)) { New-Item -ItemType Directory -Path $settingsDir | Out-Null }

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace RW {
  public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  public struct POINT { public int X; public int Y; }
  public class U {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, IntPtr extra);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)] public struct INPUT { [FieldOffset(0)] public uint type; [FieldOffset(8)] public MOUSEINPUT mi; }
    [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
    public static void Wheel(int notches) {
      int n = Math.Abs(notches); if (n == 0) return;
      INPUT[] arr = new INPUT[n];
      for (int i = 0; i < n; i++) {
        arr[i].type = 0; arr[i].mi.dx = 0; arr[i].mi.dy = 0;
        arr[i].mi.mouseData = unchecked((uint)(120 * Math.Sign(notches)));
        arr[i].mi.dwFlags = 0x0800; arr[i].mi.time = 0; arr[i].mi.dwExtraInfo = IntPtr.Zero;
      }
      SendInput((uint)n, arr, Marshal.SizeOf(typeof(INPUT)));
    }
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int idx, int val);
    [DllImport("user32.dll")] public static extern bool ReleaseCapture();
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    public delegate bool EnumProc(IntPtr h, IntPtr p);
  }
}
namespace TK {
  public class Stats { public int HpMax; public int HpCur; public int MpMax; public int MpCur; public int EsMax; public int EsCur; }
  public class Mem {
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool ReadProcessMemory(IntPtr h, long addr, byte[] buf, IntPtr size, out IntPtr read);
    [DllImport("psapi.dll", SetLastError=true)] static extern bool EnumProcessModulesEx(IntPtr h, IntPtr[] mods, uint cb, out uint needed, uint filter);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
    [StructLayout(LayoutKind.Sequential)] struct MBI { public long BaseAddress; public long AllocationBase; public uint AllocationProtect; public long RegionSize; public uint State; public uint Protect; public uint Type; }
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr VirtualQueryEx(IntPtr h, long addr, out MBI mbi, IntPtr len);
    public static long LastComp = 0;
    public static string LastStage = "";
    public static long SlotOff = 0x4C1D318;
    static long cachedSlot = 0;
    static int lastScanTick = -100000;
    static bool LooksLikeGs(IntPtr h, long gs) {
      for (int i = 0; i < 13; i++) {
        long st = ReadI64(h, gs + 0x50 + i * 0x10);
        if (st < 0x10000) continue;
        long area = ReadI64(h, st + 0x290);
        if (area < 0x10000) continue;
        long lp = ReadI64(h, area + 0x5D0);
        long ent = lp >= 0x10000 ? ReadI64(h, lp) : 0;
        if (ent < 0x10000) ent = ReadI64(h, area + 0x5E8);
        if (ent < 0x10000) continue;
        long cbeg = ReadI64(h, ent + 0x10), cend = ReadI64(h, ent + 0x18);
        if (cbeg < 0x10000 || cend <= cbeg || (cend - cbeg) > 0x2000) continue;
        long cnt = (cend - cbeg) / 8;
        if (cnt < 1 || cnt > 512) continue;
        for (long j = 0; j < cnt; j++) {
          long c = ReadI64(h, cbeg + j * 8);
          if (c < 0x10000) continue;
          if (FromComp(h, c) != null) return true;
        }
      }
      return false;
    }
    public static long FindSlot(IntPtr h, long modBase) {
      byte[] pat = new byte[] { 0x48, 0x39, 0x2D, 0, 0, 0, 0, 0x0F, 0x85 };
      bool[] mask = new bool[] { true, true, true, false, false, false, false, true, true };
      long addr = modBase; long limit = modBase + 0x10000000;
      while (addr < limit) {
        MBI mbi;
        if (VirtualQueryEx(h, addr, out mbi, (IntPtr)Marshal.SizeOf(typeof(MBI))) == IntPtr.Zero) break;
        long rs = mbi.RegionSize; if (rs <= 0) break;
        int p = (int)(mbi.Protect & 0xFF);
        bool exec = mbi.State == 0x1000 && (mbi.Protect & 0x100) == 0 && (mbi.Protect & 1) == 0 && (p == 0x10 || p == 0x20 || p == 0x40 || p == 0x80);
        if (exec && rs <= 0x4000000) {
          byte[] buf = new byte[rs]; IntPtr got;
          if (ReadProcessMemory(h, mbi.BaseAddress, buf, (IntPtr)rs, out got) && got.ToInt64() == rs) {
            for (long i = 0; i + pat.Length <= rs; i++) {
              bool ok = true;
              for (int j = 0; j < pat.Length; j++) { if (mask[j] && buf[i + j] != pat[j]) { ok = false; break; } }
              if (!ok) continue;
              int disp = BitConverter.ToInt32(buf, (int)(i + 3));
              long slot = mbi.BaseAddress + i + 7 + disp;
              if (slot < modBase || slot >= limit) continue;
              long v = ReadI64(h, slot);
              if (v >= 0x10000 && LooksLikeGs(h, v)) return slot - modBase;
            }
          }
        }
        addr = mbi.BaseAddress + rs;
      }
      return 0;
    }
    public static IntPtr Open(int pid) { return OpenProcess(0x0410, false, pid); }
    public static void Close(IntPtr h) { if (h != IntPtr.Zero) CloseHandle(h); }
    public static long ReadI64(IntPtr h, long addr) {
      byte[] b = new byte[8]; IntPtr n;
      if (h == IntPtr.Zero || addr == 0) return 0;
      if (!ReadProcessMemory(h, addr, b, (IntPtr)8, out n) || n.ToInt64() != 8) return 0;
      return BitConverter.ToInt64(b, 0);
    }
    public static int ReadI32(IntPtr h, long addr) {
      byte[] b = new byte[4]; IntPtr n;
      if (h == IntPtr.Zero || addr == 0) return 0;
      if (!ReadProcessMemory(h, addr, b, (IntPtr)4, out n) || n.ToInt64() != 4) return 0;
      return BitConverter.ToInt32(b, 0);
    }
    public static long ModuleBase(IntPtr h) {
      IntPtr[] mods = new IntPtr[256]; uint need;
      if (!EnumProcessModulesEx(h, mods, (uint)(mods.Length * IntPtr.Size), out need, 3)) return 0;
      return mods[0].ToInt64();
    }
    static Stats FromComp(IntPtr h, long c) {
      int hpm = ReadI32(h, c + 0x1B0 + 0x2C), hpc = ReadI32(h, c + 0x1B0 + 0x30);
      int mpm = ReadI32(h, c + 0x208 + 0x2C), mpc = ReadI32(h, c + 0x208 + 0x30);
      int esm = ReadI32(h, c + 0x248 + 0x2C), esc = ReadI32(h, c + 0x248 + 0x30);
      if (hpm <= 0 || hpm >= 2000000 || hpc < 0 || hpc > hpm * 2) return null;
      if (mpm < 0 || mpm >= 2000000 || mpc < 0 || mpc > mpm * 2 + 2) return null;
      if (esm < 0 || esm >= 2000000 || esc < 0 || esc > esm * 2 + 2) return null;
      Stats s = new Stats();
      s.HpMax = hpm; s.HpCur = hpc; s.MpMax = mpm; s.MpCur = mpc; s.EsMax = esm; s.EsCur = esc;
      return s;
    }
    static Stats FromGs(IntPtr h, long gs) {
      if (gs < 0x10000) return null;
      for (int i = 0; i < 13; i++) {
        long st = ReadI64(h, gs + 0x50 + i * 0x10);
        if (st < 0x10000) continue;
        long area = ReadI64(h, st + 0x290);
        if (area < 0x10000) continue;
        long lp = ReadI64(h, area + 0x5D0);
        if (lp < 0x10000) continue;
        long ent = ReadI64(h, lp);
        if (ent < 0x10000) ent = ReadI64(h, area + 0x5E8);
        if (ent < 0x10000) continue;
        long cbeg = ReadI64(h, ent + 0x10), cend = ReadI64(h, ent + 0x18);
        if (cbeg < 0x10000 || cend <= cbeg || (cend - cbeg) > 0x2000) continue;
        long cnt = (cend - cbeg) / 8;
        if (cnt < 1 || cnt > 512) continue;
        for (long j = 0; j < cnt; j++) {
          long c = ReadI64(h, cbeg + j * 8);
          if (c < 0x10000) continue;
          Stats s = FromComp(h, c);
          if (s != null) { return s; }
        }
      }
      return null;
    }
    public static Stats ReadStats(IntPtr h, long modBase) {
      LastStage = "";
      if (modBase == 0) { LastStage = "process"; return null; }
      long gs = ReadI64(h, modBase + SlotOff);
      Stats s = FromGs(h, gs);
      if (s != null) return s;
      // slot pointer invalid or no player component: re-locate the GameStates slot by AOB (at most once per 5 s)
      long found = cachedSlot;
      if (found == 0 || found == SlotOff) {
        int now = Environment.TickCount; int dt = unchecked(now - lastScanTick);
        if (dt < 0 || dt >= 5000) { lastScanTick = now; found = FindSlot(h, modBase); cachedSlot = found; }
        else if (found != SlotOff) found = 0;
      }
      if (found != 0) {
        SlotOff = found;
        gs = ReadI64(h, modBase + SlotOff);
        s = FromGs(h, gs);
        if (s != null) return s;
      }
      if (gs < 0x10000) { LastStage = "slot"; return null; }
      LastStage = "player";
      return null;
    }
    public static void SendVk(byte vk) {
      keybd_event(vk, 0, 0, IntPtr.Zero);
      System.Threading.Thread.Sleep(30);
      keybd_event(vk, 0, 2, IntPtr.Zero);
    }
  }
  public static class WellIcon {
    // 14 x 28 cells, excluding six rows where sockets cover the artwork.
    public static byte[] Describe(IntPtr start,int stride,int w,int h) {
      double[] totals=new double[308];
      int[] counts=new int[308];
      byte[] line=new byte[w*3];
      for(int y=0;y<h;y++){
        int r=y*28/h;
        if(r>=11 && r<17) continue;
        if(r>=17) r-=6;
        Marshal.Copy(IntPtr.Add(start,stride*y),line,0,line.Length);
        for(int x=0;x<w;x++){
          int i=r*14+x*14/w;
          totals[i]+=6*Math.Pow(Math.Max(0,line[x*3+1]-20),0.65);
          counts[i]++;
        }
      }
      byte[] a=new byte[308];
      for(int i=0;i<a.Length;i++) a[i]=(byte)Math.Round(totals[i]/Math.Max(1,counts[i]));
      return a;
    }
    public static double Score(byte[] a,byte[] b) {
      if(a.Length!=b.Length) return 0;
      double x=0,y=0,xx=0,yy=0,xy=0,n=a.Length;
      for(int i=0;i<n;i++){
        x+=a[i]; y+=b[i]; xx+=a[i]*a[i]; yy+=b[i]*b[i]; xy+=a[i]*b[i];
      }
      return (n*xy-x*y)/Math.Sqrt(Math.Max(1,(n*xx-x*x)*(n*yy-y*y)));
    }
  }

  public class RitGrid {
    // Fingerprint only the light green glyphs, ignoring the animated surroundings.
    public static long WellText(IntPtr start, int stride, int width, int height) {
      byte[] line = new byte[width*3];
      long hash = 17;
      for(int row=0;row<3;row++) {
        int count=0;
        for(int y=row*height/3;y<(row+1)*height/3;y++) {
          Marshal.Copy(IntPtr.Add(start,stride*y),line,0,line.Length);
          for(int x=0;x<line.Length;x+=3) {
            int b=line[x],g=line[x+1],r=line[x+2];
            if(g>100 && g>b+20 && g>=r && g-r<45) {
              count++;
              unchecked { hash=hash*31+y*width+x/3; }
            }
          }
        }
        if(count<Math.Max(20,width/8)) return 0;
      }
      return hash;
    }

    // RGB luma from a 24bpp DIB (BGR order, stride padded)
    // Reuse only private scratch storage. No frame pointers survive UnlockBits.
    [ThreadStatic] static byte[] scratch;
    internal static byte[] ReadFrame(IntPtr scan0, int size) {
      if (scratch == null || scratch.Length != size) scratch = new byte[size];
      Marshal.Copy(scan0, scratch, 0, size);
      return scratch;
    }
    [ThreadStatic] static byte[] watchLuma;
    public static byte[] WatchLuma(IntPtr scan0, int stride, int w, int h) {
      if (watchLuma == null || watchLuma.Length != w*h) watchLuma = new byte[w*h];
      return FillLuma(scan0,stride,w,h,watchLuma);
    }
    public static byte[] Luma(IntPtr scan0, int stride, int w, int h) {
      return FillLuma(scan0,stride,w,h,new byte[w*h]);
    }
    static byte[] FillLuma(IntPtr scan0,int stride,int w,int h,byte[] lum) {
      byte[] raw = ReadFrame(scan0,stride*h);

      for (int y = 0; y < h; y++) {
        int ro = y * stride, o = y * w;
        for (int x = 0; x < w; x++) {
          int i = ro + x * 3;
          lum[o + x] = (byte)((raw[i] + raw[i + 1] + raw[i + 2]) / 3);
        }
      }
      return lum;
    }

    static int[] FindPeaks(int[] score, int minScore, int minGap, int maxRun, int limit) {
      List<int> peaks = new List<int>();
      int i = 0;
      int n = limit < score.Length ? limit : score.Length;
      while (i < n) {
        if (score[i] < minScore) { i++; continue; }
        int start = i, best = i;
        while (i < n && score[i] >= minScore) { if (score[i] > score[best]) best = i; i++; }
        if (i - start <= maxRun) {
          if (peaks.Count == 0 || best - peaks[peaks.Count - 1] >= minGap) peaks.Add(best);
          else if (score[best] > score[peaks[peaks.Count - 1]]) peaks[peaks.Count - 1] = best;
        }
      }
      return peaks.ToArray();
    }

    // Fits an evenly spaced lattice to the detected line peaks.
    // Returns [start, end, pitch, intervals] or null.
    // Only lattices whose centre lies left of maxCenter are considered: the FAVOURS grid is
    // always left of the right-hand inventory panel, and that panel's item grid is itself a
    // clean ~70px lattice that would otherwise win the fit.
    static double[] FitLattice(int[] peaks, int minPitch, int maxPitch, int minLines, int maxCenter) {
      int n = peaks.Length;
      if (n < minLines) return null;
      int bestLines = 0, bestStart = 0, bestEnd = 0, bestN = 0;
      double bestPitch = 0, bestScore = -1e9;
      for (int i = 0; i < n; i++) {
        for (int j = i + 1; j < n; j++) {
          int span = peaks[j] - peaks[i];
          if (span < minPitch * (minLines - 1)) continue;
          int cntMin = Math.Max(minLines - 1, (int)Math.Ceiling((double)span / maxPitch));
          int cntMax = Math.Min(20, (int)Math.Floor((double)span / minPitch));
          for (int cnt = cntMin; cnt <= cntMax; cnt++) {
            double p = (double)span / cnt;
            if (p < minPitch || p > maxPitch) continue;
            int tol = Math.Max(4, (int)Math.Round(p * 0.10));
            int covered = 0;
            for (int k = 0; k <= cnt; k++) {
              double target = peaks[i] + p * k;
              bool found = false;
              for (int a = 0; a < n; a++) {
                if (Math.Abs(peaks[a] - target) <= tol) { found = true; break; }
                if (peaks[a] > target + tol) break;
              }
              if (found) covered++;
            }
            if (covered < minLines) continue;
            double cov = (double)covered / (cnt + 1);
            if (cov < 0.80) continue;
            double center = (peaks[i] + peaks[j]) / 2.0;
            if (center > maxCenter) continue;
            // Score the whole lattice rather than the coverage ratio: a single grid line
            // can be dimmed or covered by item art (the peak then falls below the vote
            // threshold), and a coverage-only ranking would shrink the grid to the clean
            // sub-range (e.g. 8 columns instead of the full 12). Each missing line costs
            // 2 lines so a lattice padded out with unrelated UI lines still loses.
            int missing = (cnt + 1) - covered;
            double score = covered - 2.0 * missing;
            bool better = false;
            if (score > bestScore + 0.001) better = true;
            else if (Math.Abs(score - bestScore) <= 0.001) {
              if (covered > bestLines) better = true;
              else if (covered == bestLines && (span > bestEnd - bestStart)) better = true;
            }
            if (better) {
              bestLines = covered; bestScore = score; bestStart = peaks[i]; bestEnd = peaks[j];
              bestPitch = p; bestN = cnt;
            }
          }
        }
      }
      if (bestLines < minLines) return null;
      return new double[] { bestStart, bestEnd, bestPitch, bestN };
    }

    static bool LineishX(byte[] L, int W, int x, int y) {
      int xa = x - 3, xb = x + 3;
      if (xa < 4) xa = 4; if (xb > W - 5) xb = W - 5;
      for (int xx = xa; xx <= xb; xx++) {
        int v = L[y * W + xx];
        if (v > 22) {
          int a = L[y * W + xx - 4], b = L[y * W + xx + 4];
          int m = a > b ? a : b;
          if (v - m > 5) return true;
        }
      }
      return false;
    }

    static bool LineishY(byte[] L, int W, int H, int x, int y) {
      int ya = y - 3, yb = y + 3;
      if (ya < 4) ya = 4; if (yb > H - 5) yb = H - 5;
      for (int yy = ya; yy <= yb; yy++) {
        int v = L[yy * W + x];
        if (v > 22) {
          int a = L[(yy - 4) * W + x], b = L[(yy + 4) * W + x];
          int m = a > b ? a : b;
          if (v - m > 5) return true;
        }
      }
      return false;
    }

    // Returns [x0, y0, cw, ch, cols, rows] (window-relative) of the ritual grid, or null.
    public static double[] DetectGrid(byte[] L, int W, int H) {
      // The title and right-hand dividers remain visible when deferred items
      // obscure the left columns. Validate the origin before accepting a lattice.
      double cell=H*0.04875, top=H*0.2465;
      int half=(int)(cell*1.94);
      if (half >= 20 && W >= 12*cell) {
        int[] prefix=new int[W+1];
        for (int x=0; x<W; x++) {
          int lit=0;
          for (int k=-3;k<=3;k++)
            if (L[(int)(H*.1424+k*cell*.065)*W+x]>112) lit++;
          prefix[x+1]=prefix[x]+lit;
        }
        int center=0, best=0;
        for(int x=(int)Math.Ceiling(6*cell);x<=Math.Min(W-6*cell,W*.62);x++) {
          // Require the dark frame on BOTH sides of the title. A bright
          // background or a one-cell offset must not win on brightness alone.
          int inner=(int)(cell*2.32), outer=(int)(cell*3.32);
          int leftWing=prefix[x-inner]-prefix[x-outer];
          int rightWing=prefix[x+outer]-prefix[x+inner];
          if(Math.Max(leftWing,rightWing)>cell*2) continue;
          int score=prefix[x+half]-prefix[x-half]-leftWing-rightWing;
          if(score>best) {best=score;center=x;}
        }
        if(best>half*7) {
          int votes=0;
          for(int k=0;k<=10;k++) {
            int y=(int)Math.Round(top+k*cell);
            int hits=0;
            for(int x=center;x<center+5.9*cell;x+=3) {
              int pos=y*W+x;
              if(Math.Max(L[pos],Math.Max(L[pos-W],L[pos+W]))>Math.Max(L[pos-4*W],L[pos+4*W])+12) hits++;
            }
            if(hits>cell*.55) votes++;
          }
          if(votes>=5) {
            // Refine the header centre against the rightmost vertical borders.
            int maxHits=0, offset=0;
            int range=(int)(cell*.32);
            for(int d=-range;d<=range;d++) {
              int hits=0;
              for(int k=2;k<=6;k++) {
                int x=(int)Math.Round(center+d+k*cell);
                if(x<4 || x>=W-4) continue;
                for(int y=(int)top;y<top+10*cell;y+=5) {
                  int pos=y*W+x;
                  if(L[pos]>22 && L[pos]>Math.Max(L[pos-4],L[pos+4])+5) hits++;
                }
              }
              if(hits>maxHits) {maxHits=hits;offset=d;}
            }
            if(maxHits>cell && center+offset-6*cell>=0 && center+offset+6*cell<=W) {
              double left=center+offset-6*cell;
              double[] fit=FitGrid(L,W,H);
              if(fit!=null && fit[4]==12 && fit[5]==10 && Math.Abs(fit[0]-left)<cell*.10 &&
                 Math.Abs(fit[1]-top)<cell*.06 && Math.Abs(fit[0]+12*fit[2]-left-12*cell)<cell*.1 &&
                 Math.Abs(fit[1]+10*fit[3]-top-10*cell)<cell*.06) return fit;
              return new double[]{left,top,cell,cell,12,10};
            }
          }
        }
      }
      // A partial lattice can start one or two rows down. Never use it
      // as the origin for a scan, even if the visible rows are regular.
      double[] fallback=FitGrid(L,W,H);
      if(fallback==null || fallback[4]!=12 || fallback[5]!=10 ||
         Math.Abs(fallback[1]-top)>cell*.12 || Math.Abs(fallback[2]-cell)>cell*.03) return null;
      return fallback;
    }

    static double[] FitGrid(byte[] L, int W, int H) {
      int xLimit = W - 4; // the FAVOURS window can shift right (e.g. while another panel is open)
      int yb0 = (int)(H * 0.11), yb1 = (int)(H * 0.77);
      if (yb1 > H - 5) yb1 = H - 5;
      int band = yb1 - yb0;
      if (band < 40) return null;
      int[] sc = new int[xLimit];
      for (int x = 4; x < xLimit; x++) {
        int cnt = 0;
        for (int y = yb0; y < yb1; y++) {
          int v = L[y * W + x];
          if (v > 22) {
            int a = L[y * W + x - 4], b = L[y * W + x + 4];
            int m = a > b ? a : b;
            if (v - m > 5) cnt++;
          }
        }
        sc[x] = cnt;
      }
      int vThr = (int)(band * 0.28);
      int[] vp = FindPeaks(sc, vThr, 8, 8, xLimit);
      double[] lat = FitLattice(vp, 28, 120, 5, (int)(W * 0.62));
      if (lat == null) return null;
      double x0 = lat[0], x1 = lat[1], pw = lat[2];
      int cols = (int)lat[3];
      if (cols < 4) return null;
      // The narrow deferred-items column sits just left of the main grid. When the fitted
      // lattice starts at the main grid's left border, the strip's left line is one
      // (slightly shorter) step to the left; count it as the first column so the geometry
      // covers the whole FAVOURS grid and the rows stay aligned.
      double stripLeft = -1;
      for (int pi = 0; pi < vp.Length; pi++) {
        double gap = x0 - vp[pi];
        if (gap > pw * 0.55 && gap < pw * 1.16 && vp[pi] > stripLeft) stripLeft = vp[pi];
      }
      if (stripLeft > 0) { x0 = stripLeft; cols += 1; pw = (x1 - x0) / cols; }
      // Normalise to the 12-column layout: when the deferred-items strip is empty the
      // detection sees only the 11 main columns; add the (empty) strip column so cell
      // indices stay identical whichever layout is on screen.
      // The FAVOURS grid is always 12 columns wide (narrow deferred-items column C0 plus the
      // 11 main columns). Item art can hide grid lines in the filled (usually left) columns,
      // so a fitted lattice may cover only the clean right part; extend it to the full width.
      if (cols < 12) {
        double nx0 = x1 - 12.0 * pw;
        if (nx0 >= 4 && nx0 <= W * 0.62) { x0 = nx0; cols = 12; pw = (x1 - x0) / cols; }
      }
      double cx = (x0 + x1) / 2.0;
      if (cx > W * 0.62) return null;

      // Row runs: a row band is "on" while most vertical grid lines are present.
      int onThr = (int)Math.Ceiling(0.6 * (cols + 1));
      int[] vc = new int[H];
      for (int y = 0; y < H; y++) {
        int c = 0;
        for (int k = 0; k <= cols; k++) {
          int x = (int)Math.Round(x0 + k * pw);
          if (x < 4 || x >= W - 4) continue;
          if (LineishX(L, W, x, y)) c++;
        }
        vc[y] = c;
      }
      List<int[]> runs = new List<int[]>();
      int i = 0;
      while (i < H) {
        if (vc[i] < onThr) { i++; continue; }
        int st = i;
        while (i < H && vc[i] >= onThr) i++;
        runs.Add(new int[] { st, i - 1 });
      }
      List<List<int[]>> blocks = new List<List<int[]>>();
      for (int r = 0; r < runs.Count; r++) {
        if (blocks.Count > 0 && runs[r][0] - blocks[blocks.Count - 1][blocks[blocks.Count - 1].Count - 1][1] <= 8)
          blocks[blocks.Count - 1].Add(runs[r]);
        else {
          List<int[]> nb = new List<int[]>();
          nb.Add(runs[r]);
          blocks.Add(nb);
        }
      }
      List<int[]> bestBlock = null;
      double bestScore = -1;
      for (int bi = 0; bi < blocks.Count; bi++) {
        List<int[]> b = blocks[bi];
        int spanb = b[b.Count - 1][1] - b[0][0] + 1;
        if (b.Count < 4 || spanb < 4 * pw) continue;
        double avg = (double)spanb / b.Count;
        if (avg < 0.5 * pw || avg > 1.3 * pw) continue;
        double scoreB = b.Count * 100000.0 + spanb;
        if (scoreB > bestScore) { bestScore = scoreB; bestBlock = b; }
      }
      if (bestBlock == null) return null;
      double y0 = bestBlock[0][0] - 2;
      double y1 = bestBlock[bestBlock.Count - 1][1];
      if (y0 < 0) y0 = 0;
      // Cells are square: derive the row count from the grid height instead of
      // counting vertical-line runs (a run can split inside a row when item art covers lines).
      int rows = (int)Math.Round((y1 - y0) / pw);
      // A real FAVOURS grid is 12x10; a partially obscured or mid-transition window must
      // never be mistaken for a small grid (scanning it would produce garbage items).
      if (rows < 8) return null;
      double cw = (x1 - x0) / cols, ch = (y1 - y0) / rows;
      if (cw < 18 || ch < 18) return null;
      double ratio = cw / ch;
      if (ratio < 0.90 || ratio > 1.12) return null;
      if (cols < 10 || rows > 14) return null;
      if (x1 <= x0 || y1 <= y0) return null;
      // Fit horizontal dividers independently of the vertical line endpoints.
      // A missing bottom edge otherwise shifts every subsequent icon crop.
      if (cols == 12 && rows >= 8 && rows <= 10) {
        int count = 0;
        double sy = 0, sk = 0, skk = 0, sky = 0;
        int gap = Math.Max(2, (int)Math.Round(cw * .045));
        for (int k = 0; k <= rows; k++) {
          int expected = (int)Math.Round(y0 + k * cw);
          int radius = (int)Math.Round(cw * .27);
          int bestY = -1, votes = (int)((x1-x0) / 3 * .30);
          for (int y = Math.Max(gap,expected-radius); y <= Math.Min(H-gap-1,expected+radius); y++) {
            int hits = 0;
            for (int x = (int)x0; x < x1; x += 3) {
              int pos = y*W+x;
              if (L[pos] > 12 + Math.Max(L[pos-gap*W], L[pos+gap*W])) hits++;
            }
            if (hits > votes) { votes = hits; bestY = y; }
          }
          if (bestY < 0) continue;
          count++; sk += k; sy += bestY; skk += k*k; sky += k*bestY;
        }
        if (count >= 5) {
          double pitch = (count*sky-sk*sy)/(count*skk-sk*sk);
          double top = (sy-pitch*sk)/count;
          if (Math.Abs(pitch-cw) < cw*.025 && top >= 0 && top+pitch*rows <= H) {
            y0 = Math.Round(top); ch = pitch;
          }
        }
      }
      return new double[] { x0, y0, cw, ch, cols, rows };
    }

    // True when the ritual grid still shows enough grid lines in its bottom rows.
    // A hover tooltip only covers the upper part of the grid, so the overlay can stay
    // visible while the player inspects items; it is only treated as closed when the
    // FAVOURS window really disappears.
    public static bool AltarAlive(byte[] L, int W, int H, double x0, double y0, double cw, double ch, int cols, int rows) {
      if (cols < 4 || rows < 3) return false;
      int by0 = (int)(y0 + (rows - 1) * ch + 0.25 * ch);
      int by1 = (int)(y0 + rows * ch);
      if (by1 > H - 5) by1 = H - 5;
      if (by0 < 4) by0 = 4;
      if (by1 - by0 < 8) return false;
      int okV = 0;
      for (int k = 0; k <= cols; k++) {
        int x = (int)Math.Round(x0 + k * cw);
        if (x < 4 || x > W - 5) continue;
        int hit = 0, tot = 0;
        for (int y = by0; y <= by1; y += 2) { tot++; if (LineishX(L, W, x, y)) hit++; }
        if (tot > 0 && hit >= tot * 0.35) okV++;
      }
      int okH = 0;
      int bx0 = (int)(x0 + 0.2 * cw), bx1 = (int)(x0 + cols * cw);
      if (bx0 < 4) bx0 = 4; if (bx1 > W - 5) bx1 = W - 5;
      for (int k = rows - 5; k <= rows; k++) {
        int y = (int)Math.Round(y0 + k * ch);
        if (y < 4 || y > H - 5) continue;
        int hit = 0, tot = 0;
        for (int x = bx0; x <= bx1; x += 2) { tot++; if (LineishY(L, W, H, x, y)) hit++; }
        if (tot > 0 && hit >= tot * 0.55) okH++;
      }
      if (okH < 3) return false;
      // empty grid cells are near-black with flat texture; a closed altar / world scene does not have enough of them
      int dark = 0;
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          int xa = (int)(x0 + c * cw + 0.22 * cw), xb = (int)(x0 + (c + 1) * cw - 0.22 * cw);
          int ya = (int)(y0 + r * ch + 0.22 * ch), yb = (int)(y0 + (r + 1) * ch - 0.22 * ch);
          if (xa < 0) xa = 0; if (xb > W - 1) xb = W - 1; if (ya < 0) ya = 0; if (yb > H - 1) yb = H - 1;
          double sum = 0, sum2 = 0; int n = 0;
          for (int y = ya; y <= yb; y += 2) for (int x = xa; x <= xb; x += 2) { double v = L[y * W + x]; sum += v; sum2 += v * v; n++; }
          if (n > 0) { double mean = sum / n; double sd = Math.Sqrt(Math.Max(0, sum2 / n - mean * mean)); if (mean < 12 && sd < 8) dark++; }
        }
      }
      if (dark < 30) return false;
      return okV >= Math.Max(4, cols - 6);
    }

    // Signature of the grid content: per cell [mean luma, std, green-excess, 8x8 thumbnail].
    public static double[] CellSig(IntPtr scan0, int stride, int w, int h, double x0, double y0, double cw, double ch, int cols, int rows) {
      byte[] raw = ReadFrame(scan0,stride*h);
      const int PER = 3 + 64;
      double[] sig = new double[cols * rows * PER];
      double[] cell8 = new double[64]; int[] cnt8 = new int[64];
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          int xa = (int)(x0 + c * cw + 0.22 * cw), xb = (int)(x0 + (c + 1) * cw - 0.22 * cw);
          int ya = (int)(y0 + r * ch + 0.22 * ch), yb = (int)(y0 + (r + 1) * ch - 0.22 * ch);
          if (xa < 0) xa = 0; if (xb > w - 1) xb = w - 1; if (ya < 0) ya = 0; if (yb > h - 1) yb = h - 1;
          double sum = 0, sum2 = 0, gex = 0; int n = 0;
          Array.Clear(cell8,0,64); Array.Clear(cnt8,0,64);
          int xspan = Math.Max(1, xb - xa + 1), yspan = Math.Max(1, yb - ya + 1);
          for (int y = ya; y <= yb; y += 2) {
            int ro = y * stride;
            int ti = Math.Min(7, (y - ya) * 8 / yspan);
            for (int x = xa; x <= xb; x += 2) {
              int i = ro + x * 3;
              int bb = raw[i], bg = raw[i + 1], br = raw[i + 2];
              int l = (bb + bg + br) / 3;
              sum += l; sum2 += l * l;
              int ex = bg - (br > bb ? br : bb);
              if (ex > 0) gex += ex;
              n++;
              int tj = Math.Min(7, (x - xa) * 8 / xspan);
              cell8[ti * 8 + tj] += l; cnt8[ti * 8 + tj]++;
            }
          }
          int k = (r * cols + c) * PER;
          if (n > 0) { double mean = sum / n; sig[k] = mean; sig[k + 1] = Math.Sqrt(Math.Max(0, sum2 / n - mean * mean)); sig[k + 2] = gex / n; }
          for (int t = 0; t < 64; t++) sig[k + 3 + t] = cnt8[t] > 0 ? cell8[t] / cnt8[t] : 0;
        }
      }
      return sig;
    }

    static double ThumbCorr(double[] a, int oa, double[] b, int ob) {
      double sa = 0, sb = 0;
      for (int i = 0; i < 64; i++) { sa += a[oa + i]; sb += b[ob + i]; }
      double ma = sa / 64.0, mb = sb / 64.0, num = 0, da = 0, db = 0;
      for (int i = 0; i < 64; i++) {
        double x = a[oa + i] - ma, y = b[ob + i] - mb;
        num += x * y; da += x * x; db += y * y;
      }
      double den = Math.Sqrt(da * db);
      return den < 1e-6 ? 1.0 : num / den;
    }

    // Compare two CellSig snapshots.
    // Returns [removedCells, replacedCells, hoverCells, ...removedIdx, ...replacedIdx].
    // removed  : an occupied cell became empty (item bought / deferred)
    // replaced : the item art in the cell changed (reroll or another item placed)
    // hover    : only the green highlight appeared (mouse hover) -> ignore this frame
    // Selection brightening and defer-mode tints keep the art structure (thumbnail correlation ~1) and are ignored.
    public static int[] SigDiff(double[] a, double[] b) {
      const int PER = 3 + 64;
      int n = a.Length / PER;
      int removed = 0, replaced = 0, hover = 0;
      int[] ridx = new int[n];
      int[] pidx = new int[n];
      for (int i = 0; i < n; i++) {
        int k = i * PER;
        double am = a[k], as_ = a[k + 1], ag = a[k + 2];
        double bm = b[k], bs = b[k + 1], bg = b[k + 2];
        double dm = bm - am, ds = bs - as_, dg = bg - ag;
        if (Math.Abs(dm) < 1.5 && Math.Abs(ds) < 1.5 && Math.Abs(dg) < 1.5) continue;
        bool aEmpty = am < 10 && as_ < 8;
        bool bEmpty = bm < 10 && bs < 8;
        if (aEmpty && bEmpty) continue;
        if (!aEmpty && bEmpty) { ridx[removed++] = i; continue; }
        if (aEmpty && !bEmpty) { pidx[replaced++] = i; continue; }
        double r = ThumbCorr(a, k + 3, b, k + 3);
        if (dg > 5 && r >= 0.90) { hover++; continue; }
        if (r >= 0.87 && Math.Abs(dm) <= 25 && Math.Abs(ds) <= 25) continue;
        pidx[replaced++] = i;
      }
      int[] res = new int[3 + removed + replaced];
      res[0] = removed; res[1] = replaced; res[2] = hover;
      Array.Copy(ridx, 0, res, 3, removed);
      Array.Copy(pidx, 0, res, 3 + removed, replaced);
      return res;
    }

    // Defer mode toggle (hourglass button top-right in the FAVOURS window) glows red while active.
    public static bool IsDeferMode(IntPtr scan0, int stride, int w, int h, double x0, double y0, double cw, double ch) {
      int xa = (int)(x0 + 10.15 * cw), xb = (int)(x0 + 11.55 * cw);
      int ya = (int)(y0 - 1.26 * ch), yb = (int)(y0 - 0.26 * ch);
      if (xa < 0) xa = 0; if (ya < 0) ya = 0; if (xb > w - 1) xb = w - 1; if (yb > h - 1) yb = h - 1;
      if (xb <= xa || yb <= ya) return false;
      byte[] raw = new byte[(xb-xa+1)*3];
      int cnt = 0, red = 0;
      for (int y = ya; y <= yb; y += 2) {
        Marshal.Copy(IntPtr.Add(scan0,y*stride+xa*3),raw,0,raw.Length);
        for (int x = xa; x <= xb; x += 2) {
          int i = (x-xa) * 3;
          int bb = raw[i], bg = raw[i + 1], br = raw[i + 2];
          cnt++;
          if (br > 120 && br > bg * 1.4 && br > bb * 1.4) red++;
        }
      }
      return cnt > 0 && red > cnt * 0.05;
    }

    public static byte[] Occupancy(byte[] L, int W, int H, double x0, double y0, double cw, double ch, int cols, int rows) {
      byte[] occ = new byte[cols * rows];
      int m = (int)(Math.Min(cw, ch) * 0.20);
      if (m < 2) m = 2;
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          int xs = (int)Math.Round(x0 + c * cw) + m;
          int xe = (int)Math.Round(x0 + (c + 1) * cw) - m;
          int ys = (int)Math.Round(y0 + r * ch) + m;
          int ye = (int)Math.Round(y0 + (r + 1) * ch) - m;
          if (xs < 0) xs = 0; if (ys < 0) ys = 0;
          if (xe > W) xe = W; if (ye > H) ye = H;
          double s = 0, s2 = 0; int n = 0;
          for (int y = ys; y < ye; y += 2) {
            for (int x = xs; x < xe; x += 2) {
              int v = L[y * W + x];
              s += v; s2 += (double)v * v; n++;
            }
          }
          if (n == 0) { occ[r * cols + c] = 1; continue; }
          double mean = s / n;
          double var = s2 / n - mean * mean;
          if (var < 0) var = 0;
          double std = Math.Sqrt(var);
          occ[r * cols + c] = (byte)((mean >= 9.0 || std >= 7.5) ? 1 : 0);
        }
      }
      return occ;
    }

    // per-cell fraction of "hover highlight" green pixels in a grid-region capture (local coords)
    public static double[] GreenCells(IntPtr scan0, int stride, int w, int h, double cw, double ch, int cols, int rows) {
      byte[] raw = new byte[stride * h];
      Marshal.Copy(scan0, raw, 0, raw.Length);
      double[] res = new double[cols * rows];
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          int xs = (int)Math.Round(c * cw) + 3, xe = (int)Math.Round((c + 1) * cw) - 3;
          int ys = (int)Math.Round(r * ch) + 3, ye = (int)Math.Round((r + 1) * ch) - 3;
          if (xs < 0) xs = 0; if (ys < 0) ys = 0;
          if (xe > w) xe = w; if (ye > h) ye = h;
          if (xe <= xs || ye <= ys) { res[r * cols + c] = 0; continue; }
          int green = 0, total = 0;
          for (int y = ys; y < ye; y += 2) {
            int ro = y * stride;
            for (int x = xs; x < xe; x += 2) {
              int i = ro + x * 3;
              int b = raw[i], g = raw[i + 1], rr = raw[i + 2];
              if (g >= 18 && g - rr >= 8 && g - b >= 10 && rr < 70) green++;
              total++;
            }
          }
          res[r * cols + c] = total > 0 ? (double)green / total : 0;
        }
      }
      return res;
    }

    // per-cell fraction of pixels that became green-dominant vs. a baseline capture (hover highlight, ignores green item art)
    public static double[] HoverCells(IntPtr baseScan0, int baseStride, IntPtr scan0, int stride, int w, int h, double cw, double ch, int cols, int rows) {
      byte[] a = new byte[baseStride * h];
      Marshal.Copy(baseScan0, a, 0, a.Length);
      byte[] b = new byte[stride * h];
      Marshal.Copy(scan0, b, 0, b.Length);
      double[] res = new double[cols * rows];
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          int xs = (int)Math.Round(c * cw) + 3, xe = (int)Math.Round((c + 1) * cw) - 3;
          int ys = (int)Math.Round(r * ch) + 3, ye = (int)Math.Round((r + 1) * ch) - 3;
          if (xs < 0) xs = 0; if (ys < 0) ys = 0;
          if (xe > w) xe = w; if (ye > h) ye = h;
          if (xe <= xs || ye <= ys) { res[r * cols + c] = 0; continue; }
          int cnt = 0, total = 0;
          for (int y = ys; y < ye; y += 2) {
            int ro = y * stride, ra = y * baseStride;
            for (int x = xs; x < xe; x += 2) {
              int i = ro + x * 3, j = ra + x * 3;
              int bb = b[i], bg = b[i + 1], br = b[i + 2];
              int ab = a[j], ag = a[j + 1], ar = a[j + 2];
              int d = Math.Abs(bb - ab) + Math.Abs(bg - ag) + Math.Abs(br - ar);
              int gs = bg - (br > bb ? br : bb);
              int gs0 = ag - (ar > ab ? ar : ab);
              if (d > 24 && bg >= 22 && gs >= 10 && gs >= gs0 + 8) cnt++;
              total++;
            }
          }
          res[r * cols + c] = total > 0 ? (double)cnt / total : 0;
        }
      }
      return res;
    }
  }
  public class ArmyVision {
    static readonly string[] SwordRows = new string[] {
        ".............##",
        "............###",
        "...........####",
        "..........####.",
        "..........####.",
        ".........####..",
        ".........####..",
        "........####...",
        "........###....",
        ".......####....",
        "......####.....",
        "......###......",
        ".....####......",
        ".#...###.......",
        "####..##.......",
        "..####.........",
        "...####........",
        ".....###.......",
        "..##...##......",
    };
    static readonly string[] BowRows = new string[] {
        "............##...",
        "............##...",
        "...........###...",
        "............###..",
        "...........#.##..",
        "..........##.###.",
        ".........##..###.",
        ".........##...##.",
        "........##....###",
        "........##....###",
        ".......##.....###",
        ".......#.....###.",
        "......##.....###.",
        ".....##....#####.",
        ".....##.....####.",
        "....##.....#####.",
        "....##.....####..",
        "...##.....#####..",
        "..###....####....",
        "..##....####.....",
        ".....#####.......",
        "..######.........",
        "####.............",
    };
    static byte[] Flat(string[] rows, out int w, out int h) {
      h = rows.Length; w = rows[0].Length;
      byte[] a = new byte[w * h];
      for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) a[y * w + x] = rows[y][x] == '#' ? (byte)1 : (byte)0;
      return a;
    }
    static double IoU(byte[] src, int sw, int sh, byte[] tpl, int tw, int th) {
      int inter = 0, uni = 0;
      for (int y = 0; y < th; y++) {
        int sy = y * sh / th;
        for (int x = 0; x < tw; x++) {
          int sx = x * sw / tw;
          bool aa = src[sy * sw + sx] != 0;
          bool bb = tpl[y * tw + x] != 0;
          if (aa && bb) inter++;
          if (aa || bb) uni++;
        }
      }
      return uni == 0 ? 0 : (double)inter / uni;
    }
    public static int ClassifyWeapon(IntPtr scan0, int stride, int w, int h, int titleX, int titleY, int titleH) {
      int bx0 = Math.Max(0, titleX - 320), bx1 = Math.Min(w - 1, titleX - 6);
      int by0 = Math.Max(0, titleY - 14), by1 = Math.Min(h - 1, titleY + titleH + 14);
      int rw = bx1 - bx0 + 1, rh = by1 - by0 + 1;
      if (rw < 10 || rh < 10) return 0;
      bool[] mask = new bool[rw * rh];
      for (int y = 0; y < rh; y++) {
        int ry = by0 + y;
        for (int x = 0; x < rw; x++) {
          int rx = bx0 + x;
          int off = ry * stride + rx * 3;
          int b = Marshal.ReadByte(scan0, off), g = Marshal.ReadByte(scan0, off + 1), r = Marshal.ReadByte(scan0, off + 2);
          mask[y * rw + x] = (r + g + b) / 3 > 95;
        }
      }
      bool[] seen = new bool[rw * rh];
      int[] stack = new int[rw * rh];
      int sw_, sh_, bw_, bh_;
      byte[] tS = Flat(SwordRows, out sw_, out sh_);
      byte[] tB = Flat(BowRows, out bw_, out bh_);
      double bestS = 0, bestB = 0;
      for (int i = 0; i < rw * rh; i++) {
        if (!mask[i] || seen[i]) continue;
        int sp = 0; stack[sp++] = i; seen[i] = true;
        int area = 0; int minx = rw, maxx = -1, miny = rh, maxy = -1;
        while (sp > 0) {
          int p = stack[--sp]; int py = p / rw, px = p % rw;
          area++;
          if (px < minx) minx = px; if (px > maxx) maxx = px; if (py < miny) miny = py; if (py > maxy) maxy = py;
          for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
            int ny = py + dy, nx = px + dx;
            if (ny < 0 || ny >= rh || nx < 0 || nx >= rw) continue;
            int q = ny * rw + nx;
            if (mask[q] && !seen[q]) { seen[q] = true; stack[sp++] = q; }
          }
        }
        int bw = maxx - minx + 1, bh = maxy - miny + 1;
        if (area >= 30 && area <= 320 && bw >= 10 && bw <= 26 && bh >= 13 && bh <= 30) {
          int gx = bx0 + minx, gy = by0 + miny;
          if (gx < titleX - 320 || gx > titleX - 6 || gy < titleY - 14 || gy > titleY + titleH + 14) continue;
          byte[] m = new byte[bw * bh];
          for (int yy = 0; yy < bh; yy++) for (int xx = 0; xx < bw; xx++) m[yy * bw + xx] = mask[(miny + yy) * rw + (minx + xx)] ? (byte)1 : (byte)0;
          double sI = IoU(m, bw, bh, tS, sw_, sh_);
          double bI = IoU(m, bw, bh, tB, bw_, bh_);
          if (sI > bestS) bestS = sI;
          if (bI > bestB) bestB = bI;
        }
      }
      if (bestS >= 0.62 && bestS > bestB + 0.08) return 1;
      if (bestB >= 0.62 && bestB > bestS + 0.08) return 2;
      return 0;
    }
    public static double RegionStd(IntPtr scan0, int stride, int w, int h, int cx, int cy, int hw, int hh) {
      int x0 = Math.Max(0, cx - hw), x1 = Math.Min(w, cx + hw);
      int y0 = Math.Max(0, cy - hh), y1 = Math.Min(h, cy + hh);
      if (x1 - x0 < 4 || y1 - y0 < 4) return 0;
      double s = 0, s2 = 0; int n = 0;
      for (int y = y0; y < y1; y += 2) for (int x = x0; x < x1; x += 2) {
        int off = y * stride + x * 3;
        double v = (Marshal.ReadByte(scan0, off) + Marshal.ReadByte(scan0, off + 1) + Marshal.ReadByte(scan0, off + 2)) / 3.0;
        s += v; s2 += v * v; n++;
      }
      if (n < 4) return 0;
      double mean = s / n; double var = s2 / n - mean * mean;
      if (var < 0) var = 0;
      return Math.Sqrt(var);
    }
    public static double[] CellSig(IntPtr scan0, int stride, int w, int h, int cx, int cy) {
      int nx = 12, ny = 9;
      int bx0 = cx - 40, by0 = cy - 45, bw = 80, bh = 93;
      double[] v = new double[nx * ny * 3];
      for (int by = 0; by < ny; by++) {
        for (int bx = 0; bx < nx; bx++) {
          int sx0 = bx0 + bx * bw / nx, sx1 = bx0 + (bx + 1) * bw / nx;
          int sy0 = by0 + by * bh / ny, sy1 = by0 + (by + 1) * bh / ny;
          double sr = 0, sg = 0, sb = 0; int n = 0;
          for (int y = sy0; y < sy1; y++) {
            if (y < 0 || y >= h) continue;
            for (int x = sx0; x < sx1; x++) {
              if (x < 0 || x >= w) continue;
              int off = y * stride + x * 3;
              sb += Marshal.ReadByte(scan0, off); sg += Marshal.ReadByte(scan0, off + 1); sr += Marshal.ReadByte(scan0, off + 2); n++;
            }
          }
          int idx = (by * nx + bx) * 3;
          v[idx] = n > 0 ? sr / n : 0; v[idx + 1] = n > 0 ? sg / n : 0; v[idx + 2] = n > 0 ? sb / n : 0;
        }
      }
      int m = nx * ny;
      for (int ch = 0; ch < 3; ch++) {
        double mean = 0; for (int i = 0; i < m; i++) mean += v[i * 3 + ch]; mean /= m;
        double ss = 0; for (int i = 0; i < m; i++) { double d = v[i * 3 + ch] - mean; ss += d * d; }
        double sd = Math.Sqrt(ss / m); if (sd < 1e-6) sd = 1e-6;
        for (int i = 0; i < m; i++) v[i * 3 + ch] = (v[i * 3 + ch] - mean) / sd;
      }
      return v;
    }
    public static int[] ReserveRowCenters(IntPtr scan0, int stride, int w, int h) {
      double sf = w / 2560.0;
      int y0 = (int)Math.Round(150 * sf), y1 = (int)Math.Round(1345 * sf);
      if (y1 > h) y1 = h;
      int hw = (int)Math.Round(30 * sf);
      int[] cols = new int[] { (int)Math.Round(1046 * sf), (int)Math.Round(1181 * sf), (int)Math.Round(1316 * sf), (int)Math.Round(1451 * sf) };
      int n = y1 - y0;
      double[] B = new double[n];
      for (int y = y0; y < y1; y++) {
        double best = 0;
        for (int ci = 0; ci < cols.Length; ci++) {
          int cx = cols[ci];
          if (cx - hw < 0 || cx + hw > w) continue;
          double s = 0; int cnt = 0;
          for (int x = cx - hw; x < cx + hw; x++) {
            int off = y * stride + x * 3;
            s += (Marshal.ReadByte(scan0, off) + Marshal.ReadByte(scan0, off + 1) + Marshal.ReadByte(scan0, off + 2)) / 3.0;
            cnt++;
          }
          double v = s / Math.Max(1, cnt);
          if (v > best) best = v;
        }
        B[y - y0] = best;
      }
      int minLen = (int)Math.Round(55 * sf);
      int off14 = (int)Math.Round(14 * sf);
      List<int> centers = new List<int>();
      int i = 0;
      while (i < n) {
        if (B[i] > 45.0) {
          int j = i; while (j < n && B[j] > 45.0) j++;
          if (j - i >= minLen) centers.Add(y0 + (i + j - 1) / 2 + off14);
          i = j;
        } else i++;
      }
      return centers.ToArray();
    }
    // returns { meanLuma, warmFraction } of a card-paper (parchment) region of the game frame
    public static double[] ParchmentStats(IntPtr scan0, int stride, int w, int h, int x0, int y0, int cw, int ch) {
      if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0;
      if (x0 + cw > w) cw = w - x0; if (y0 + ch > h) ch = h - y0;
      if (cw <= 0 || ch <= 0) return new double[] { 0, 0 };
      byte[] row = new byte[cw * 3];
      double sum = 0; int total = 0; int warm = 0;
      long basePtr = scan0.ToInt64();
      for (int y = y0; y < y0 + ch; y += 3) {
        Marshal.Copy(new IntPtr(basePtr + (long)y * stride + (long)x0 * 3), row, 0, cw * 3);
        for (int x = 0; x < cw; x += 3) {
          int i = x * 3;
          int b = row[i], g = row[i + 1], r = row[i + 2];
          double lum = (r + g + b) / 3.0;
          sum += lum; total++;
          if (lum > 80 && r > g && g > b && r - b > 8) warm++;
        }
      }
      return new double[] { total > 0 ? sum / total : 0, total > 0 ? (double)warm / total : 0 };
    }
    public static double Corr(double[] a, double[] b) {
      if (a == null || b == null) return -1;
      int n = Math.Min(a.Length, b.Length);
      double s = 0; for (int i = 0; i < n; i++) s += a[i] * b[i];
      return n > 0 ? s / n : -1;
    }
  }

    public static class StashVision {
        // Traditional Chinese stack font, sampled with the same 10x12 normalization as FindNumbersIn.
        static readonly string[] ZhDigits = {
            ".....#.....###..###..##....##.###.....####......####......####......####......####......##.##.....##.##....##....#####..",
            "..#####....######......####......####......####......####......####......####......####......####...####################",
            "....#.....###...###.##.....##........##........##........##.......##.......###.....####.....###......###......##########",
            "....#.....###...###..#.....##........###.......##......###.....#####.........##.........##........####.....###.#######..",
            "......##......####......####.....##.##....###.##....##..##...##...##..##########.########.......##........##........##..",
            ".########..########..##........##........#######...##...###........###........##........##........############.#######..",
            "......#.....###..###.###.......##.......##........##..####..###.....####......#####.....##.##.....##.##.....##...#####..",
            "####################.......##.......##.......##........##.......##........##........##........##.......###.......###....",
            "..######...###..####.##.....##.##.....##.####..##....#####....##.###..###....#####......####......######..####..######..",
            "....#......###..###.###....##.##......####......####......##.#########..####..##........##.......##.......###..######...",
            "...######..####..###.##........##.......##..####..#########.###....#####......##.#......##.##.....##.####.####...#####.." // alternate 16px six
        };
        static readonly string[][] Templates = new string[][] {
            new string[] { "...####...", "..######..", ".##...###.", "###....##.", "##.....###", "##.....###", "##.....###", "##.....##.", "###....##.", ".##....##.", ".###..##..", "..#####..." },
            new string[] { ".....#####", "##########", "##...#####", ".....#####", ".....#####", ".....#####", ".....#####", ".....#####", ".....#####", ".....#####", ".....#####", ".....#####" },
            new string[] { ".#######..", "###..####.", "##....###.", "......####", "......###.", ".....###..", ".....###..", "....###...", "...##.....", ".###......", "##########", "##########" },
            new string[] { ".#######..", "###..####.", "##....###.", ".....####.", ".....##...", "....####..", "......####", "......####", "......####", "......###.", "...#####..", "####......" },
            new string[] { ".....###..", ".....###..", "....####..", "...#####..", "..#..###..", ".##..###..", "##...###..", "##########", "##########", ".....###..", ".....###..", ".....###.." },
            new string[] { ".########.", ".########.", "###.......", "###.......", "#######...", "....#####.", "......####", "......####", "......###.", "......###.", "...#####..", "#####....." },
            new string[] { ".....###..", "..#######.", "..###.....", ".##.......", ".##.......", "###.#####.", "###...####", "###....###", ".##.....##", ".##....###", ".###...##.", "...#####.." },
            new string[] { "##########", "##########", "......###.", ".....###..", ".....##...", "....##....", "....##....", "...##.....", "..###.....", ".###......", ".##.......", "###......." },
            new string[] { "...#####..", "..########", ".##.....##", ".###....#.", ".####..#..", "..#####...", "..#######.", ".###..####", ".#......##", "##......##", "###....###", "..######.." },
            new string[] { "...####...", ".###.####.", ".##...###.", "###....##.", "###....###", "###....###", ".#########", "...##..##.", ".......##.", "......###.", "##...###..", ".#####...." },
        };

        static readonly byte[][] TBits = BuildBits();
        static readonly int[] TCount = BuildCounts();
        static byte[][] BuildBits() {
            byte[][] all = new byte[10][];
            for (int d = 0; d < 10; d++) {
                byte[] b = new byte[120];
                for (int y = 0; y < 12; y++) for (int x = 0; x < 10; x++) b[y * 10 + x] = (byte)(Templates[d][y][x] == '#' ? 1 : 0);
                all[d] = b;
            }
            return all;
        }
        static int[] BuildCounts() {
            int[] c = new int[10];
            for (int d = 0; d < 10; d++) { int s = 0; for (int i = 0; i < 120; i++) s += TBits[d][i]; c[d] = s; }
            return c;
        }

        class Glyph { public int X, Y, W, H, D, Seed; }
        // One worker-owned tab. Component labels use seed offset + 1, stable
        // even when earlier digits are inserted, split, joined or removed.
        class CountCache {
            public string Key, Text;
            public int[] Labels, Stack;
            public bool[] Dirty;
            public List<Glyph> Glyphs;
            public byte[] Pixels, Next;
            public int Pitch;
        }
        [ThreadStatic] static CountCache counts;
        [ThreadStatic] public static int ReusedDigits, ChangedComponents;
        public static void ClearCounts() { counts=null; }
        public static bool SameIcon(int x, int y, int width, int height) {
            CountCache c=counts;
            if (c==null || c.Next==null || x<0 || y<0 || (x+width)*3>c.Pitch ||
                (y+height)*c.Pitch>c.Pixels.Length) return false;
            for (int row=y; row<y+height; row++) {
                int start=row*c.Pitch+x*3;
                for (int i=start; i<start+width*3; i++)
                    if (c.Pixels[i]!=c.Next[i]) return false;
            }
            return true;
        }

        public static string FindNumbers(IntPtr scan0, int stride, int w, int h, double scale) {
            return FindNumbersIn(scan0, stride, w, h, scale, 30, 186, 900, 1012);
        }

        public static string FindNumbersIn(IntPtr scan0, int stride, int w, int h, double scale, double rx0, double ry0, double rx1, double ry1, bool zh = false, bool scaledSlots = false, string tab = null) {
            if (scale <= 0) scale = w / 2560.0;
            int x0 = Math.Max(0, (int)Math.Round(rx0 * scale));
            int x1 = Math.Min(w, (int)Math.Round(rx1 * scale));
            int y0 = Math.Max(0, (int)Math.Round(ry0 * scale));
            int y1 = Math.Min(h, (int)Math.Round(ry1 * scale));
            int rw = x1 - x0, rh = y1 - y0;
            if (rw < 50 || rh < 50) return "";
            bool incremental = !String.IsNullOrEmpty(tab);
            string key = String.Join("|",tab,w,h,stride,scale,x0,y0,x1,y1,zh,scaledSlots);
            CountCache cache = incremental && counts!=null && counts.Key==key ? counts : new CountCache();
            if (incremental) counts=null; // never reuse a partially updated frame on error
            int size = rw*rh;
            int[] lab = cache.Labels ?? new int[size];
            int[] stack = cache.Stack ?? new int[size];
            bool[] dirty = cache.Dirty ?? new bool[size+1];
            if (cache.Dirty!=null) Array.Clear(dirty,0,dirty.Length);
            // Include the region below stack counts needed for learned icon signatures.
            int length = stride*Math.Min(h,y1+(int)Math.Ceiling(68*scale));
            byte[] data = cache.Next ?? new byte[length];
            Marshal.Copy(scan0, data, 0, length);
            byte[] prior=cache.Pixels;
            cache.Next=prior; cache.Pixels=data; cache.Pitch=stride;
            ReusedDigits=ChangedComponents=0;
            bool changed=prior==null;
            for (int y = 0; y < rh; y++) {
                int rowOff = (y0 + y) * stride;
                for (int x = 0; x < rw; x++) {
                    int i=y*rw+x, o = rowOff + (x0 + x) * 3;
                    int b = data[o], g = data[o + 1], r = data[o + 2];
                    if (prior!=null && prior[o]==b && prior[o+1]==g && prior[o+2]==r) continue;
                    int lum = (r * 299 + g * 587 + b * 114) / 1000;
                    int mx = Math.Max(r, Math.Max(g, b)); int mn = Math.Min(r, Math.Min(g, b));
                    bool white = lum > (scaledSlots ? 150 : 170) && (mx - mn) < (scaledSlots ? 65 : 40);
                    if (white == (lab[i]>0)) continue;
                    changed=true;
                    // Invalidate all old components touching this pixel before
                    // rewriting its label. Negative entries are new white pixels.
                    if (prior!=null)
                        for (int ny=Math.Max(0,y-1);ny<=Math.Min(rh-1,y+1);ny++)
                            for (int nx=Math.Max(0,x-1);nx<=Math.Min(rw-1,x+1);nx++) {
                                int id=lab[ny*rw+nx];
                                if (id>0) dirty[id]=true;
                            }
                    lab[i]=white ? -1 : 0;
                }
            }
            if (!changed) {
                ReusedDigits=cache.Glyphs.Count;
                counts=cache;
                return cache.Text;
            }
            List<Glyph> glyphs = new List<Glyph>();
            if (prior!=null) {
                foreach (Glyph gl in cache.Glyphs) if (!dirty[gl.Seed]) glyphs.Add(gl);
                ReusedDigits=glyphs.Count;
                for (int i=0;i<size;i++) if (lab[i]>0 && dirty[lab[i]]) lab[i]=-1;
            }
            int hmin = (int)Math.Round(11 * scale), hmax = (int)Math.Round(18 * scale);
            int wmin = (int)Math.Round(1 * scale), wmax = (int)Math.Round(14 * scale);
            byte[] sub = new byte[120];
            for (int i = 0; i < size; i++) {
                if (lab[i]!=-1) continue;
                int comp=i+1; ChangedComponents++;
                int sp = 0; stack[sp++] = i; lab[i] = comp;
                int bx0 = rw, bx1 = -1, by0 = rh, by1 = -1;
                while (sp > 0) {
                    int p = stack[--sp]; int py = p / rw, px = p % rw;
                    if (px < bx0) bx0 = px; if (px > bx1) bx1 = px;
                    if (py < by0) by0 = py; if (py > by1) by1 = py;
                    for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                        int nx = px + dx, ny = py + dy;
                        if (nx < 0 || ny < 0 || nx >= rw || ny >= rh) continue;
                        int q = ny * rw + nx;
                        if (lab[q]==-1) { lab[q] = comp; stack[sp++] = q; }
                    }
                }
                int cw = bx1 - bx0 + 1, ch = by1 - by0 + 1;
                // Adjacent wide digits (notably 44) touch. Split at the 12px character pitch.
                int start = bx0, width = cw;
                int parts = zh && cw > wmax ? (int)Math.Round(cw / (12 * scale)) : 1;
                if (parts < 1 || parts > 5) continue;
                for (int part = 0; part < parts; part++) {
                    bx0 = start + width * part / parts;
                    cw = start + width * (part+1) / parts - bx0;
                    if (ch < hmin || ch > hmax || cw < wmin || cw > wmax) continue;
                    if (zh && (ch < Math.Round((scaledSlots ? 12 : 14)*scale) || cw < Math.Round((scaledSlots ? 5 : 7)*scale))) continue;
                    for (int ty = 0; ty < 12; ty++) for (int tx = 0; tx < 10; tx++) {
                        double sx = (tx + 0.5) * cw / 10.0 - 0.5;
                        double sy = (ty + 0.5) * ch / 12.0 - 0.5;
                        int ix = (int)Math.Floor(sx), iy = (int)Math.Floor(sy);
                        double fx = sx - ix, fy = sy - iy;
                        double v = 0;
                        for (int dy = 0; dy < 2; dy++) for (int dx = 0; dx < 2; dx++) {
                            int qx = ix + dx, qy = iy + dy;
                            if (qx < 0 || qy < 0 || qx >= cw || qy >= ch) continue;
                            if (lab[(by0 + qy) * rw + bx0 + qx] != comp) continue;
                            double wgt = (dx == 0 ? 1 - fx : fx) * (dy == 0 ? 1 - fy : fy);
                            v += wgt;
                        }
                        sub[ty * 10 + tx] = (byte)(v > 0.392 ? 1 : 0);
                    }
                    double s1 = 0; for (int q = 0; q < 120; q++) s1 += sub[q];
                    int best = -1; double bestSim = 0;
                    for (int d = 0; d < (zh ? ZhDigits.Length : 10); d++) {
                        double dot = 0, count = 0;
                        for (int q = 0; q < 120; q++) {
                            int bit = zh ? (ZhDigits[d][q] == '#' ? 1 : 0) : TBits[d][q];
                            dot += sub[q] * bit;
                            count += bit;
                        }
                        double sim = dot / (Math.Sqrt(s1) * Math.Sqrt(count) + 1e-9);
                        if (sim > bestSim) { bestSim = sim; best = d == 10 ? 6 : d; }
                    }
                    if (best >= 0 && bestSim >= (scaledSlots ? 0.70 : zh ? 0.82 : 0.74)) {
                        Glyph gl = new Glyph(); gl.Seed=comp;
                        gl.X = x0 + bx0; gl.Y = y0 + by0; gl.W = cw; gl.H = ch; gl.D = best;
                        glyphs.Add(gl);
                    }
                }
            }
            glyphs.Sort(delegate(Glyph a, Glyph b2) { int c = a.X.CompareTo(b2.X); return c != 0 ? c : a.Y.CompareTo(b2.Y); });
            List<List<Glyph>> groups = new List<List<Glyph>>();
            double ytol = 4 * scale, xtol = 10 * scale;
            foreach (Glyph g in glyphs) {
                bool placed = false;
                foreach (List<Glyph> grp in groups) {
                    Glyph last = grp[grp.Count - 1];
                    if (Math.Abs(g.Y - last.Y) <= ytol) {
                        int gap = g.X - (last.X + last.W);
                        if (gap >= 0 && gap <= xtol) { grp.Add(g); placed = true; break; }
                    }
                }
                if (!placed) { List<Glyph> ng = new List<Glyph>(); ng.Add(g); groups.Add(ng); }
            }
            StringBuilder sb = new StringBuilder();
            foreach (List<Glyph> grp in groups) {
                sb.Append(grp[0].X).Append(',').Append(grp[0].Y).Append(',');
                foreach (Glyph g in grp) sb.Append(g.D);
                sb.Append('\n');
            }
            string text=sb.ToString();
            if (incremental) {
                cache.Key=key; cache.Labels=lab; cache.Stack=stack; cache.Dirty=dirty;
                cache.Glyphs=glyphs; cache.Text=text;
                counts=cache;
            }
            return text;
        }
            // Pixel fallback for tooltip numbers that Windows OCR sometimes drops (e.g. "7 (7)").
        // Reads white/silver digit glyphs in a pixel region and returns "per|total" (two groups
        // separated by the widest horizontal gap, i.e. the parenthesized total).
        public static string DigitSplit(IntPtr scan0, int stride, int w, int h, double scale, double rx0, double ry0, double rx1, double ry1, int hmin, int hmax) {
            if (scale <= 0) scale = w / 2560.0;
            int x0 = Math.Max(0, (int)Math.Round(rx0 * scale));
            int x1 = Math.Min(w, (int)Math.Round(rx1 * scale));
            int y0 = Math.Max(0, (int)Math.Round(ry0 * scale));
            int y1 = Math.Min(h, (int)Math.Round(ry1 * scale));
            int rw = x1 - x0, rh = y1 - y0;
            if (rw < 20 || rh < 10) return "";
            byte[] data = new byte[stride * h];
            Marshal.Copy(scan0, data, 0, data.Length);
            byte[] mask = new byte[rw * rh];
            for (int y = 0; y < rh; y++) {
                int rowOff = (y0 + y) * stride;
                for (int x = 0; x < rw; x++) {
                    int o = rowOff + (x0 + x) * 3;
                    int b = data[o], g = data[o + 1], r = data[o + 2];
                    int lum = (r * 299 + g * 587 + b * 114) / 1000;
                    int mx = Math.Max(r, Math.Max(g, b)); int mn = Math.Min(r, Math.Min(g, b));
                    if (lum > 85 && (mx - mn) < 70) mask[y * rw + x] = 1;
                }
            }
            int[] lab = new int[rw * rh];
            int[] stack = new int[rw * rh];
            int comp = 0;
            List<Glyph> glyphs = new List<Glyph>();
            int wmin = Math.Max(1, (int)Math.Round(2 * scale));
            int wmax = Math.Max(6, (int)Math.Round(18 * scale));
            int hminS = Math.Max(4, (int)Math.Round(hmin * scale));
            int hmaxS = Math.Max(hminS + 1, (int)Math.Round(hmax * scale));
            byte[] sub = new byte[120];
            for (int i = 0; i < mask.Length; i++) {
                if (mask[i] == 0 || lab[i] != 0) continue;
                comp++;
                int sp = 0; stack[sp++] = i; lab[i] = comp;
                int bx0 = rw, bx1 = -1, by0 = rh, by1 = -1;
                while (sp > 0) {
                    int p = stack[--sp]; int py = p / rw, px = p % rw;
                    if (px < bx0) bx0 = px; if (px > bx1) bx1 = px;
                    if (py < by0) by0 = py; if (py > by1) by1 = py;
                    for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                        int nx = px + dx, ny = py + dy;
                        if (nx < 0 || ny < 0 || nx >= rw || ny >= rh) continue;
                        int q = ny * rw + nx;
                        if (mask[q] != 0 && lab[q] == 0) { lab[q] = comp; stack[sp++] = q; }
                    }
                }
                int cw = bx1 - bx0 + 1, ch = by1 - by0 + 1;
                if (ch < hminS || ch > hmaxS || cw < wmin || cw > wmax) continue;
                for (int ty = 0; ty < 12; ty++) for (int tx = 0; tx < 10; tx++) {
                    double sx = (tx + 0.5) * cw / 10.0 - 0.5;
                    double sy = (ty + 0.5) * ch / 12.0 - 0.5;
                    int ix = (int)Math.Floor(sx), iy = (int)Math.Floor(sy);
                    double fx = sx - ix, fy = sy - iy;
                    double v = 0;
                    for (int dy = 0; dy < 2; dy++) for (int dx = 0; dx < 2; dx++) {
                        int qx = ix + dx, qy = iy + dy;
                        if (qx < 0 || qy < 0 || qx >= cw || qy >= ch) continue;
                        if (lab[(by0 + qy) * rw + bx0 + qx] != comp) continue;
                        double wgt = (dx == 0 ? 1 - fx : fx) * (dy == 0 ? 1 - fy : fy);
                        v += wgt;
                    }
                    sub[ty * 10 + tx] = (byte)(v > 0.392 ? 1 : 0);
                }
                double s1 = 0; for (int q = 0; q < 120; q++) s1 += sub[q];
                int best = -1; double bestSim = 0;
                for (int d = 0; d < 10; d++) {
                    double dot = 0; byte[] tb = TBits[d];
                    for (int q = 0; q < 120; q++) dot += sub[q] * tb[q];
                    double sim = dot / (Math.Sqrt(s1) * Math.Sqrt(TCount[d]) + 1e-9);
                    if (sim > bestSim) { bestSim = sim; best = d; }
                }
                if (best >= 0 && bestSim >= 0.70) {
                    Glyph gl = new Glyph();
                    gl.X = x0 + bx0; gl.Y = y0 + by0; gl.W = cw; gl.H = ch; gl.D = best;
                    glyphs.Add(gl);
                }
            }
            if (glyphs.Count < 2) return "";
            glyphs.Sort(delegate(Glyph a, Glyph b2) { int c = a.X.CompareTo(b2.X); return c != 0 ? c : a.Y.CompareTo(b2.Y); });
            int split = -1; int bestGap = (int)Math.Round(10 * scale);
            for (int i = 0; i + 1 < glyphs.Count; i++) {
                int gap = glyphs[i + 1].X - (glyphs[i].X + glyphs[i].W);
                if (gap > bestGap && Math.Abs(glyphs[i + 1].Y - glyphs[i].Y) <= 8 * scale) { bestGap = gap; split = i; }
            }
            if (split < 0) return "";
            StringBuilder g1 = new StringBuilder(); StringBuilder g2 = new StringBuilder();
            for (int i = 0; i <= split; i++) g1.Append(glyphs[i].D);
            for (int i = split + 1; i < glyphs.Count; i++) g2.Append(glyphs[i].D);
            if (g1.Length == 0 || g2.Length == 0) return "";
            return g1.ToString() + "|" + g2.ToString();
        }
    }

    // Ritual altar (FAVOURS) icon matcher: identifies grid items without hovering.
    // Thumbnails are precomputed per item icon by _tools/build-ritual-thumbs.py
    // (RGBA at 24 px/cell coarse + 47 px/cell fine, footprint cols/rows).
    public static class RitIcons {
        class IconEntry {
            public string Name;
            public int Cols, Rows;
            public int CW, CH, FW, FH;
            public byte[] Coarse;
            public byte[] Fine;
        }
        class Scored { public double V; public IconEntry E; }
        static List<IconEntry> icons = new List<IconEntry>();
        static List<IconEntry> learned = new List<IconEntry>();
        static bool loadTried = false;
        static string lastErr = "";

        static HashSet<string> allowed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static HashSet<string> focuses = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        public static void Configure(string[] names, string[] focusNames) {
            previousGrid = null;
            allowed = new HashSet<string>(names, StringComparer.OrdinalIgnoreCase);
            focuses = new HashSet<string>(focusNames, StringComparer.OrdinalIgnoreCase);
        }
        // Focus art is square in the icon feed but centered in three inventory rows.
        static byte[] CenterFocus(byte[] src, int width, int height) {
            byte[] dst = new byte[width * height * 4];
            Buffer.BlockCopy(src, 0, dst, ((height-width)/2)*width*4, src.Length);
            return dst;
        }
        static List<IconEntry> RitualPool() {
            var pool = new List<IconEntry>();
            foreach (IconEntry e in icons) {
                if (!allowed.Contains(e.Name)) continue;
                if (focuses.Contains(e.Name) && e.Cols == 2 && e.Rows == 2) {
                    pool.Add(new IconEntry { Name=e.Name, Cols=2, Rows=3, CW=48, CH=72, FW=94, FH=141,
                        Coarse=CenterFocus(e.Coarse,48,72), Fine=CenterFocus(e.Fine,94,141) });
                } else pool.Add(e);
            }
            return pool;
        }
        public static int Count() { return icons.Count; }
        public static int LearnedCount() { return learned.Count; }
        public static string LastError() { return lastErr; }

        static void LoadFile(string path, bool isLearned) {
            using (System.IO.FileStream fs = System.IO.File.OpenRead(path))
            using (System.IO.Compression.GZipStream gz = new System.IO.Compression.GZipStream(fs, System.IO.Compression.CompressionMode.Decompress)) {
                System.IO.MemoryStream ms = new System.IO.MemoryStream();
                byte[] buf = new byte[65536];
                int n;
                while ((n = gz.Read(buf, 0, buf.Length)) > 0) ms.Write(buf, 0, n);
                byte[] data = ms.ToArray();
                if (data.Length < 8) return;
                if (Encoding.ASCII.GetString(data, 0, 4) != "RTI1") return;
                int count = BitConverter.ToInt32(data, 4);
                int p = 8;
                for (int k = 0; k < count; k++) {
                    int nl = (int)BitConverter.ToUInt16(data, p); p += 2;
                    string nm = Encoding.UTF8.GetString(data, p, nl); p += nl;
                    int cols = data[p]; int rows = data[p + 1]; p += 2;
                    IconEntry e = new IconEntry();
                    e.Name = nm; e.Cols = cols; e.Rows = rows;
                    e.CW = (int)Math.Round(cols * 24.0); e.CH = (int)Math.Round(rows * 24.0);
                    int cs = e.CW * e.CH * 4;
                    e.Coarse = new byte[cs]; Buffer.BlockCopy(data, p, e.Coarse, 0, cs); p += cs;
                    e.FW = cols * 47; e.FH = rows * 47;
                    int fsn = e.FW * e.FH * 4;
                    e.Fine = new byte[fsn]; Buffer.BlockCopy(data, p, e.Fine, 0, fsn); p += fsn;
                    icons.Add(e);
                    if (isLearned) learned.Add(e);
                }
            }
        }

        public static int Load(string path) {
            if (loadTried) return icons.Count;
            loadTried = true;
            try { LoadFile(path, false); } catch (Exception ex) { icons.Clear(); lastErr = ex.Message; }
            try {
                string lp = System.IO.Path.Combine(System.IO.Path.GetDirectoryName(path), "poe2-ritual-learned.bin.gz");
                if (System.IO.File.Exists(lp)) LoadFile(lp, true);
            } catch (Exception ex2) { lastErr = ex2.Message; }
            return icons.Count;
        }

        public static string FootprintOf(string name) {
            string key = name.Trim().ToLowerInvariant();
            foreach (IconEntry e in RitualPool()) if (e.Name == key) return e.Cols + "," + e.Rows;
            return "";
        }

        // Learn a new icon art variant from the current frame block (cell-aligned top-left) and add it to the live set.
        public static int LearnBlock(IntPtr scan0, int stride, int w, int h, double gx, double gy, double cw, double ch, int c0, int r0, int cols, int rows, string name) {
            try {
                if (cols < 1 || rows < 1 || cols > 8 || rows > 8) return 0;
                byte[] data = new byte[stride * h];
                Marshal.Copy(scan0, data, 0, data.Length);
                int bx0 = (int)Math.Round(gx + c0 * cw), by0 = (int)Math.Round(gy + r0 * ch);
                int bx1 = (int)Math.Round(gx + (c0 + cols) * cw), by1 = (int)Math.Round(gy + (r0 + rows) * ch);
                if (bx0 < 0) bx0 = 0; if (by0 < 0) by0 = 0; if (bx1 > w) bx1 = w; if (by1 > h) by1 = h;
                int W = bx1 - bx0, H = by1 - by0;
                if (W < 12 || H < 12) return 0;
                IconEntry e = new IconEntry();
                e.Name = name.Trim().ToLowerInvariant(); e.Cols = cols; e.Rows = rows;
                e.CW = (int)Math.Round(cols * 24.0); e.CH = (int)Math.Round(rows * 24.0);
                e.FW = cols * 47; e.FH = rows * 47;
                e.Coarse = new byte[e.CW * e.CH * 4];
                e.Fine = new byte[e.FW * e.FH * 4];
                double[] tr = new double[e.CW * e.CH], tg = new double[e.CW * e.CH], tb = new double[e.CW * e.CH];
                MakeThumb(data, stride, bx0, by0, W, H, e.CW, e.CH, tr, tg, tb);
                for (int i = 0; i < tr.Length; i++) {
                    e.Coarse[i * 4] = (byte)Math.Max(0, Math.Min(255, Math.Round(tr[i])));
                    e.Coarse[i * 4 + 1] = (byte)Math.Max(0, Math.Min(255, Math.Round(tg[i])));
                    e.Coarse[i * 4 + 2] = (byte)Math.Max(0, Math.Min(255, Math.Round(tb[i])));
                    e.Coarse[i * 4 + 3] = 255;
                }
                double[] fr = new double[e.FW * e.FH], fg = new double[e.FW * e.FH], fb = new double[e.FW * e.FH];
                MakeThumb(data, stride, bx0, by0, W, H, e.FW, e.FH, fr, fg, fb);
                for (int i = 0; i < fr.Length; i++) {
                    e.Fine[i * 4] = (byte)Math.Max(0, Math.Min(255, Math.Round(fr[i])));
                    e.Fine[i * 4 + 1] = (byte)Math.Max(0, Math.Min(255, Math.Round(fg[i])));
                    e.Fine[i * 4 + 2] = (byte)Math.Max(0, Math.Min(255, Math.Round(fb[i])));
                    e.Fine[i * 4 + 3] = 255;
                }
                previousGrid = null;
                learned.Add(e); icons.Add(e);
                return 1;
            } catch { return 0; }
        }

        public static int SaveLearned(string path) {
            try {
                System.IO.MemoryStream ms = new System.IO.MemoryStream();
                byte[] hdr = Encoding.ASCII.GetBytes("RTI1");
                ms.Write(hdr, 0, 4);
                ms.Write(BitConverter.GetBytes(learned.Count), 0, 4);
                foreach (IconEntry e in learned) {
                    byte[] nb = Encoding.UTF8.GetBytes(e.Name);
                    ms.Write(BitConverter.GetBytes((ushort)nb.Length), 0, 2);
                    ms.Write(nb, 0, nb.Length);
                    ms.WriteByte((byte)e.Cols); ms.WriteByte((byte)e.Rows);
                    ms.Write(e.Coarse, 0, e.Coarse.Length);
                    ms.Write(e.Fine, 0, e.Fine.Length);
                }
                using (System.IO.FileStream fs = System.IO.File.Create(path))
                using (System.IO.Compression.GZipStream gz = new System.IO.Compression.GZipStream(fs, System.IO.Compression.CompressionMode.Compress)) {
                    byte[] raw = ms.ToArray();
                    gz.Write(raw, 0, raw.Length);
                }
                return learned.Count;
            } catch { return -1; }
        }

        static bool[] BuildMask(int tw, int th) {
            bool[] m = new bool[tw * th];
            int nx = (int)(tw * 0.36), ny = (int)(th * 0.36);
            int bx = (int)(tw * 0.55), by = (int)(th * 0.55);
            // Corner badges occupy part of one cell, even on tall weapons.
            if (th == tw * 2 && tw >= 48) {
                nx /= 2; ny /= 4;
                bx = tw - (tw-bx)/2; by = th - (th-by)/4;
            }
            for (int y = 0; y < th; y++) {
                for (int x = 0; x < tw; x++) {
                    bool ok = true;
                    if (y < 1 || x < 1 || y >= th - 1 || x >= tw - 1) ok = false;
                    if (x < nx && y < ny) ok = false;
                    if (x >= bx && y >= by) ok = false;
                    m[y * tw + x] = ok;
                }
            }
            return m;
        }

        static void MakeThumb(byte[] data, int stride, int bx0, int by0, int W, int H, int tw, int th, double[] tr, double[] tg, double[] tb) {
            for (int j = 0; j < th; j++) {
                double sy = (j + 0.5) * H / th - 0.5;
                if (sy < 0) sy = 0; if (sy > H - 1) sy = H - 1;
                int y0 = (int)Math.Floor(sy); int y1 = Math.Min(y0 + 1, H - 1); double fy = sy - y0;
                for (int i = 0; i < tw; i++) {
                    double sx = (i + 0.5) * W / tw - 0.5;
                    if (sx < 0) sx = 0; if (sx > W - 1) sx = W - 1;
                    int x0 = (int)Math.Floor(sx); int x1 = Math.Min(x0 + 1, W - 1); double fx = sx - x0;
                    int o00 = ((by0 + y0) * stride + (bx0 + x0) * 3);
                    int o10 = ((by0 + y0) * stride + (bx0 + x1) * 3);
                    int o01 = ((by0 + y1) * stride + (bx0 + x0) * 3);
                    int o11 = ((by0 + y1) * stride + (bx0 + x1) * 3);
                    double w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy), w01 = (1 - fx) * fy, w11 = fx * fy;
                    double b = data[o00] * w00 + data[o10] * w10 + data[o01] * w01 + data[o11] * w11;
                    double g = data[o00 + 1] * w00 + data[o10 + 1] * w10 + data[o01 + 1] * w01 + data[o11 + 1] * w11;
                    double r = data[o00 + 2] * w00 + data[o10 + 2] * w10 + data[o01 + 2] * w01 + data[o11 + 2] * w11;
                    int q = j * tw + i;
                    tr[q] = r; tg[q] = g; tb[q] = b;
                }
            }
        }

        // normalised cross-correlation (per-channel mean removed) over masked icon pixels, best small shift
        static double BestShift(byte[] icon, int iw, int ih, double[] br, double[] bg, double[] bb, bool[] mask, int rng, int step = 1) {
            double best = -2.0;
            for (int dy = -rng; dy <= rng; dy++) {
                for (int dx = -rng; dx <= rng; dx++) {
                    int ys0 = Math.Max(0, dy), ys1 = Math.Min(ih, ih + dy);
                    int xs0 = Math.Max(0, dx), xs1 = Math.Min(iw, iw + dx);
                    double ar = 0, ag = 0, ab = 0, brr = 0, bgg = 0, bbb = 0;
                    double aar = 0, aag = 0, aab = 0, bbr = 0, bbg = 0, bbb2 = 0, abr = 0, abg = 0, abb = 0;
                    int n = 0;
                    for (int y = ys0; y < ys1; y++) {
                        int iy = y - dy;
                        for (int x = xs0 + (step == 2 ? (y & 1) : 0); x < xs1; x += step) {
                            int mi = y * iw + x;
                            if (!mask[mi]) continue;
                            int ix = x - dx;
                            int ii = (iy * iw + ix) * 4;
                            if (icon[ii + 3] == 0) continue;
                            double ra = icon[ii], ga = icon[ii + 1], ba = icon[ii + 2];
                            double rb = br[mi], gb = bg[mi], blb = bb[mi];
                            ar += ra; ag += ga; ab += ba;
                            brr += rb; bgg += gb; bbb += blb;
                            aar += ra * ra; aag += ga * ga; aab += ba * ba;
                            bbr += rb * rb; bbg += gb * gb; bbb2 += blb * blb;
                            abr += ra * rb; abg += ga * gb; abb += ba * blb;
                            n++;
                        }
                    }
                    if (n * step < 40) continue;
                    double num = (abr - ar * brr / n) + (abg - ag * bgg / n) + (abb - ab * bbb / n);
                    double da = (aar - ar * ar / n) + (aag - ag * ag / n) + (aab - ab * ab / n);
                    double db = (bbr - brr * brr / n) + (bbg - bgg * bgg / n) + (bbb2 - bbb * bbb / n);
                    double d = Math.Sqrt(da * db);
                    if (d < 1e-9) continue;
                    double v = num / d;
                    if (v > best) best = v;
                }
            }
            return best;
        }

        static string MatchOne(byte[] data, int stride, int w, int h, double gx, double gy, double cw, double ch, int c0, int r0, int c1, int r1) {
            int cols = c1 - c0 + 1, rows = r1 - r0 + 1;
            int bx0 = (int)Math.Round(gx + c0 * cw), by0 = (int)Math.Round(gy + r0 * ch);
            int bx1 = (int)Math.Round(gx + (c1 + 1) * cw), by1 = (int)Math.Round(gy + (r1 + 1) * ch);
            if (bx0 < 0) bx0 = 0; if (by0 < 0) by0 = 0; if (bx1 > w) bx1 = w; if (by1 > h) by1 = h;
            int W = bx1 - bx0, H = by1 - by0;
            if (W < 20 || H < 20) return "";
            int tw1 = (int)Math.Round(cols * 24.0), th1 = (int)Math.Round(rows * 24.0);
            double[] b1r = new double[tw1 * th1], b1g = new double[tw1 * th1], b1b = new double[tw1 * th1];
            MakeThumb(data, stride, bx0, by0, W, H, tw1, th1, b1r, b1g, b1b);
            bool[] m1 = BuildMask(tw1, th1);
            List<Scored> sc = new List<Scored>();
            foreach (IconEntry e in icons) {
                if (e.Cols != cols || e.Rows != rows) continue;
                Scored s = new Scored(); s.E = e;
                s.V = BestShift(e.Coarse, e.CW, e.CH, b1r, b1g, b1b, m1, 2);
                sc.Add(s);
            }
            if (sc.Count == 0) return "";
            sc.Sort(delegate(Scored a, Scored b2) { return b2.V.CompareTo(a.V); });
            int topN = Math.Min(8, sc.Count);
            int tw2 = cols * 47, th2 = rows * 47;
            double[] b2r = new double[tw2 * th2], b2g = new double[tw2 * th2], b2b = new double[tw2 * th2];
            MakeThumb(data, stride, bx0, by0, W, H, tw2, th2, b2r, b2g, b2b);
            bool[] m2 = BuildMask(tw2, th2);
            List<Scored> fine = new List<Scored>();
            for (int k = 0; k < topN; k++) {
                Scored s = new Scored(); s.E = sc[k].E;
                s.V = BestShift(s.E.Fine, s.E.FW, s.E.FH, b2r, b2g, b2b, m2, 3);
                fine.Add(s);
            }
            fine.Sort(delegate(Scored a, Scored b2) { return b2.V.CompareTo(a.V); });
            StringBuilder sb = new StringBuilder();
            sb.Append(c0).Append(',').Append(r0).Append(',').Append(c1).Append(',').Append(r1).Append(',');
            sb.Append(fine[0].E.Name).Append(',').Append(fine[0].V.ToString("F4", System.Globalization.CultureInfo.InvariantCulture));
            if (fine.Count > 1) sb.Append(',').Append(fine[1].E.Name).Append(',').Append(fine[1].V.ToString("F4", System.Globalization.CultureInfo.InvariantCulture));
            return sb.ToString();
        }

        // Full grid scan: occupancy string (cols*rows chars '0'/'1') -> greedily anchors an item at the
        // top-left-most uncovered occupied cell and picks the best footprint/icon (coarse RGB -> top8 -> fine RGB).
        // The economy feed uses identical art for these tiers. The game separately
        // draws II or III in the corner excluded from the icon correlation mask.
        static string OrbBase(string name) {
            string key = name.ToLowerInvariant();
            if (key.StartsWith("greater ") || key.StartsWith("perfect ")) key = key.Substring(8);
            switch (key) {
                case "exalted orb": case "chaos orb": case "regal orb":
                case "orb of transmutation": case "orb of augmentation": return key;
                default: return null;
            }
        }

        static string ResolveOrb(string name, byte[] data, int stride, int x, int y, int w, int h) {
            string basis = OrbBase(name);
            if (basis == null) return name;
            int bars = 0, last = -w;
            bool inside = false;
            for (int u = (int)(w*.63); u < w*.96; u++) {
                int run = 0, longest = 0;
                for (int v = (int)(h*.61); v < h*.91; v++) {
                    int pos = (y+v)*stride + (x+u)*3;
                    int b=data[pos], g=data[pos+1], r=data[pos+2];
                    int low = Math.Min(r,Math.Min(g,b));
                    if (low >= 135 && Math.Max(r,Math.Max(g,b))-low <= 42) run++;
                    else run = 0;
                    longest = Math.Max(longest,run);
                }
                bool bright = longest >= Math.Max(4,(int)Math.Round(h*.135));
                if (bright && !inside) {
                    if (bars > 0 && (u-last < w*.045 || u-last > w*.13)) return basis;
                    bars++;
                    last = u;
                }
                inside = bright;
            }
            return (bars == 3 ? "perfect " : bars == 2 ? "greater " : "") + basis;
        }

        // A footprint depends on every pixel inside it, including tier marks.
        // Keep just the previous grid. Re-evaluate occupancy and greedy coverage
        // on every pass so cached candidates cannot hide a new anchor.
        class GridCache {
            public int Cols, Rows, Width, Height;
            public double X, Y, CW, CH;
            public byte[][] Pixels;
            public Dictionary<int, Scored[]> Scores = new Dictionary<int, Scored[]>();
            public bool[] Changed;
            public bool Dirty(int c, int r, int cols, int rows) {
                for (int y=r; y<r+rows; y++) for (int x=c; x<c+cols; x++)
                    if (Changed[y*Cols+x]) return true;
                return false;
            }
            public void Compare(byte[] data, int stride, GridCache old) {
                Pixels = new byte[Cols*Rows][];
                Changed = new bool[Pixels.Length];
                for (int i=0; i<Pixels.Length; i++) {
                    int c=i%Cols, r=i/Cols;
                    int left=Math.Max(0,(int)Math.Round(X+c*CW)), right=Math.Min(Width,(int)Math.Round(X+(c+1)*CW));
                    int top=Math.Max(0,(int)Math.Round(Y+r*CH)), bottom=Math.Min(Height,(int)Math.Round(Y+(r+1)*CH));
                    if (right<=left || bottom<=top) { Changed[i]=true; continue; }
                    int rowBytes=(right-left)*3;
                    byte[] cell=old==null ? new byte[rowBytes*(bottom-top)] : old.Pixels[i];
                    Pixels[i]=cell;
                    Changed[i]=old==null;
                    for (int y=top; y<bottom; y++) {
                        int src=y*stride+left*3, dst=(y-top)*rowBytes;
                        if (!Changed[i]) {
                            for (int k=0;k<rowBytes;k++) if (cell[dst+k]!=data[src+k]) { Changed[i]=true; break; }
                        }
                        if (Changed[i]) Buffer.BlockCopy(data,src,cell,dst,rowBytes);
                    }
                }
            }
        }
        static GridCache previousGrid;
        public static int ReusedBlocks, MatchedBlocks;
        public static string ScanGrid(IntPtr scan0, int stride, int w, int h, double gx, double gy, double cw, double ch, int cols, int rows, string occStr) {
            return ScanGrid(scan0,stride,w,h,gx,gy,cw,ch,cols,rows,occStr,false);
        }
        public static string ScanGrid(IntPtr scan0, int stride, int w, int h, double gx, double gy, double cw, double ch, int cols, int rows, string occStr, bool incremental) {
            return ScanGridData(RitGrid.ReadFrame(scan0,stride*h),stride,w,h,gx,gy,cw,ch,cols,rows,occStr,incremental);
        }
        public static System.Threading.Tasks.Task<string> ScanGridAsync(IntPtr scan0, int stride, int w, int h, double gx, double gy, double cw, double ch, int cols, int rows, string occStr, bool incremental, string library) {
            // The watcher unlocks and disposes the shared capture immediately.
            byte[] data = new byte[stride*h];
            Marshal.Copy(scan0,data,0,data.Length);
            return System.Threading.Tasks.Task.Factory.StartNew<string>(delegate {
                if (icons.Count==0 && Load(library)==0) throw new InvalidOperationException(lastErr);
                return ScanGridData(data,stride,w,h,gx,gy,cw,ch,cols,rows,occStr,incremental);
            }, System.Threading.CancellationToken.None, System.Threading.Tasks.TaskCreationOptions.None,
               System.Threading.Tasks.TaskScheduler.Default);
        }
        static string ScanGridData(byte[] data, int stride, int w, int h, double gx, double gy, double cw, double ch, int cols, int rows, string occStr, bool incremental) {
            StringBuilder sb = new StringBuilder();
            if (icons.Count == 0 || string.IsNullOrEmpty(occStr) || cols <= 0 || rows <= 0) return sb.ToString();
            if (occStr.Length < cols * rows) return sb.ToString();
            GridCache old = incremental ? previousGrid : null;
            previousGrid = null;
            ReusedBlocks = MatchedBlocks = 0;
            if (old!=null && (old.Width!=w || old.Height!=h || old.X!=gx || old.Y!=gy ||
                old.CW!=cw || old.CH!=ch || old.Cols!=cols || old.Rows!=rows)) old=null;
            GridCache grid=new GridCache { Width=w, Height=h, X=gx,Y=gy,CW=cw,CH=ch,Cols=cols,Rows=rows };
            grid.Compare(data,stride,old);
            var candidates = RitualPool();
            // Keep candidate order deterministic and leave CPU capacity for the game.
            var workers = new System.Threading.Tasks.ParallelOptions {
                MaxDegreeOfParallelism = Math.Max(1, Math.Min(4, Environment.ProcessorCount / 2))
            };
            bool[] occ = new bool[cols * rows];
            bool[] cov = new bool[cols * rows];
            for (int i = 0; i < cols * rows; i++) occ[i] = (occStr[i] == '1');
            // A narrow weapon leaves some cells showing only the dark blue or
            // red item background. Luminance alone reads these as empty.
            for (int i = 0; i < occ.Length; i++) {
                if (occ[i]) continue;
                int tinted = 0;
                for (int v=2; v<=6; v++) for (int u=2; u<=6; u++) {
                    int x=(int)(gx+(i%cols+u/8.0)*cw), y=(int)(gy+(i/cols+v/8.0)*ch);
                    if (x<0 || y<0 || x>=w || y>=h) continue;
                    int pos=y*stride+x*3;
                    int b=data[pos], g=data[pos+1], r=data[pos+2];
                    if (g < 16 && Math.Max(b,r) >= 20 && Math.Abs(b-r) >= 15) tinted++;
                }
                occ[i] = tinted >= 16;
            }
            for (int guard = 0; guard < 400; guard++) {
                int ac = -1, ar = -1;
                for (int i = 0; i < cols * rows; i++) { if (occ[i] && !cov[i]) { ac = i % cols; ar = i / cols; break; } }
                if (ac < 0) break;
                int maxW = Math.Min(cols - ac, 8), maxH = Math.Min(rows - ar, 8);
                Scored best = null; Scored second = null; int bw = 0, bh = 0;
                for (int hh = 1; hh <= maxH; hh++) {
                    for (int ww = 1; ww <= maxW; ww++) {
                        bool ok = true;
                        for (int rr = ar; rr < ar + hh && ok; rr++) {
                            for (int cc = ac; cc < ac + ww; cc++) { int ci = rr * cols + cc; if (!occ[ci] || cov[ci]) { ok = false; break; } }
                        }
                        if (!ok) continue;
                        bool any = false;
                        foreach (IconEntry e in candidates) { if (e.Cols == ww && e.Rows == hh) { any = true; break; } }
                        if (!any) continue;
                        int bx0 = (int)Math.Round(gx + ac * cw), by0 = (int)Math.Round(gy + ar * ch);
                        int bx1 = (int)Math.Round(gx + (ac + ww) * cw), by1 = (int)Math.Round(gy + (ar + hh) * ch);
                        if (bx0 < 0) bx0 = 0; if (by0 < 0) by0 = 0; if (bx1 > w) bx1 = w; if (by1 > h) by1 = h;
                        int W = bx1 - bx0, H = by1 - by0;
                        if (W < 12 || H < 12) continue;
                        int key=((ar*cols+ac)*8+hh-1)*8+ww-1;
                        Scored[] cached;
                        if (old!=null && !grid.Dirty(ac,ar,ww,hh) && old.Scores.TryGetValue(key,out cached)) {
                            grid.Scores[key]=cached;
                            ReusedBlocks++;
                            if (best==null || cached[0].V>best.V) {
                                best=cached[0]; second=cached[1]; bw=ww; bh=hh;
                            }
                            continue;
                        }
                        MatchedBlocks++;
                        int tw1 = (int)Math.Round(ww * 24.0), th1 = (int)Math.Round(hh * 24.0);
                        double[] b1r = new double[tw1 * th1], b1g = new double[tw1 * th1], b1b = new double[tw1 * th1];
                        MakeThumb(data, stride, bx0, by0, W, H, tw1, th1, b1r, b1g, b1b);
                        bool[] m1 = BuildMask(tw1, th1);
                        List<Scored> sc = new List<Scored>();
                        foreach (IconEntry e in candidates) {
                            if (e.Cols != ww || e.Rows != hh) continue;
                            Scored s = new Scored(); s.E = e;
                            sc.Add(s);
                        }
                        if (sc.Count == 0) continue;
                        System.Threading.Tasks.Parallel.For(0, sc.Count, workers, delegate(int k) {
                            IconEntry entry = sc[k].E;
                            // Checkerboard sampling only for shortlisting. Score finalists at full resolution.
                            sc[k].V = BestShift(entry.Coarse, entry.CW, entry.CH, b1r, b1g, b1b, m1, 2, 2);
                        });
                        sc.Sort(delegate(Scored a, Scored b2) { return b2.V.CompareTo(a.V); });
                        int topN = Math.Min(8, sc.Count);
                        int tw2 = ww * 47, th2 = hh * 47;
                        double[] b2r = new double[tw2 * th2], b2g = new double[tw2 * th2], b2b = new double[tw2 * th2];
                        MakeThumb(data, stride, bx0, by0, W, H, tw2, th2, b2r, b2g, b2b);
                        bool[] m2 = BuildMask(tw2, th2);
                        if (ww == 2 && hh == 4) {
                            // Ignore black price boxes and luminous text in screen-copy captures.
                            for (int y=0; y<th2; y++) for (int half=0; half<2; half++) {
                                int start=y*tw2+half*47, black=0;
                                for (int z=start; z<start+47; z++)
                                    if (b2r[z]+b2g[z]+b2b[z]<10) black++;
                                if (black >= 20) Array.Clear(m2,start,47);
                            }
                        }
                        List<Scored> fine = new List<Scored>();
                        for (int k = 0; k < topN; k++) {
                            Scored s = new Scored(); s.E = sc[k].E;
                            fine.Add(s);
                        }
                        System.Threading.Tasks.Parallel.For(0, fine.Count, workers, delegate(int k) {
                            IconEntry entry = fine[k].E;
                            fine[k].V = BestShift(entry.Fine, entry.FW, entry.FH, b2r, b2g, b2b, m2, 3);
                        });
                        fine.Sort(delegate(Scored a, Scored b2) { return b2.V.CompareTo(a.V); });
                        grid.Scores[key]=new Scored[] {fine[0], fine.Count>1 ? fine[1] : null};
                        if (best == null || fine[0].V > best.V) {
                            best = fine[0]; second = fine.Count > 1 ? fine[1] : null; bw = ww; bh = hh;
                        }
                    }
                }
                if (best == null) { cov[ar * cols + ac] = true; continue; }
                // Keep a rejected match available for manual tooltip learning,
                // but never let it consume the next item's anchor.
                if (best.V < 0.50) { bw = 1; bh = 1; }
                for (int rr = ar; rr < ar + bh; rr++) for (int cc = ac; cc < ac + bw; cc++) cov[rr * cols + cc] = true;
                sb.Append(ac).Append(',').Append(ar).Append(',').Append(ac + bw - 1).Append(',').Append(ar + bh - 1).Append(',');
                string resolved = best.E.Name;
                if (bw == 1 && bh == 1 && OrbBase(resolved) != null) {
                    int x = (int)Math.Round(gx + ac*cw), y = (int)Math.Round(gy + ar*ch);
                    int width = (int)Math.Round(cw), height = (int)Math.Round(ch);
                    if (x >= 0 && y >= 0 && x+width <= w && y+height <= h)
                        resolved = ResolveOrb(resolved, data, stride, x, y, width, height);
                }
                sb.Append(resolved).Append(',').Append(best.V.ToString("F4", System.Globalization.CultureInfo.InvariantCulture));
                if (second != null) sb.Append(',').Append(second.E.Name).Append(',').Append(second.V.ToString("F4", System.Globalization.CultureInfo.InvariantCulture));
                sb.Append('\n');
            }
            previousGrid=grid;
            return sb.ToString();
        }

        // blocks: "c0,r0,c1,r1;..." -> one line per block "c0,r0,c1,r1,name,score,secondName,secondScore"
        public static string MatchBlocks(IntPtr scan0, int stride, int w, int h, double gx, double gy, double cw, double ch, string blocks) {
            StringBuilder sb = new StringBuilder();
            if (icons.Count == 0 || string.IsNullOrEmpty(blocks)) return sb.ToString();
            byte[] data = new byte[stride * h];
            Marshal.Copy(scan0, data, 0, data.Length);
            string[] parts = blocks.Split(new char[] { ';' }, StringSplitOptions.RemoveEmptyEntries);
            foreach (string part in parts) {
                string[] q = part.Split(',');
                if (q.Length < 4) continue;
                int c0, r0, c1, r1;
                if (!int.TryParse(q[0], out c0) || !int.TryParse(q[1], out r0) || !int.TryParse(q[2], out c1) || !int.TryParse(q[3], out r1)) continue;
                string line = MatchOne(data, stride, w, h, gx, gy, cw, ch, c0, r0, c1, r1);
                if (line.Length > 0) sb.Append(line).Append('\n');
            }
            return sb.ToString();
        }
    }
  public static class Kb {
    public delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] static extern int GetMessage(out MSG msg, IntPtr hWnd, uint min, uint max);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
    [StructLayout(LayoutKind.Sequential)] public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int ptX; public int ptY; }
    [StructLayout(LayoutKind.Sequential)] public struct KBD { public uint vk; public uint scan; public uint flags; public uint time; public IntPtr extra; }
    static bool[] down = new bool[256];
    static IntPtr hook = IntPtr.Zero;
    static int err = 0;
    static int started = 0;
    static string lmsg = "";
    static LowLevelKeyboardProc proc = Callback;
    static IntPtr Callback(int nCode, IntPtr wParam, IntPtr lParam) {
      try {
        if (nCode >= 0) {
          KBD ks = (KBD)Marshal.PtrToStructure(lParam, typeof(KBD));
          int vk = (int)ks.vk;
          if (vk >= 0 && vk < 256) {
            int msg = (int)wParam;
            if (msg == 0x100 || msg == 0x104) down[vk] = true;
            else if (msg == 0x101 || msg == 0x105) down[vk] = false;
          }
        }
      } catch { }
      return CallNextHookEx(hook, nCode, wParam, lParam);
    }
    public static bool Install() {
      try {
        System.Threading.Thread th = new System.Threading.Thread(() => {
          started = 1;
          try {
            hook = SetWindowsHookEx(13, proc, GetModuleHandle(null), 0);
            if (hook == IntPtr.Zero) { err = Marshal.GetLastWin32Error(); lmsg = "SetWindowsHookEx failed"; return; }
            MSG m;
            while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { }
          } catch (Exception ex) { lmsg = ex.ToString(); }
        });
        th.IsBackground = true;
        th.Start();
        for (int i = 0; i < 60 && hook == IntPtr.Zero; i++) System.Threading.Thread.Sleep(20);
        return hook != IntPtr.Zero;
      } catch { return false; }
    }
    public static bool Down(int vk) { return (vk >= 0 && vk < 256) && down[vk]; }
    public static int LastError() { return err; }
    public static string LastMsg() { return started + "|" + lmsg; }
  }
}
"@

$C_BG = [System.Drawing.Color]::FromArgb(15, 16, 21)
$C_PANEL = [System.Drawing.Color]::FromArgb(23, 25, 32)
$C_FIELD = [System.Drawing.Color]::FromArgb(31, 34, 44)
$C_FG = [System.Drawing.Color]::FromArgb(233, 235, 240)
$C_DIM = [System.Drawing.Color]::FromArgb(135, 140, 155)
$C_UP = [System.Drawing.Color]::FromArgb(110, 214, 120)
$C_DOWN = [System.Drawing.Color]::FromArgb(232, 112, 112)
$C_WARN = [System.Drawing.Color]::FromArgb(240, 168, 72)
$C_BORDER = [System.Drawing.Color]::FromArgb(58, 63, 82)
$C_HEADER = [System.Drawing.Color]::FromArgb(20, 22, 29)
$C_ACCENT = [System.Drawing.Color]::FromArgb(232, 190, 104)
$C_HOVER = [System.Drawing.Color]::FromArgb(47, 52, 69)
$C_PRESS = [System.Drawing.Color]::FromArgb(68, 75, 100)

# ---------- state ----------
$script:db = @{}
$script:nameIndex = $null
$script:chaosPerDiv = 21.4
$script:dbTime = ""
$script:watchBmp = $null
$script:watchKey = ""

# auto pot
$script:apLifeTh = 65; $script:apManaTh = 50; $script:apInterval = 100; $script:apPressMs = 1200
$script:apLifeKey = "1"; $script:apManaKey = "2"; $script:apUseLife = $true; $script:apUseMana = $true
$script:apArmed = $true
$script:apHandle = [IntPtr]::Zero; $script:apPid = 0; $script:apBase = [long]0; $script:apName = ""
$script:apBusyLife = [long]0; $script:apBusyMana = [long]0; $script:apLastAct = [long]0; $script:apConsecFail = 0
$script:apNextAttach = [long]0
$script:apClock = [System.Diagnostics.Stopwatch]::StartNew()

# economy
$script:ecoRows = @(); $script:ecoLastOk = $null; $script:ecoChaosPerDiv = 0.0; $script:ecoExaltedPerDiv = 0.0
$script:ecoPriceMode = $PriceMode; $script:ecoCategory = "Currency"; $script:ecoRefreshSeconds = [Math]::Max(30, $RefreshSeconds)
$script:ecoSortField = "Price"; $script:ecoSortAsc = $false
$script:ecoFilter = ""
$script:ecoIconCache = @{}; $script:ecoIconDir = Join-Path $settingsDir "icons"
$script:ecoCatList = @("Currency", "Fragments", "Essences", "Runes", "Ritual", "Delirium", "Expedition", "Breach", "Idols")
$script:ecoApiBase = "https://poe.ninja/poe2/api/economy/exchange/current/overview?league=" + [uri]::EscapeDataString($League)
$script:ecoFillGen = 0
$script:ecoIconQueue = New-Object System.Collections.Queue

# ritual
$script:ritRect = $null; $script:ritCols = 11; $script:ritRows = 10
$script:ritPriceMode = "Chaos"; $script:ritResults = @(); $script:ritGroups = @(); $script:ritScanning = $false
$script:ritCancel = $false; $script:ritF7Held = $false
$script:ritAltarOpen = $false; $script:ritEmptyRetries = 0; $script:ritHoverScan = $false
$script:ritClosedStreak = 0
$script:ritGeo = $null
$script:ritSig = $null; $script:ritLastSig = $null
$script:ritRebase = $false
$script:ritLastSig = $null
$script:ritEnabled = $true

# expedition
$script:expRect = $null; $script:expPriceMode = "Chaos"; $script:expItems = @()
$script:expLastSig = ""; $script:expAuto = $false; $script:expScanning = $false
$script:expCancel = $false
$script:expEnabled = $true

# expedition gem price lookup via poe2 trade2 (background worker)
$script:tradePrices = @{}; $script:tradePricesStamp = [DateTime]::MinValue
$script:tradeQueue = New-Object System.Collections.ArrayList
$script:tradeWorker = $null; $script:tradeLastSpawn = [DateTime]::MinValue
$script:tradeTtlSec = 600
$script:klogLast = @{}
$script:tradeWatchTimer = $null

# tablet price checker (stash -> Tablets sub-tab)
$script:tblResults = @(); $script:tblScanning = $false; $script:tblCancel = $false; $script:tblPriceMode = "Chaos"; $script:tblOnlyRare = $true
$script:tblIdxTtlSec = 6 * 3600
$script:tblOverlay = $null; $script:tblWinRect = $null; $script:tblOverlayGeo = $null
$script:tblStatus = $null; $script:tblInfo = $null; $script:tblMode = $null; $script:tblRange = $null
$script:btnTblScan = $null; $script:btnTblClear = $null; $script:tblTimer = $null; $script:tblTickN = 0
$script:tblLoginProc = $null; $script:tblLoginTimer = $null; $script:tblLoginPort = 0
$script:tblLoginWs = $null; $script:tblLoginReqId = 0; $script:tblLoginBusy = $false
$script:tblLoginProfileDir = ''; $script:tblLoginRx = $null

# waystone price checker (stash -> Map tab waystone grid; endgame filters, ignore mods)
$script:wayResults = @(); $script:wayScanning = $false; $script:wayCancel = $false; $script:wayPriceMode = "Chaos"; $script:wayOnlyRare = $true; $script:wayEstimate = $true
$script:wayOverlay = $null; $script:wayWinRect = $null; $script:wayOverlayGeo = $null
$script:wayStatus = $null; $script:wayInfo = $null; $script:wayMode = $null; $script:wayRange = $null
$script:btnWayScan = $null; $script:btnWayClear = $null; $script:wayTimer = $null; $script:wayTickN = 0

# army (WORLD / Island Stronghold: fill all four armies with highest-power units)
$script:armyUnits = @(); $script:armyPlan = $null
$script:armyScanning = $false; $script:armyFilling = $false
$script:armyCancel = $false; $script:armyF7Held = $false; $script:armyF9Held = $false
$script:armySigThr = 0.87

# stash value scanner (currency tab)
$script:stashAuto = $true
$script:stashScanning = $false
$script:stashLastOk = ""
$script:stashLastTab = ""
$script:stashLearned = @{}
$script:stashLearnPath = Join-Path (Split-Path -Parent $settingsPath) "stash-learned.json"
$script:stashOvText = ""
$script:stashOvFont = $null
$script:stashOvFontSc = -1.0

$script:prevKeys = @{}
$script:uiReady = $false

# ---------- settings load ----------
$s = $null
try { if (Test-Path -LiteralPath $settingsPath) { $s = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { $s = $null }
$script:showMiniBar = $null -eq $s.ShowMiniBar -or [bool]$s.ShowMiniBar
$script:miniLeft = $s.MiniBarLeft
$script:miniTop = $s.MiniBarTop
$script:Language = 'en'
. (Join-Path $script:toolsDirData 'poe2-well.ps1')
$script:wellData=@{}
foreach ($line in [IO.File]::ReadLines((Join-Path $script:toolsDirData 'poe2-well-ranges.json'))) {
    if ($line -match '^"([A-Za-z_]+)":(\[.*\]),?$') {$script:wellData[$Matches[1]]=$Matches[2]}
}
$script:wellBase='Auto'
if ($s.Language -in @('zh','tw')) { $script:Language = $s.Language }
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $script:toolsDirData 'poe2-zh-ocr.ps1'))))
if ($s) {
    try {
        if ($s.AutoPot) {
            $a = $s.AutoPot
            if ($null -ne $a.LifeTh) { $script:apLifeTh = [int]$a.LifeTh }
            if ($null -ne $a.ManaTh) { $script:apManaTh = [int]$a.ManaTh }
            if ($null -ne $a.Interval) { $script:apInterval = [int]$a.Interval }
            if ($null -ne $a.PressMs) { $script:apPressMs = [int]$a.PressMs }
            if ($null -ne $a.LifeKey) { $script:apLifeKey = [string]$a.LifeKey }
            if ($null -ne $a.ManaKey) { $script:apManaKey = [string]$a.ManaKey }
            if ($null -ne $a.UseLife) { $script:apUseLife = [bool]$a.UseLife }
            if ($null -ne $a.UseMana) { $script:apUseMana = [bool]$a.UseMana }
        }
        if ($s.Economy) {
            $ec = $s.Economy
            if ($ec.PriceMode -and @("Chaos", "Exalted", "Divine") -contains [string]$ec.PriceMode) { $script:ecoPriceMode = [string]$ec.PriceMode }
            if ($ec.Category -and $script:ecoCatList -contains [string]$ec.Category) { $script:ecoCategory = [string]$ec.Category }
            if ($ec.RefreshSeconds) { $script:ecoRefreshSeconds = [Math]::Max(30, [int]$ec.RefreshSeconds) }
            if ($null -ne $ec.Filter) { $script:ecoFilter = [string]$ec.Filter }
            if ($ec.SortField -and @("Name", "Price", "Change") -contains [string]$ec.SortField) { $script:ecoSortField = [string]$ec.SortField }
            if ($null -ne $ec.SortAsc) { $script:ecoSortAsc = [bool]$ec.SortAsc }
        }
        if ($s.Ritual) {
            $r = $s.Ritual
            if ($r.PriceMode -and @("Chaos", "Divine") -contains [string]$r.PriceMode) { $script:ritPriceMode = [string]$r.PriceMode }
            if ($null -ne $r.Enabled) { $script:ritEnabled = [bool]$r.Enabled }
            if ($r.Rows) { $script:ritRows = [int]$r.Rows }
            if ($r.Cols) { $script:ritCols = [int]$r.Cols }
            if ($r.Rect -and @($r.Rect).Count -eq 4) {
                $q = @($r.Rect)
                $script:ritRect = New-Object System.Drawing.Rectangle ([int]$q[0]), ([int]$q[1]), ([int]$q[2]), ([int]$q[3])
            }
        }
        if ($s.Expedition) {
            $r = $s.Expedition
            if ($r.PriceMode -and @("Chaos", "Divine") -contains [string]$r.PriceMode) { $script:expPriceMode = [string]$r.PriceMode }
            if ($null -ne $r.Enabled) { $script:expEnabled = [bool]$r.Enabled }
            if ($null -ne $r.Auto) { $script:expAuto = [bool]$r.Auto }
            if ($r.Rect -and @($r.Rect).Count -eq 4) {
                $q = @($r.Rect)
                $script:expRect = New-Object System.Drawing.Rectangle ([int]$q[0]), ([int]$q[1]), ([int]$q[2]), ([int]$q[3])
            }
        }
        if ($s.Stash) {
            $st = $s.Stash
            if ($null -ne $st.Auto) { $script:stashAuto = [bool]$st.Auto }
        }
        if ($s.Tablet) {
            $tb = $s.Tablet
            if ($tb.PriceMode -and @("Chaos", "Divine") -contains [string]$tb.PriceMode) { $script:tblPriceMode = [string]$tb.PriceMode }
            if ($null -ne $tb.OnlyRare) { $script:tblOnlyRare = [bool]$tb.OnlyRare }
        }
        if ($s.Waystone) {
            $wb = $s.Waystone
            if ($wb.PriceMode -and @("Chaos", "Divine") -contains [string]$wb.PriceMode) { $script:wayPriceMode = [string]$wb.PriceMode }
            if ($null -ne $wb.Estimate) { $script:wayEstimate = [bool]$wb.Estimate }
            if ($null -ne $wb.OnlyRare) { $script:wayOnlyRare = [bool]$wb.OnlyRare }
        }
    } catch { }
}

# stash learned names (hover-identified items, keyed by tab|icon signature)
try {
    if (Test-Path -LiteralPath $script:stashLearnPath) {
        $lj = Get-Content -LiteralPath $script:stashLearnPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($pp in $lj.PSObject.Properties) { $script:stashLearned[$pp.Name] = [string]$pp.Value }
    }
} catch { }

# ---------- helper functions ----------
function Clamp-Int([int]$v, [int]$lo, [int]$hi, [int]$def) {
    if ($v -lt $lo -or $v -gt $hi) { return $def }
    return $v
}

function New-UiLabel([System.Windows.Forms.Control]$parent, [string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $color) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.SetBounds($x, $y, $w, $h)
    $l.ForeColor = $color
    $l.BackColor = [System.Drawing.Color]::Transparent
    $parent.Controls.Add($l)
    return $l
}

function New-UiButton([System.Windows.Forms.Control]$parent, [string]$text, [int]$x, [int]$y, [int]$w, [int]$h) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.SetBounds($x, $y, $w, $h)
    $b.FlatStyle = "Flat"
    $b.BackColor = $C_FIELD
    $b.ForeColor = $C_FG
    $b.FlatAppearance.BorderColor = $C_BORDER
    $b.FlatAppearance.BorderSize = 1
    $parent.Controls.Add($b)
    return $b
}

function New-UiBar([System.Windows.Forms.Control]$parent, [int]$x, [int]$y, [int]$w, [int]$h, [System.Drawing.Color]$color) {
    $bar = New-Object System.Windows.Forms.Panel
    $bar.SetBounds($x, $y, $w, $h)
    $bar.BackColor = [System.Drawing.Color]::FromArgb(12, 12, 16)
    $bar.Tag = @{ Value = 0.0; Color = $color; BG = [System.Drawing.Color]::FromArgb(12, 12, 16); Border = [System.Drawing.Color]::FromArgb(70, 70, 80) }
    $bar.Add_Paint({
        param($sender, $e)
        $t = $sender.Tag
        $g = $e.Graphics
        $w = $sender.Width; $h = $sender.Height
        $bg = New-Object System.Drawing.SolidBrush $t.BG
        $g.FillRectangle($bg, 0, 0, $w, $h)
        $bg.Dispose()
        $v = [double]$t.Value
        if ($v -lt 0) { $v = 0.0 }
        if ($v -gt 1) { $v = 1.0 }
        if ($v -gt 0) {
            $fw = [int][Math]::Round(($w - 4) * $v)
            if ($fw -lt 1) { $fw = 1 }
            $br = New-Object System.Drawing.SolidBrush $t.Color
            $g.FillRectangle($br, 2, 2, $fw, $h - 4)
            $br.Dispose()
        }
        $pen = New-Object System.Drawing.Pen $t.Border
        $g.DrawRectangle($pen, 0, 0, $w - 1, $h - 1)
        $pen.Dispose()
    })
    $parent.Controls.Add($bar)
    return $bar
}

function Set-UiBar($bar, [double]$frac) {
    if (-not $bar -or -not $bar.Tag) { return }
    $f = $frac
    if ($f -lt 0) { $f = 0.0 }
    if ($f -gt 1) { $f = 1.0 }
    if ([Math]::Abs($f - [double]$bar.Tag.Value) -lt 0.002) { return }
    $bar.Tag.Value = $f
    $bar.Invalidate()
}

function Set-PoeUiTheme([System.Windows.Forms.Control]$c) {
    foreach ($ctl in @($c.Controls)) {
        try {
            if ($ctl -is [System.Windows.Forms.Button]) {
                $ctl.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
                $ctl.FlatAppearance.BorderSize = 1
                $ctl.FlatAppearance.BorderColor = $C_BORDER
                $ctl.FlatAppearance.MouseOverBackColor = $C_HOVER
                $ctl.FlatAppearance.MouseDownBackColor = $C_PRESS
                $ctl.BackColor = $C_FIELD
                $ctl.ForeColor = $C_FG
                $ctl.Cursor = [System.Windows.Forms.Cursors]::Hand
            } elseif ($ctl -is [System.Windows.Forms.TextBox]) {
                if ($ctl.BorderStyle -ne [System.Windows.Forms.BorderStyle]::None) {
                    $ctl.BackColor = $C_FIELD; $ctl.ForeColor = $C_FG; $ctl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
                }
            } elseif ($ctl -is [System.Windows.Forms.NumericUpDown]) {
                $ctl.BackColor = $C_FIELD; $ctl.ForeColor = $C_FG; $ctl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
            } elseif ($ctl -is [System.Windows.Forms.ComboBox]) {
                $ctl.BackColor = $C_FIELD; $ctl.ForeColor = $C_FG
                if ($ctl.DropDownStyle -eq [System.Windows.Forms.ComboBoxStyle]::DropDownList) { $ctl.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat }
            } elseif ($ctl -is [System.Windows.Forms.CheckBox]) {
                $ctl.ForeColor = $C_FG
                $ctl.BackColor = [System.Drawing.Color]::Transparent
            } elseif ($ctl -is [System.Windows.Forms.GroupBox]) {
                $ctl.ForeColor = $C_ACCENT
            } elseif ($ctl -is [System.Windows.Forms.Label]) {
                if ($ctl.Parent -is [System.Windows.Forms.Form] -or $ctl.Parent -is [System.Windows.Forms.TabPage] -or $ctl.Parent -is [System.Windows.Forms.GroupBox] -or $ctl.Parent -is [System.Windows.Forms.Panel]) {
                    # keep transient label text colours set by their pages
                }
            }
        } catch { }
        if ($ctl.HasChildren) { Set-PoeUiTheme $ctl }
    }
}

function Get-Vk([string]$key) {
    if (-not $key) { return 0 }
    $k = $key.Trim()
    if ($k.Length -eq 1) {
        $c = [int][char]$k.ToUpperInvariant()
        if (($c -ge 65 -and $c -le 90) -or ($c -ge 48 -and $c -le 57)) { return $c }
        if ($k -eq ' ') { return 0x20 }
    }
    try { return [int][System.Enum]::Parse([System.Windows.Forms.Keys], $k, $true) } catch { }
    return 0
}

function Get-ValidFormPos {
    $l = [int]$script:form.Left; $t = [int]$script:form.Top
    if ($script:form.Visible -and $l -gt -10000 -and $t -gt -10000) { return @($l, $t) }
    $pl = $script:formPosLeft; $pt = $script:formPosTop
    if ($null -ne $pl -and $null -ne $pt -and [int]$pl -gt -10000 -and [int]$pt -gt -10000) { return @([int]$pl, [int]$pt) }
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    return @([int]($wa.Right - $script:form.Width - 20), [int]($wa.Top + 40))
}
function Save-ToolkitSettings {
    try {
        $pos = Get-ValidFormPos
        $o = [ordered]@{
            Left = [int]$pos[0]; Top = [int]$pos[1]; Tab = $(if ($script:tabs.SelectedTab -eq $pageSettings) { 8 } elseif ($script:tabs.SelectedTab -eq $pageWell) { 9 } else { $script:tabs.SelectedIndex })
            ShowMiniBar = $script:showMiniBar
            MiniBarLeft = $script:miniLeft
            MiniBarTop = $script:miniTop
            WellBase = $script:wellBase
            Language = $script:Language
            AutoPot = @{
                LifeTh = [int]$script:numLifeTh.Value; ManaTh = [int]$script:numManaTh.Value
                Interval = [int]$script:numInterval.Value; PressMs = [int]$script:numPress.Value
                LifeKey = [string]$script:txtLifeKey.Text; ManaKey = [string]$script:txtManaKey.Text
                UseLife = [bool]$script:chkLife.Checked; UseMana = [bool]$script:chkMana.Checked
            }
            Economy = @{ PriceMode = $script:ecoPriceMode; Category = $script:ecoCategory; RefreshSeconds = $script:ecoRefreshSeconds; Filter = $script:ecoFilter; SortField = $script:ecoSortField; SortAsc = [bool]$script:ecoSortAsc }
            Ritual = @{
                PriceMode = $script:ritPriceMode; Rows = $script:ritRows; Cols = $script:ritCols
                Enabled = [bool]$script:ritEnabled
                Rect = if ($script:ritRect) { @($script:ritRect.X, $script:ritRect.Y, $script:ritRect.Width, $script:ritRect.Height) } else { $null }
            }
            Expedition = @{
                PriceMode = $script:expPriceMode
                Enabled = [bool]$script:expEnabled; Auto = [bool]$script:expAuto
                Rect = if ($script:expRect) { @($script:expRect.X, $script:expRect.Y, $script:expRect.Width, $script:expRect.Height) } else { $null }
            }
            Stash = @{ Auto = [bool]$script:stashAuto }
            Tablet = @{ PriceMode = [string]$script:tblPriceMode; OnlyRare = [bool]$script:tblOnlyRare }
            Waystone = @{ PriceMode = [string]$script:wayPriceMode; OnlyRare = [bool]$script:wayOnlyRare; Estimate = $script:wayEstimate }
        }
        $sf0 = if ($script:settingsFileData) { [string]$script:settingsFileData } else { $settingsPath }
        $json = $o | ConvertTo-Json -Depth 6
        $tmp = $sf0 + '.tmp'
        [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        try { Move-Item -LiteralPath $tmp -Destination $sf0 -Force }
        catch {
            [System.IO.File]::Copy($tmp, $sf0, $true)
            try { [System.IO.File]::Delete($tmp) } catch { }
        }
    } catch { try { Write-KitLog ('Save-ToolkitSettings error: ' + $_.Exception.Message) 'settings' 20 } catch { } }
}

# ---------- trade2 login session (POESESSID, DPAPI protected) ----------
function Set-TradeLoginSession([string]$sid) {
    $v = ([string]$sid).Trim()
    if ($v -notmatch '^[A-Za-z0-9]{8,64}$') { return $false }
    try {
        try { Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue } catch { }
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($v)
        $enc = [System.Security.Cryptography.ProtectedData]::Protect($bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        [System.IO.File]::WriteAllText($script:tblSessFileData, [Convert]::ToBase64String($enc), (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch { return $false }
}
function Clear-TradeLoginSession {
    try { if (Test-Path -LiteralPath $script:tblSessFileData) { Remove-Item -LiteralPath $script:tblSessFileData -Force } } catch { }
}
function Test-TradeLoginSession {
    try { return (Test-Path -LiteralPath $script:tblSessFileData) } catch { return $false }
}
function Set-LoginFeedback([string]$msg, $color) {
    $script:loginFeedback.Text = $msg
    $script:loginFeedback.ForeColor = $color
}

function Update-TabletLoginUi {
    try {
        if (-not $script:tblLoginStatus) { return }
        if (Test-TradeLoginSession) {
            $script:tblLoginStatus.Text = '已登录'
            $script:tblLoginStatus.ForeColor = $C_UP
        } else {
            $script:tblLoginStatus.Text = '未登录'
            $script:tblLoginStatus.ForeColor = $C_DIM
        }
    } catch { }
}


# ---------- debug log export ----------
function Protect-ToolkitLog([string]$text) {
    $text=$text -replace '(?im)^.*\b(?:authorization|cookie|set-cookie)\s*[:=].*$', '[redacted header]'
    $text=$text -replace '(?i)("?[\w-]*(?:poesessid|token|password|secret|cookie|authorization)"?\s*[:=]\s*)("[^"]*"|[^&\s,;]+)', '$1"[redacted]"'
    if ($env:USERPROFILE) {$text=$text -replace [regex]::Escape($env:USERPROFILE),'%USERPROFILE%'}
    return $text
}
function Export-ToolkitDebugLog([string]$destFile) {
    $sb = New-Object System.Text.StringBuilder
    $add = { param($t) [void]$sb.AppendLine([string]$t) }
    & $add '================ PoE2 Toolkit debug log ================'
    & $add "English UI=$script:englishUI Game language=$script:Language Page=$($script:tabs.SelectedTab.Text)"
    & $add "Last capture=$script:lastCaptureInfo"
    foreach ($screen in [Windows.Forms.Screen]::AllScreens) { & $add "Display $($screen.Bounds) usable $($screen.WorkingArea)" }
    & $add ('Exported: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
    & $add ("App: PoE2 Toolkit v" + $script:toolkitVersion)
    try { & $add ('Exe: ' + [string]([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)) } catch { }
    try { & $add ('Script root: ' + [string]$root) } catch { }
    try { & $add ('PSVersion: ' + [string]$PSVersionTable.PSVersion + ' | OS: ' + [string][System.Environment]::OSVersion.VersionString) } catch { }
    try { & $add ('Admin: ' + [string]([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) } catch { }
    try { & $add ('Form: ' + [string]$script:form.Left + ',' + [string]$script:form.Top + ' size=' + [string]$script:form.Width + 'x' + [string]$script:form.Height + ' tab=' + [string]$script:tabs.SelectedIndex) } catch { }
    try {
        foreach ($sc in @([System.Windows.Forms.Screen]::AllScreens)) {
            & $add ('Screen: ' + [string]$sc.DeviceName + ' bounds=' + [string]$sc.Bounds.Left + ',' + [string]$sc.Bounds.Top + ' ' + [string]$sc.Bounds.Width + 'x' + [string]$sc.Bounds.Height + ' primary=' + [string]$sc.Primary)
        }
    } catch { }
    try {
        foreach ($pn in @('PathOfExileSteam', 'PathOfExile', 'PathOfExile_x64', 'PathOfExile2', 'PathOfExile_EGS')) {
            foreach ($gp in @(Get-Process -Name $pn -ErrorAction SilentlyContinue)) {
                & $add ('Game: ' + $pn + ' pid=' + [string]$gp.Id + ' hwnd=' + [string]$gp.MainWindowHandle + ' title=' + [string]$gp.MainWindowTitle + ' responding=' + [string]$gp.Responding)
            }
        }
    } catch { }
    try { & $add ('Login: ' + [string]$script:tblLoginStatus.Text + ' | sessionFile=' + [string](Test-Path -LiteralPath $script:tblSessFileData)) } catch { }
    try { & $add ('Status: ' + [string]$script:tblStatus.Text) } catch { }
    try { & $add ('Tablet: scanning=' + [string]$script:tblScanning + ' results=' + [string]@($script:tblResults).Count + ' mode=' + [string]$script:tblPriceMode) } catch { }
    try { & $add ('Waystone: scanning=' + [string]$script:wayScanning + ' results=' + [string]@($script:wayResults).Count + ' mode=' + [string]$script:wayPriceMode) } catch { }
    try { & $add ('AutoPot: ' + [string]$script:autoPotOn + ' | StashAuto: ' + [string]$script:stashAuto) } catch { }

    & $add ''
    & $add '--- data dir ---'
    $dd = ''
    try { $dd = [string]$script:settingsDirData } catch { }
    if (-not $dd) { $dd = Join-Path $env:LOCALAPPDATA 'poe2-toolkit' }
    & $add ('DataDir: ' + $dd)
    try {
        foreach ($fi in @(Get-ChildItem -LiteralPath $dd -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            & $add ('  ' + $fi.Name + '  ' + [string]$fi.Length + ' bytes  ' + $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
        }
    } catch { }
    try { & $add ('Trade queue (memory) entries: ' + [string]@($script:tradeQueue).Count) } catch { }
    try {
        $stp = Join-Path $dd 'trade-worker-state.json'
        if (Test-Path -LiteralPath $stp) { & $add ('Worker state: ' + ([System.IO.File]::ReadAllText($stp, [System.Text.Encoding]::UTF8)).Trim()) } else { & $add 'Worker state: (missing)' }
    } catch { & $add ('Worker state error: ' + $_.Exception.Message) }
    try { & $add ('Cooldown remaining: ' + [string](Get-Trade2CooldownRemaining)) } catch { }

    & $add ''
    & $add '--- trade-queue / trade-prices ---'
    try {
        $qp = Join-Path $dd 'trade-queue.json'
        if (Test-Path -LiteralPath $qp) {
            $qt = [System.IO.File]::ReadAllText($qp, [System.Text.Encoding]::UTF8)
            & $add ('trade-queue.json bytes=' + [string]$qt.Length)
            $qj = $qt | ConvertFrom-Json
            $qarr = @($qj)
            & $add ('queue count=' + [string]$qarr.Count)
            foreach ($g in @($qarr | Group-Object { [string]$_.Kind })) { & $add ('  kind=' + [string]$g.Name + ' count=' + [string]$g.Count) }
            foreach ($e in @($qarr | Select-Object -First 10)) { & $add ('  q: kind=' + [string]$e.Kind + ' name=' + [string]$e.Name + ' level=' + [string]$e.Level + ' key=' + [string]$e.Key) }
        } else { & $add 'trade-queue.json: (missing)' }
    } catch { & $add ('trade-queue.json error: ' + $_.Exception.Message) }
    try {
        $pp = Join-Path $dd 'trade-prices.json'
        if (Test-Path -LiteralPath $pp) {
            $pj = [System.IO.File]::ReadAllText($pp, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            $pc = 0
            if ($pj -is [System.Array]) { $pc = $pj.Count } else { $pc = @($pj.PSObject.Properties).Count }
            & $add ('trade-prices.json entries=' + [string]$pc)
        }
    } catch { & $add ('trade-prices.json error: ' + $_.Exception.Message) }

    & $add ''
    & $add '--- logs ---'
    foreach ($ln in @('trade-worker.log', 'toolkit.log', 'tbl-debug.log', 'tbl-login.log')) {
        $fp = Join-Path $dd $ln
        & $add ('===== ' + $ln + ' =====')
        if (-not (Test-Path -LiteralPath $fp)) { & $add '(missing)'; continue }
        try {
            $raw = [System.IO.File]::ReadAllText($fp, [System.Text.Encoding]::UTF8)
            $ls = @($raw -split "`r?`n")
            $maxL = 2500
            if ($ls.Count -gt $maxL) {
                & $add ('(truncated: total ' + [string]$ls.Count + ' lines, showing last ' + [string]$maxL + ')')
                $ls = $ls[($ls.Count - $maxL)..($ls.Count - 1)]
            }
            foreach ($x in $ls) { & $add $x }
        } catch { & $add ('read error: ' + $_.Exception.Message) }
    }

    & $add ''
    & $add '--- settings.json ---'
    try {
        $sp = Join-Path $dd 'settings.json'
        if (Test-Path -LiteralPath $sp) { & $add ([System.IO.File]::ReadAllText($sp, [System.Text.Encoding]::UTF8)) } else { & $add '(missing)' }
    } catch { & $add ('settings error: ' + $_.Exception.Message) }

    $text = $sb.ToString()
    $text = Protect-ToolkitLog $text
    [System.IO.File]::WriteAllText($destFile, $text, (New-Object System.Text.UTF8Encoding($true)))
}

# ---------- browser login (Edge/Chrome + CDP): auto-save POESESSID cookie ----------
function Get-TradeLoginBrowserPath {
    $cands = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    foreach ($c in $cands) {
        try { if ($c -and (Test-Path -LiteralPath $c)) { return $c } } catch { }
    }
    return ''
}
function Write-TradeLoginLog([string]$msg) {
    try {
        $d = $script:settingsDirData
        if (-not $d) { $d = Join-Path $env:LOCALAPPDATA 'poe2-toolkit' }
        [System.IO.File]::AppendAllText((Join-Path $d 'tbl-login.log'), ("[{0:HH:mm:ss.fff}] {1}`r`n" -f (Get-Date), $msg))
    } catch { }
}
function Test-TradeLoginAccount([string]$sid) {
    # returns 'yes' | 'no' | 'unknown' -- checks whether the cookie carries an authenticated account session
    try {
        $lg = [string]$League
        if (-not $lg) { $lg = 'Conquerors of Wraeclast' }
        $url = 'https://www.pathofexile.com/api/trade2/search/poe2/' + [uri]::EscapeDataString($lg)
        $body = '{"query":{"status":{"option":"securable"},"type":"Irradiated Tablet"},"sort":{"price":"asc"}}'
        $req = [System.Net.HttpWebRequest]::Create($url)
        $req.Method = 'POST'
        $req.ContentType = 'application/json'
        $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'
        $req.Accept = 'application/json'
        $req.Referer = 'https://www.pathofexile.com/trade2'
        $req.Headers.Add('Origin', 'https://www.pathofexile.com')
        $req.Headers.Add('Cookie', 'POESESSID=' + $sid)
        $req.Timeout = 8000
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $req.ContentLength = $bytes.Length
        $st = $req.GetRequestStream(); $st.Write($bytes, 0, $bytes.Length); $st.Close()
        $resp = $null
        try { $resp = $req.GetResponse() } catch [System.Net.WebException] { $resp = $_.Exception.Response }
        if (-not $resp) { return 'unknown' }
        $rules = ''
        $acc = ''
        try { $rules = [string]$resp.Headers['X-Rate-Limit-Rules'] } catch { }
        try { $acc = [string]$resp.Headers['X-Rate-Limit-Account'] } catch { }
        try { $resp.Close() } catch { }
        if ($rules -match 'Account' -or $acc) { return 'yes' }
        return 'no'
    } catch { return 'unknown' }
}
function Send-CdpJson($ws, $obj) {
    try {
        $json = $obj | ConvertTo-Json -Depth 6 -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
        $seg = [System.ArraySegment[byte]]::new($bytes)
        $task = $ws.SendAsync($seg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, [System.Threading.CancellationToken]::None)
        [void]$task.Wait(1500)
        return $true
    } catch { return $false }
}
function Reset-TradeLoginRx {
    $script:tblLoginRx = $null
    try { if ($script:tblLoginWs) { $script:tblLoginWs.Dispose() } } catch { }
    $script:tblLoginWs = $null
}
function Receive-CdpJson($ws, $wantId, $timeoutMs) {
    try {
        if (-not $script:tblLoginRx -or -not $script:tblLoginRx.Ws.Equals($ws)) {
            $script:tblLoginRx = @{ Ws = $ws; Buf = (New-Object byte[] 65536); Ms = (New-Object System.IO.MemoryStream); Task = $null }
        }
        $rx = $script:tblLoginRx
        $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
        while ([DateTime]::UtcNow -lt $deadline) {
            if (-not $rx.Task) {
                $seg = [System.ArraySegment[byte]]::new($rx.Buf)
                $rx.Task = $ws.ReceiveAsync($seg, [System.Threading.CancellationToken]::None)
            }
            $done = $false
            try { $done = $rx.Task.Wait(80) } catch { return $null }
            if (-not $done) { continue }
            $res = $rx.Task.Result
            $rx.Task = $null
            if ($res.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) { Reset-TradeLoginRx; return $null }
            $rx.Ms.Write($rx.Buf, 0, $res.Count)
            if ($res.EndOfMessage) {
                $txt = [System.Text.Encoding]::UTF8.GetString($rx.Ms.ToArray())
                $rx.Ms.SetLength(0)
                $o = $null
                try { $o = $txt | ConvertFrom-Json } catch { $o = $null }
                if ($o -and $o.id -eq $wantId) { return $o }
            }
        }
    } catch { }
    return $null
}
function Stop-TradeLoginBrowser {
    $exStop = 'null'
    try { if ($script:tblLoginProc) { $exStop = [string]$script:tblLoginProc.HasExited + ' pid=' + $script:tblLoginProc.Id } } catch { }
    Write-TradeLoginLog ("stop called: proc=" + $exStop)
    try { if ($script:tblLoginTimer) { $script:tblLoginTimer.Stop() } } catch { }
    try {
        if ($script:tblLoginWs) {
            try { Send-CdpJson $script:tblLoginWs @{ id = 99999; method = 'Browser.close' } } catch { }
        }
    } catch { }
    try { Reset-TradeLoginRx } catch { }
    try {
        if ($script:tblLoginProc -and -not $script:tblLoginProc.HasExited) {
            Start-Sleep -Milliseconds 400
            if (-not $script:tblLoginProc.HasExited) { Stop-Process -Id $script:tblLoginProc.Id -Force -ErrorAction SilentlyContinue }
        }
    } catch { }
    $script:tblLoginProc = $null
}
function Poll-TradeLogin {
    if ($script:tblLoginBusy) { return }
    $script:tblLoginBusy = $true
    try {
        if (-not $script:tblLoginProc) { Stop-TradeLoginBrowser; return }
        if ($script:tblLoginProc.HasExited) {
            Write-TradeLoginLog ("poll: proc exited pid=" + $script:tblLoginProc.Id)
            Stop-TradeLoginBrowser
            if (-not (Test-TradeLoginSession)) { Set-LoginFeedback '登录浏览器已关闭，未检测到登录（可重试）' $C_DIM }
            return
        }
        $ws = $script:tblLoginWs
        if (-not $ws -or $ws.State -ne [System.Net.WebSockets.WebSocketState]::Open) {
            $targets = $null
            try { $targets = Invoke-RestMethod -Uri ("http://127.0.0.1:" + [int]$script:tblLoginPort + "/json/list") -TimeoutSec 1 } catch { $targets = $null }
            if (-not $targets) { return }
            $page = @($targets | Where-Object { $_.type -eq 'page' -and [string]$_.url -match 'pathofexile' }) | Select-Object -First 1
            if (-not $page) { $page = @($targets | Where-Object { $_.type -eq 'page' -and [string]$_.url -match '^https?://' }) | Select-Object -First 1 }
            if (-not $page -or -not $page.webSocketDebuggerUrl) { return }
            Write-TradeLoginLog ("poll: page=" + [string]$page.url + " ws=" + [string]$page.webSocketDebuggerUrl)
            Reset-TradeLoginRx
            $nws = New-Object System.Net.WebSockets.ClientWebSocket
            try { $nws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [System.Threading.CancellationToken]::None).Wait(1500) | Out-Null } catch { }
            Write-TradeLoginLog ("poll: ws state=" + $nws.State)
            if ($nws.State -ne [System.Net.WebSockets.WebSocketState]::Open) { try { $nws.Dispose() } catch { }; return }
            $script:tblLoginWs = $nws
            $ws = $nws
        }
        $script:tblLoginReqId = [int]$script:tblLoginReqId + 1
        $id = [int]$script:tblLoginReqId
        if (-not (Send-CdpJson $ws @{ id = $id; method = 'Network.getAllCookies' })) { Reset-TradeLoginRx; return }
        $r = Receive-CdpJson $ws $id 700
        if (-not $r) { Write-TradeLoginLog ("poll: no cdp reply id=" + $id) }
        if ($r -and $r.result) {
            Write-TradeLoginLog ("poll: cookies=" + @($r.result.cookies).Count)
            $found = ''
            foreach ($c in @($r.result.cookies)) {
                if (([string]$c.name) -eq 'POESESSID' -and ([string]$c.value).Length -ge 8) { $found = [string]$c.value; break }
            }
            if ($found) {
                if ($script:tblLoginCandSid -ne $found) {
                    $script:tblLoginCandSid = $found
                    $script:tblLoginLastCheck = $null
                    $script:tblLoginWaitHint = ''
                }
                $now = Get-Date
                $due = $false
                if (-not $script:tblLoginLastCheck) { $due = $true }
                elseif (($now - $script:tblLoginLastCheck).TotalSeconds -ge 30) { $due = $true }
                if ($due) {
                    $script:tblLoginLastCheck = $now
                    $vk = Test-TradeLoginAccount $found
                    Write-TradeLoginLog ("poll: verify result=" + [string]$vk)
                    if ($vk -eq 'yes') {
                        if (Set-TradeLoginSession $found) {
                            Stop-TradeLoginBrowser
                            Update-TabletLoginUi
                            Set-LoginFeedback '登录成功。' $C_UP
                        } else {
                            Stop-TradeLoginBrowser
                            Set-LoginFeedback '无法保存登录信息。' $C_DOWN
                        }
                    } elseif ($vk -eq 'no') {
                        if ($script:tblLoginWaitHint -ne 'w') {
                            $script:tblLoginWaitHint = 'w'
                            Set-LoginFeedback '等待浏览器登录…' $C_WARN
                        }
                    }
                }
            }
        }
    } catch { } finally {
        $script:tblLoginBusy = $false
    }
}
function Start-TradeLogin {
    try {
        if ($script:tblLoginProc -and -not $script:tblLoginProc.HasExited) {
            Set-LoginFeedback '登录浏览器已打开，请在浏览器窗口中完成登录…' $C_WARN
            return
        }
        $exe = Get-TradeLoginBrowserPath
        if (-not $exe) { Set-LoginFeedback '找不到 Edge 或 Chrome 浏览器，无法启动浏览器登录' $C_DOWN; return }
        $port = 0
        try {
            $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
            $l.Start(); $port = ([System.Net.IPEndPoint]$l.LocalEndpoint).Port; $l.Stop()
        } catch { $port = 9333 }
        $script:tblLoginPort = [int]$port
        $profile = if ($script:settingsDirData) { Join-Path ([string]$script:settingsDirData) 'login-browser' } else { Join-Path $env:TEMP 'poe2-toolkit-login' }
        $script:tblLoginProfileDir = $profile
        try {
            if (Test-Path -LiteralPath $profile) { Remove-Item -LiteralPath $profile -Recurse -Force -ErrorAction SilentlyContinue }
            [void](New-Item -ItemType Directory -Path $profile -Force)
        } catch { }
        $argList = @(
            "--remote-debugging-port=$port",
            '--remote-allow-origins=*',
            "--user-data-dir=$profile",
            '--no-first-run', '--no-default-browser-check', '--disable-extensions',
            '--new-window', 'https://www.pathofexile.com/login'
        )
        Reset-TradeLoginRx
        $script:tblLoginProc = Start-Process -FilePath $exe -ArgumentList $argList -PassThru
        Write-TradeLoginLog ("start exe=" + $exe + " pid=" + $script:tblLoginProc.Id + " port=" + $port + " args=" + ($argList -join ' '))
        $script:tblLoginReqId = 0
        $script:tblLoginCandSid = ''
        $script:tblLoginLastCheck = $null
        $script:tblLoginWaitHint = ''
        if (-not $script:tblLoginTimer) {
            $script:tblLoginTimer = New-Object System.Windows.Forms.Timer
            $script:tblLoginTimer.Interval = 1000
            $script:tblLoginTimer.Add_Tick({ try { Poll-TradeLogin } catch { Write-KitLog ("Poll-TradeLogin: " + $_.Exception.Message + " line " + $_.InvocationInfo.ScriptLineNumber) "Poll-TradeLogin" 30 } })
        }
        $script:tblLoginTimer.Start()
        Set-LoginFeedback '请在浏览器中登录 PoE 官网。' $C_WARN
    } catch { Set-LoginFeedback ('打开登录浏览器失败：' + $_.Exception.Message) $C_DOWN }
}

# ---------- price db (ritual + expedition share it) ----------
# One in-flight operation per kind. Only the Forms timer touches controls.
$script:priceJobs = @{}
$script:pricePool = $null
$script:priceTimer = [Windows.Forms.Timer]::new()
$script:priceTimer.Interval = 60
$script:priceTimer.Add_Tick({ Receive-PriceWork })

function Start-PriceWork($kind, [scriptblock]$worker, $context) {
    if ($script:priceJobs.ContainsKey($kind)) { return }
    if (!$script:pricePool) {
        $script:pricePool = [RunspaceFactory]::CreateRunspacePool(1,3)
        $script:pricePool.ApartmentState = 'STA'
        $script:pricePool.Open()
    }
    $ps = [PowerShell]::Create()
    try {
        $ps.RunspacePool = $script:pricePool
        [void]$ps.AddScript($worker.ToString(),$true).AddArgument($context)
        $script:priceJobs[$kind] = @{PS=$ps; Context=$context; Handle=$ps.BeginInvoke(); Clock=[Diagnostics.Stopwatch]::StartNew()}
        $script:priceTimer.Start()
    } catch { $ps.Dispose(); throw }
}

function Stop-PriceWork {
    $script:priceTimer.Stop()
    foreach ($job in $script:priceJobs.Values) {
        try { $job.PS.Stop() } finally { $job.PS.Dispose() }
    }
    $script:priceJobs.Clear()
    if ($script:pricePool) { $script:pricePool.Dispose(); $script:pricePool=$null }
}

$script:overlayWorker = {
    param($ctx)
    $ErrorActionPreference='Stop'
    $tempFile = $ctx.File + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        & $ctx.Builder -League $ctx.League -OutFile $tempFile
        if ([IO.File]::Exists($ctx.File)) { [IO.File]::Replace($tempFile,$ctx.File,($tempFile+'.bak')); [IO.File]::Delete($tempFile+'.bak') }
        else { [IO.File]::Move($tempFile,$ctx.File) }
    } finally { if ([IO.File]::Exists($tempFile)) { [IO.File]::Delete($tempFile) } }
}
$script:economyWorker = {
    param($ctx)
    $ErrorActionPreference='Stop'
    $ProgressPreference='SilentlyContinue'
    Invoke-RestMethod -Uri $ctx.Url -TimeoutSec 20 -Headers @{ 'User-Agent' = 'poe2-toolkit/1.0 (personal tool)' }
}
$script:iconWorker = {
    param($ctx)
    $ProgressPreference='SilentlyContinue'
    $script:ecoIconCache=@{}
    $script:ecoIconDir=$ctx.Directory
    & ([scriptblock]::Create($ctx.Loader)) $ctx.Url $true
    $script:ecoIconCache.Clear()
}

function Receive-PriceWork {
    foreach ($kind in @($script:priceJobs.Keys)) {
        $job=$script:priceJobs[$kind]
        if (!$job -or !$job.Handle.IsCompleted) { continue }
        $script:priceJobs.Remove($kind)
        $ctx=$job.Context
        try {
            $output=$job.PS.EndInvoke($job.Handle)
            switch ($kind) {
                'Economy' {
                    if ($ctx.Category -eq $script:ecoCategory) {
                        if (!$output.Count) { throw 'No economy data' }
                        Set-EconomyResponse $output[0]
                    }
                }
                'Overlay' {
                    foreach ($line in $output) { Write-KitLog "Price refresh: $line" }
                    Load-OverlayPrices $false
                    $script:expLastSig=''
                    if ($script:tabs.SelectedTab -eq $pageStash) { Update-StashScan $false }
                }
                'Icon' {
                    if (!$output.Count -or !$output[0]) { continue }
                    $img=$output[0]
                    if ($ctx.Gen -ne $script:ecoFillGen -or $ctx.Index -ge $script:ecoGrid.Rows.Count -or $script:ecoGrid.Rows[$ctx.Index].Tag -ne $ctx.Url) {
                        $img.Dispose()
                    } else {
                        $script:ecoIconCache[$ctx.Url]=$img
                        $script:ecoGrid.Rows[$ctx.Index].Cells[0].Value=$img
                    }
                }
            }
        } catch {
            Write-KitLog "Price worker $kind failed: $_" "price-$kind" 5
            if ($kind -eq 'Overlay') {
                Set-RitStatus "价格更新失败，用旧数据" $C_DOWN
                Set-ExpStatus "价格更新失败，用旧数据" $C_DOWN
            } elseif ($kind -eq 'Economy') {
                $script:ecoStatus.Text = "刷新失败：" + $_.Exception.Message + "（保留上次数据）"
                $script:ecoStatus.ForeColor = $C_DOWN
            }
        } finally {
            $job.PS.Dispose()
            if ($kind -ne 'Icon') { Write-KitLog "Price worker $kind elapsedMs=$($job.Clock.ElapsedMilliseconds)" }
            if ($kind -eq 'Economy') {
                $script:ecoRefreshBtn.Enabled=$true
                if ($ctx.Category -ne $script:ecoCategory) { Refresh-EcoData }
            }
        }
    }
    if (!$script:priceJobs.Count) { $script:priceTimer.Stop() }
}

function Load-OverlayPrices([bool]$download = $false) {
    if ($download -or -not (Test-Path -LiteralPath $DbFile)) {
        if ($script:priceJobs.ContainsKey('Overlay')) { return }
        Set-RitStatus "更新 poe.ninja 价格…" $C_WARN
        Set-ExpStatus "更新 poe.ninja 价格…" $C_WARN
        Start-PriceWork Overlay $script:overlayWorker @{
            Builder=(Join-Path $root "_tools\build-ritual-prices.ps1")
            League=$League
            File=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DbFile)
        }
        return
    }
    try {
        $json = Get-Content -LiteralPath $DbFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:chaosPerDiv = [double]$json.ChaosPerDiv
        $map = @{}
        foreach ($it in $json.Items) {
            $k = ([string]$it.Name).Trim().ToLowerInvariant()
            if (-not $k) { continue }
            $prev = $null
            if ($map.ContainsKey($k)) { $prev = $map[$k] }
            if (-not $prev -or [double]$it.Divine -gt [double]$prev.Divine) { $map[$k] = $it }
        }
        $script:db = $map
        $script:stashDisplayed=$null
        Update-RitualPool
        if (Get-Command Build-Poe2NameIndex -ErrorAction SilentlyContinue) {
            try { $script:nameIndex = Build-Poe2NameIndex $script:db } catch { $script:nameIndex = $null }
        }
        $script:dbTime = [string]$json.Generated
        $info = ("价格库 {0} 项 · 1 神圣 = {1:N1} 混沌 · {2}" -f $map.Count, $script:chaosPerDiv, $script:dbTime)
        Set-RitStatus $info $C_DIM
        Set-ExpStatus $info $C_DIM
    } catch {
        Set-RitStatus ("读取价格库失败：" + $_.Exception.Message) $C_DOWN
        Set-ExpStatus ("读取价格库失败：" + $_.Exception.Message) $C_DOWN
    }
}

function Update-RitualPool {
    if ($script:ritJob -or $script:ritScanning) {
        $script:ritPoolPending=$true
        if ($script:ritJob) { $script:ritJob.Cancelled=$true }
        return
    }
    $script:ritPoolPending=$false
    $pool=@($script:db.Values | Where-Object {Test-RitualPrice $_})
    [TK.RitIcons]::Configure([string[]]@($pool.Name),[string[]]@($pool | Where-Object {$_.Base -match ' Focus$'} | ForEach-Object {$_.Name}))
}

function Test-RitualPrice($price) {
    return ($null -ne $price -and $price.Category -match '^(Currency|Ritual|Unique.+)$')
}

function Get-Price([string]$name) {
    if (-not $name) { return $null }
    $k = $name.Trim().ToLowerInvariant()
    if ($script:db.ContainsKey($k)) { return $script:db[$k] }
    return $null
}

function Format-OverlayPrice($price, [string]$mode) {
    if (-not $price) { return $null }
    if ($price.Chaos -gt 0 -and $price.Chaos -lt 0.01) {
        if ($price.Chaos -lt 0.0001) {return '<0.0001c'}
        return ("{0:0.####}c" -f $price.Chaos)
    }
    # All overlays auto-convert to divine (d) once the value reaches 1 divine, regardless of the selected price mode.
    $d = [double]$price.Divine
    if ($d -ge 1.0) {
        if ($d -lt 10) { return ("{0:N2}d" -f $d) }
        return ("{0:N1}d" -f $d)
    }
    if ($mode -eq "Divine") {
        if ($d -lt 0.1) { return Format-OverlayPrice $price "Chaos" }
        if ($d -lt 10) { return ("{0:N2}d" -f $d) }
        return ("{0:N1}d" -f $d)
    }
    $c = [double]$price.Chaos
    if ($c -ge 1000) { return ("{0:N0}c" -f $c) }
    if ($c -ge 10) { return ("{0:N1}c" -f $c) }
    return ("{0:N2}c" -f $c)
}

function Set-RitStatus([string]$msg, $color) { Write-KitLog "Rit: $msg" "Rit-$color" 5; $script:ritStatus.Text = $msg; $script:ritStatus.ForeColor = $color }
function Set-ExpStatus([string]$msg, $color) { Write-KitLog "Exp: $msg" "Exp-$color" 5; $script:expStatus.Text = $msg; $script:expStatus.ForeColor = $color }
function Set-ApStatus([string]$msg, $color) { Write-KitLog "Ap: $msg" "Ap-$color" 5;
    if ($script:apStatus.Text -ne $msg) { $script:apStatus.Text = $msg }
    if ($script:apStatus.ForeColor -ne $color) { $script:apStatus.ForeColor = $color }
}

function Get-ItemNameFromText([string]$text) {
    if (-not $text) { return $null }
    $lines = $text -split "`r?`n"
    $rarityIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^(?:Rarity|稀有度|稀有性)\s*[:：]') { $rarityIdx = $i; break }
    }
    if ($rarityIdx -lt 0) { return $null }
    for ($i = $rarityIdx + 1; $i -lt $lines.Count; $i++) {
        $l = $lines[$i].Trim()
        if ($l -match '^-+$') { break }
        if ($l -and $l -notmatch '^(?:Item Class|物品類別|物品类别)\s*[:：]') {
            if ($script:Language -ne 'en' -and $l -match '[\u3400-\u9fff]') { return Find-ZhItem $l }
            return $l
        }
    }
    return $null
}

function Get-GameWindow {
    # Revalidate the exact-title match before bypassing the process/window walk.
    if ($script:gwTitle -and [RW.U]::IsWindowVisible($script:gwTitle)) {
        $title = [Text.StringBuilder]::new(256)
        [void][RW.U]::GetWindowText($script:gwTitle,$title,256)
        if ($title.ToString() -eq 'Path of Exile 2') { return $script:gwTitle }
    }
    $script:gwPids = @()
    foreach ($pn in @("PathOfExileSteam", "PathOfExile", "PathOfExile_x64", "PathOfExile_x64Steam")) {
        foreach ($p in @(Get-Process -Name $pn -ErrorAction SilentlyContinue)) { $script:gwPids += [int]$p.Id }
    }
    if ($script:gwPids.Count -eq 0) {
        try {
            foreach ($pr in [System.Diagnostics.Process]::GetProcesses()) {
                if ($pr.ProcessName -match '^PathOfExile') { $script:gwPids += [int]$pr.Id }
            }
        } catch { }
    }
    $script:gwTitle = [IntPtr]::Zero
    $script:gwFound = [IntPtr]::Zero
    $script:gwArea = 0
    $cb = [RW.U+EnumProc]{
        param($h, $p)
        if (-not [RW.U]::IsWindowVisible($h)) { return $true }
        $sb = New-Object System.Text.StringBuilder 256
        [void][RW.U]::GetWindowText($h, $sb, 256)
        if ($sb.ToString() -eq "Path of Exile 2") { $script:gwTitle = $h; return $false }
        if ($script:gwPids.Count -gt 0) {
            [uint32]$wpid = 0
            [void][RW.U]::GetWindowThreadProcessId($h, [ref]$wpid)
            if ($script:gwPids -contains [int]$wpid) {
                $r = New-Object RW.RECT
                if ([RW.U]::GetWindowRect($h, [ref]$r)) {
                    $area = ($r.Right - $r.Left) * ($r.Bottom - $r.Top)
                    if ($area -gt $script:gwArea) { $script:gwArea = $area; $script:gwFound = $h }
                }
            }
        }
        return $true
    }
    [void][RW.U]::EnumWindows($cb, [IntPtr]::Zero)
    if ($script:gwTitle -ne [IntPtr]::Zero) { return $script:gwTitle }
    if ($script:gwFound -ne [IntPtr]::Zero) { return $script:gwFound }
    foreach ($pn in @("PathOfExileSteam", "PathOfExile", "PathOfExile_x64", "PathOfExile_x64Steam")) {
        $p = Get-Process -Name $pn -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($p -and $p.MainWindowHandle -ne [IntPtr]::Zero) { return $p.MainWindowHandle }
    }
    return [IntPtr]::Zero
}

# capture the game window through its process (PrintWindow): works even when the window is covered by other windows
function Get-GameWindowShot([IntPtr]$hwnd) {
    if (-not $hwnd -or $hwnd -eq [IntPtr]::Zero) { return $null }
    $wr = New-Object RW.RECT
    if (-not [RW.U]::GetWindowRect($hwnd, [ref]$wr)) { return $null }
    $ww = $wr.Right - $wr.Left; $wh = $wr.Bottom - $wr.Top
    if ($ww -le 0 -or $wh -le 0) { return $null }
    $bmp = New-Object System.Drawing.Bitmap $ww, $wh
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $ok = $false
    try {
        $hdc = $g.GetHdc()
        try { $ok = [RW.U]::PrintWindow($hwnd, $hdc, 2) } finally { $g.ReleaseHdc($hdc) }
    } catch { $ok = $false } finally { $g.Dispose() }
    $method=if ($ok) {"PrintWindow"} else {"CopyFromScreen"}
    if (-not $ok) {
        # PrintWindow can be refused for the game window in some sessions (returns false, black
        # frame); fall back to a direct screen copy of the window rectangle, which works whenever
        # the game is the visible top window.
        try {
            $g2 = [System.Drawing.Graphics]::FromImage($bmp)
            try { $g2.CopyFromScreen($wr.Left, $wr.Top, 0, 0, (New-Object System.Drawing.Size $ww, $wh)) } finally { $g2.Dispose() }
            $ok = $true
        } catch { $ok = $false }
    }
    if (-not $ok) { Write-KitLog "Capture failed $ww x $wh" "capture-error" 30; $bmp.Dispose(); return $null }
    $frame="$method $ww x $wh at $($wr.Left),$($wr.Top)"
    if ($frame -ne $script:lastCaptureInfo) {
        Write-KitLog "Capture $frame" 'capture' 2
        $script:lastCaptureInfo=$frame
    }
    return @{ Bmp = $bmp; Rect = $wr }
}

function Get-RegionBrightness([IntPtr]$hwnd, $rect) {
    if (-not $rect) { return -1 }
    $wr = New-Object RW.RECT
    if (-not [RW.U]::GetWindowRect($hwnd, [ref]$wr)) { return -1 }
    $ww = $wr.Right - $wr.Left; $wh = $wr.Bottom - $wr.Top
    if ($ww -le 0 -or $wh -le 0) { return -1 }
    $key = ("{0}x{1}x{2}" -f $hwnd.ToInt64(), $ww, $wh)
    if (-not $script:watchBmp -or $script:watchKey -ne $key) {
        if ($script:watchBmp) { $script:watchBmp.Dispose() }
        $script:watchBmp = New-Object System.Drawing.Bitmap ($ww, $wh)
        $script:watchKey = $key
    }
    $g = [System.Drawing.Graphics]::FromImage($script:watchBmp)
    $hdc = $g.GetHdc()
    $ok = [RW.U]::PrintWindow($hwnd, $hdc, 2)
    $g.ReleaseHdc($hdc); $g.Dispose()
    if (-not $ok) {
        try {
            $g2 = [System.Drawing.Graphics]::FromImage($script:watchBmp)
            try { $g2.CopyFromScreen($wr.Left, $wr.Top, 0, 0, (New-Object System.Drawing.Size $ww, $wh)) } finally { $g2.Dispose() }
            $ok = $true
        } catch { $ok = $false }
    }
    if (-not $ok) { return -1 }
    $ox = $rect.X - $wr.Left; $oy = $rect.Y - $wr.Top
    $sum = 0.0; $n = 0
    for ($i = 1; $i -le 9; $i++) {
        for ($j = 1; $j -le 9; $j++) {
            $px = [int]($ox + $rect.Width * $i / 10.0)
            $py = [int]($oy + $rect.Height * $j / 10.0)
            if ($px -le 0 -or $py -le 0 -or $px -ge $ww -or $py -ge $wh) { continue }
            $c = $script:watchBmp.GetPixel($px, $py)
            $sum += ($c.R + $c.G + $c.B) / 3.0; $n++
        }
    }
    if ($n -eq 0) { return -1 }
    return $sum / $n
}

function Get-CellStd($bmp, $cx, $cy, $cw, $ch, $ox, $oy) {
    $x0 = [int]($cx - $ox - $cw / 2 + 8); $x1 = [int]($cx - $ox + $cw / 2 - 8)
    $y0 = [int]($cy - $oy - $ch / 2 + 8); $y1 = [int]($cy - $oy + $ch / 2 - 8)
    if ($x1 -le $x0 -or $y1 -le $y0) { return -1 }
    $n = 0; $s = 0.0; $s2 = 0.0
    for ($y = $y0; $y -lt $y1; $y += 4) {
        for ($x = $x0; $x -lt $x1; $x += 4) {
            $c = $bmp.GetPixel($x, $y)
            $v = ($c.R + $c.G + $c.B) / 3.0
            $s += $v; $s2 += $v * $v; $n++
        }
    }
    if ($n -lt 4) { return -1 }
    $mean = $s / $n
    $var = $s2 / $n - $mean * $mean
    if ($var -lt 0) { $var = 0 }
    return [math]::Sqrt($var)
}

function Get-TooltipOcrLines([IntPtr]$hwnd, [int]$cx, [int]$cy, [switch]$Ritual) {
    $shot = Get-GameWindowShot $hwnd
    if (-not $shot) { return $null }
    try {
        $bmp = $shot.Bmp; $wr = $shot.Rect
        $ww = $bmp.Width; $wh = $bmp.Height
        $rx = $cx - $wr.Left; $ry = $cy - $wr.Top
        $x0 = [Math]::Max(0, $rx - 620); $y0 = [Math]::Max(0, $ry - 980)
        $x1 = [Math]::Min($ww, $rx + 800); $y1 = [Math]::Min($wh, $ry + 300)
        $w = $x1 - $x0; $h = $y1 - $y0
        if ($w -lt 40 -or $h -lt 40) { return $null }
        $crop = $bmp.Clone((New-Object System.Drawing.Rectangle $x0, $y0, $w, $h), [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            if ($Ritual -and $script:Language -ne 'en') {
                return @(Read-InteractiveOcr $crop ($wr.Left + $x0) ($wr.Top + $y0) -Zh)
            }
            return (Read-InteractiveOcr $crop ($wr.Left + $x0) ($wr.Top + $y0) 1.0)
        } finally { $crop.Dispose() }
    } finally { $shot.Bmp.Dispose() }
}

# ---------- screen recognition ----------
# returns "ritual" (FAVOURS altar), "expedition" (Runeshape parchment panel) or "other"
function Get-Poe2ScreenKind([IntPtr]$game, $shot = $null) {
    if ($game -eq [IntPtr]::Zero) { return "none" }
    $own = $false
    if (-not $shot) { $shot = Get-GameWindowShot $game; $own = $true }
    if (-not $shot) { return "none" }
    $kind = "other"
    try {
        $bmp = $shot.Bmp; $wr = $shot.Rect
        $ww = $bmp.Width; $wh = $bmp.Height
        $ld = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $ww, $wh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $lum = [TK.RitGrid]::Luma($ld.Scan0, $ld.Stride, $ww, $wh)
            $dg = [TK.RitGrid]::DetectGrid($lum, $ww, $wh)
            $isRitual = $false
            if ($dg -and [int]$dg[4] -eq 12 -and [int]$dg[5] -ge 8 -and [int]$dg[5] -le 10 -and [double]$dg[2] -ge (64 * $wh/1440) -and [double]$dg[2] -le (76 * $wh/1440)) { $isRitual = $true }
            if (-not $isRitual) {
                $gx0 = 0.1609 * $ww; $gy0 = 0.2465 * $wh; $gcw = 0.0487 * $wh; $gch = $gcw
                if ($script:ritGeo) {
                    $gx0 = [double]$script:ritGeo[0]; $gy0 = [double]$script:ritGeo[1]; $gcw = [double]$script:ritGeo[2]; $gch = [double]$script:ritGeo[3]
                }
                $gridRows = if ($script:ritGeo) { [int]$script:ritGeo[5] } else { 10 }
                if ([TK.RitGrid]::AltarAlive($lum, $ww, $wh, $gx0, $gy0, $gcw, $gch, 12, $gridRows)) { $isRitual = $true }
            }
            if ($isRitual) { $kind = "ritual" }
            elseif ($script:expRect) {
                $ox = [Math]::Max(0, $script:expRect.X - $wr.Left); $oy = [Math]::Max(0, $script:expRect.Y - $wr.Top)
                $cw = [Math]::Min($script:expRect.Width, $ww - $ox); $ch = [Math]::Min($script:expRect.Height, $wh - $oy)
                if ($cw -gt 20 -and $ch -gt 20) {
                    $st = [TK.ArmyVision]::ParchmentStats($ld.Scan0, $ld.Stride, $ww, $wh, $ox, $oy, $cw, $ch)
                    if ([double]$st[0] -ge 70 -and [double]$st[1] -ge 0.30) { $kind = "expedition" }
                }
            }
        } finally { $bmp.UnlockBits($ld) }
    } catch { $kind = "other" } finally { if ($own) { try { $shot.Bmp.Dispose() } catch { } } }
    return $kind
}

# OCR check for the army screen: the reserve panel is headed "RESERVE TROOPS"
function Test-ArmyScreen([IntPtr]$game) {
    try {
        if (-not (Initialize-Poe2Ocr)) { return $false }
        $shot = Get-GameWindowShot $game
        if (-not $shot) { return $false }
        try {
            $bmp = $shot.Bmp; $w = $bmp.Width; $h = $bmp.Height
            $rx = [int]($w * 0.42); $ry = [int]($h * 0.05)
            $rw = [int]($w * 0.18); $rh = [int]($h * 0.075)
            if ($rw -lt 40 -or $rh -lt 20) { return $false }
            $crop = $bmp.Clone((New-Object System.Drawing.Rectangle $rx, $ry, $rw, $rh), [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            try {
                $lines = Read-InteractiveOcr $crop 0 0 1.5
                $txt = ((@($lines | ForEach-Object { $_.Text })) -join ' ').ToUpperInvariant()
                return ($txt -match 'RESERVE' -or $txt -match 'TROOPS')
            } finally { $crop.Dispose() }
        } finally { $shot.Bmp.Dispose() }
    } catch { return $false }
}

# ---------- auto pot ----------

function Close-AutoPotGame {
    if ($script:apHandle -ne [IntPtr]::Zero) { try { [TK.Mem]::Close($script:apHandle) } catch { } }
    $script:apHandle = [IntPtr]::Zero; $script:apPid = 0; $script:apBase = 0; $script:apName = ""
    [TK.Mem]::LastComp = 0
    $script:apConsecFail = 0
}

function Attach-AutoPotGame {
    Close-AutoPotGame
    foreach ($nm in @("PathOfExileSteam", "PathOfExile")) {
        foreach ($p in @(Get-Process -Name $nm -ErrorAction SilentlyContinue)) {
            $h = [TK.Mem]::Open([int]$p.Id)
            if ($h -ne [IntPtr]::Zero) {
                $base = [TK.Mem]::ModuleBase($h)
                if ($base -ne 0) {
                    $script:apHandle = $h
                    $script:apPid = [int]$p.Id
                    $script:apName = [string]$p.ProcessName
                    $script:apBase = [long]$base
                    [TK.Mem]::LastComp = 0
                    return $true
                }
                [void][TK.Mem]::Close($h)
            }
        }
    }
    return $false
}

function Apply-AutoPotUi {
    $script:apLifeTh = Clamp-Int ([int]$script:numLifeTh.Value) 1 100 $script:apLifeTh
    $script:apManaTh = Clamp-Int ([int]$script:numManaTh.Value) 1 100 $script:apManaTh
    $script:apInterval = Clamp-Int ([int]$script:numInterval.Value) 50 1000 $script:apInterval
    $script:apPressMs = Clamp-Int ([int]$script:numPress.Value) 200 5000 $script:apPressMs
    $script:apLifeKey = [string]$script:txtLifeKey.Text.Trim(); if (-not $script:apLifeKey) { $script:apLifeKey = "1" }
    $script:apManaKey = [string]$script:txtManaKey.Text.Trim(); if (-not $script:apManaKey) { $script:apManaKey = "2" }
    $script:apUseLife = [bool]$script:chkLife.Checked
    $script:apUseMana = [bool]$script:chkMana.Checked
    Save-ToolkitSettings
}

function Toggle-AutoPotArm {
    Apply-AutoPotUi
    if ($script:apHandle -eq [IntPtr]::Zero) {
        if (-not (Attach-AutoPotGame)) {
            Set-ApStatus "请先启动游戏。" $C_DOWN
            return
        }
    }
    $script:apArmed = -not $script:apArmed
    if ($script:apArmed) {
        $script:btnArm.Text = "停止 (F8)"
        Set-ApStatus "已开始自动喝药" $C_UP
    } else {
        $script:btnArm.Text = "开始 (F8)"
        Set-ApStatus "已停止。" $C_DIM
    }
}

function Show-ApDebug {
    $st = $null
    if ($script:apHandle -ne [IntPtr]::Zero) { try { $st = [TK.Mem]::ReadStats($script:apHandle, $script:apBase) } catch { $st = $null } }
    if ($null -eq $st) {
        [void][System.Windows.Forms.MessageBox]::Show(("未连接或读取失败。`nHandle={0}`nPID={1}`nBase=0x{2:X}`nStage={3}" -f $script:apHandle, $script:apPid, $script:apBase, [TK.Mem]::LastStage), "PoE2 Toolkit")
        return
    }
    [void][System.Windows.Forms.MessageBox]::Show(("进程: {0} (PID {1})`n模块基址: 0x{2:X}`n生命: {3}/{4}`n法力: {5}/{6}`n护盾: {7}/{8}" -f $script:apName, $script:apPid, $script:apBase, $st.HpCur, $st.HpMax, $st.MpCur, $st.MpMax, $st.EsCur, $st.EsMax), "PoE2 Toolkit")
}

function Update-AutoPotTick {
    $now = [long]$script:apClock.ElapsedMilliseconds
    if ($script:apHandle -eq [IntPtr]::Zero) {
        if ($now -lt $script:apNextAttach) { return }
        $script:apNextAttach = $now + 1000
        $any = $false
        foreach ($nm in @("PathOfExileSteam", "PathOfExile")) {
            if (Get-Process -Name $nm -ErrorAction SilentlyContinue) { $any = $true; break }
        }
        if (-not $any) { Set-ApStatus "未检测到游戏进程。" $C_DOWN; return }
        if (Attach-AutoPotGame) { Set-ApStatus "已连接游戏" $C_UP }
        else { Set-ApStatus "无法打开游戏进程（可能需要管理员权限）。" $C_DOWN }
        return
    }
    $st = $null
    try { $st = [TK.Mem]::ReadStats($script:apHandle, $script:apBase) } catch { $st = $null }
    if ($null -eq $st) {
        $script:apConsecFail++
        if ($script:apConsecFail -ge 5) {
            $stage = [TK.Mem]::LastStage
            if ($stage -eq "process") { Set-ApStatus "无法连接游戏，请尝试「管理员重启」。" $C_DOWN }
            elseif ($stage -eq "slot") { Set-ApStatus "无法读取游戏状态，请重启游戏和工具。" $C_DOWN }
            else { Set-ApStatus "等待进入游戏…" $C_WARN }
        }
        return
    }
    $script:apConsecFail = 0
    $hpPct = 100; if ($st.HpMax -gt 0) { $hpPct = [int][Math]::Round($st.HpCur * 100.0 / $st.HpMax) }
    $mpPct = 100; if ($st.MpMax -gt 0) { $mpPct = [int][Math]::Round($st.MpCur * 100.0 / $st.MpMax) }
    $esPct = 0; if ($st.EsMax -gt 0) { $esPct = [int][Math]::Round($st.EsCur * 100.0 / $st.EsMax) } elseif ($st.EsCur -gt 0) { $esPct = 100 }
    # Keep flask decisions active on every page, but only render visible bars.
    if ($script:tabs.SelectedIndex -eq 0) {
        Set-UiBar $script:apBarLife ($hpPct / 100.0)
        Set-UiBar $script:apBarMana ($mpPct / 100.0)
        Set-UiBar $script:apBarShield ($esPct / 100.0)
        $script:apTxtLife.Text = ("{0}%  {1}/{2}" -f $hpPct, $st.HpCur, $st.HpMax)
        $script:apTxtMana.Text = ("{0}%  {1}/{2}" -f $mpPct, $st.MpCur, $st.MpMax)
        $script:apTxtShield.Text = ("{0}%  {1}/{2}" -f $esPct, $st.EsCur, $st.EsMax)
    }
    if (-not $script:apArmed) {
        Set-ApStatus "已连接游戏 · 未开始" $C_DIM
        return
    }
    # Focus determines the status on every tick. Only throttle flask actions.
    $fg = [RW.U]::GetForegroundWindow()
    [uint32]$fgpid = 0
    [void][RW.U]::GetWindowThreadProcessId($fg, [ref]$fgpid)
    if (!$fgpid -or [int]$fgpid -ne $script:apPid) {
        Set-ApStatus "游戏窗口未激活，暂停按键。" $C_WARN
        return
    }
    Set-ApStatus "已开始自动喝药" $C_UP
    if (($now - $script:apLastAct) -lt [long][int]$script:numInterval.Value) { return }
    $script:apLastAct = $now
    if ($script:chkLife.Checked -and $hpPct -lt [int]$script:numLifeTh.Value -and $now -gt $script:apBusyLife) {
        $vk = Get-Vk ([string]$script:txtLifeKey.Text)
        if ($vk -gt 0) { [TK.Mem]::SendVk([byte]$vk); $script:apBusyLife = $now + [int]$script:numPress.Value }
    }
    if ($script:chkMana.Checked -and $mpPct -lt [int]$script:numManaTh.Value -and $now -gt $script:apBusyMana) {
        $vk = Get-Vk ([string]$script:txtManaKey.Text)
        if ($vk -gt 0) { [TK.Mem]::SendVk([byte]$vk); $script:apBusyMana = $now + [int]$script:numPress.Value }
    }
}

# ---------- economy (poe.ninja exchange) ----------
function Convert-EconomyResponse($resp) {
    $cpd = [double]$resp.core.rates.chaos
    $epd = [double]$resp.core.rates.exalted
    $items = @{}
    foreach ($it in $resp.items) { $items[[string]$it.id] = $it }
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($ln in $resp.lines) {
        $it = $items[[string]$ln.id]
        if ($null -eq $it) { continue }
        $div = [double]$ln.primaryValue
        $chg = 0.0
        if ($null -ne $ln.sparkline) { $chg = [double]$ln.sparkline.totalChange }
        $tw = if ($script:ecoCategory -eq 'Currency') { Get-ZhDisplay $it.name 'tw' } else { [string]$it.name }
        $list.Add([pscustomobject]@{
            TwName = $tw
            Name = [string]$it.name; Icon = [string]$it.image; Chaos = $div * $cpd; Divine = $div; Exalted = $div * $epd
            Change = $chg; Vol = [double]$ln.volumePrimaryValue; Id = [string]$ln.id
        })
    }
    return @{ Rows = $list; ChaosPerDiv = $cpd; ExaltedPerDiv = $epd; FetchedAt = (Get-Date) }
}

function Get-EcoIconBitmap([string]$url, [bool]$download = $true) {
    if (!$url) { return $null }
    if ($script:ecoIconCache.ContainsKey($url)) { return $script:ecoIconCache[$url] }
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($url))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    $cacheFile = Join-Path $script:ecoIconDir ($hash + ".png")
    if (Test-Path -LiteralPath $cacheFile) {
        try {
            $tmp = [System.Drawing.Image]::FromFile($cacheFile)
            $bmp = New-Object System.Drawing.Bitmap($tmp)
            $tmp.Dispose()
            $script:ecoIconCache[$url] = $bmp
            return $bmp
        } catch { }
    }
    if (!$download) { return $null }
    $bmp = $null
    try {
        $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 10
        $ms = New-Object System.IO.MemoryStream (,$r.Content)
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = "OnLoad"
        $bi.StreamSource = $ms
        $bi.EndInit()
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        $dc.DrawImage($bi, (New-Object System.Windows.Rect(0, 0, $bi.PixelWidth, $bi.PixelHeight)))
        $dc.Close()
        $rt = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($bi.PixelWidth, $bi.PixelHeight, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $rt.Render($dv)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rt))
        $png = New-Object System.IO.MemoryStream
        $enc.Save($png)
        $png.Position = 0
        $tmp = [System.Drawing.Image]::FromStream($png)
        $bmp = New-Object System.Drawing.Bitmap($tmp)
        $tmp.Dispose(); $png.Dispose(); $ms.Dispose()
        try {
            if (!(Test-Path $script:ecoIconDir)) { New-Item -ItemType Directory -Path $script:ecoIconDir -Force | Out-Null }
            $bmp.Save($cacheFile, [System.Drawing.Imaging.ImageFormat]::Png)
        } catch { }
    } catch { $bmp = $null }
    if ($bmp) { $script:ecoIconCache[$url] = $bmp }
    return $bmp
}

function Format-EcoPrice([double]$v, [string]$mode) {
    switch ($mode) {
        "Chaos" {
            if ($v -ge 1000) { return ("{0:N0}" -f $v) }
            if ($v -ge 1)    { return ("{0:N2}" -f $v) }
            return ("{0:N4}" -f $v)
        }
        "Exalted" {
            if ($v -ge 1000) { return ("{0:N1}" -f $v) }
            if ($v -ge 10)   { return ("{0:N2}" -f $v) }
            return ("{0:N4}" -f $v)
        }
        default {
            if ($v -ge 1000) { return ("{0:N1}" -f $v) }
            if ($v -ge 10)   { return ("{0:N2}" -f $v) }
            return ("{0:N3}" -f $v)
        }
    }
}
function Get-EcoPriceValue($row, [string]$mode) {
    switch ($mode) { "Chaos" { return $row.Chaos } "Exalted" { return $row.Exalted } default { return $row.Divine } }
}
function Get-EcoPriceLabel([string]$mode) {
    switch ($mode) { "Chaos" { return "混沌" } "Exalted" { return "崇高" } default { return "神圣" } }
}

function Fill-EcoList {
    if (-not $script:ecoGrid) { return }
    $script:ecoGrid.SuspendLayout()
    $script:ecoGrid.Rows.Clear()
    $script:ecoGrid.Columns["price"].HeaderText = Get-EcoPriceLabel $script:ecoPriceMode
    $filter = $script:ecoFilterBox.Text.Trim()
    $rows = $script:ecoRows
    if ($filter) { $rows = @($rows | Where-Object { $_.Name -like "*$filter*" -or $_.TwName -like "*$filter*" }) }
    $showTw=(!$script:englishUI -and $script:Language -eq 'tw') -or [Diagnostics.Process]::GetCurrentProcess().ProcessName -eq 'PoE2Toolkit-ZH' 
    foreach ($r in $rows) {
        $v = switch ($script:ecoSortField) {
            "Name"   { $r.Name }
            "Change" { $r.Change }
            default  { Get-EcoPriceValue $r $script:ecoPriceMode }
        }
        $r | Add-Member -NotePropertyName SortKey -NotePropertyValue $v -Force
    }
    $rows = @($rows | Sort-Object -Property SortKey -Descending:(-not $script:ecoSortAsc))
    $script:ecoFillGen++
    $script:ecoIconQueue.Clear()
    foreach ($r in $rows) {
        $sign = ""
        if ($r.Change -gt 0) { $sign = "+" }
        $idx = $script:ecoGrid.Rows.Add(
            $script:ecoIconCache[[string]$r.Icon],
            $(if ($showTw -and $r.TwName) { $r.TwName } else { $r.Name }),
            (Format-EcoPrice (Get-EcoPriceValue $r $script:ecoPriceMode) $script:ecoPriceMode),
            ("{0}{1:N1}%" -f $sign, $r.Change))
        $row = $script:ecoGrid.Rows[$idx]
        $row.Tag = $r.Icon
        if ($null -eq $row.Cells[0].Value -and $r.Icon -and !$script:ecoIconCache.ContainsKey($r.Icon)) {
            $script:ecoIconQueue.Enqueue([pscustomobject]@{ Gen = $script:ecoFillGen; Index = $idx; Url = $r.Icon })
        }
        $row.Cells[0].ToolTipText = $r.Name
        $row.Cells[1].ToolTipText = ("{0}`nID: {1}" -f $r.Name, $r.Id)
        $row.Cells[2].ToolTipText = ("混沌 {0:N2} · 崇高 {1:N2} · 神圣 {2:N3}" -f $r.Chaos, $r.Exalted, $r.Divine)
        $row.Cells[3].ToolTipText = ("24h {0}{1:N1}%`n成交量 {2:N0} 神圣" -f $sign, $r.Change, $r.Vol)
        if ($r.Change -gt 0.5)      { $row.DefaultCellStyle.ForeColor = $C_UP }
        elseif ($r.Change -lt -0.5) { $row.DefaultCellStyle.ForeColor = $C_DOWN }
    }
    foreach ($col in @("name", "price", "chg")) {
        $field = switch ($col) { "name" { "Name" } "chg" { "Change" } default { "Price" } }
        $script:ecoGrid.Columns[$col].HeaderCell.SortGlyphDirection =
            $(if ($script:ecoSortField -eq $field) {
                if ($script:ecoSortAsc) { [System.Windows.Forms.SortOrder]::Ascending } else { [System.Windows.Forms.SortOrder]::Descending }
            } else { [System.Windows.Forms.SortOrder]::None })
    }
    $script:ecoGrid.ResumeLayout()
    if ($script:ecoIconQueue.Count -gt 0) { $script:ecoIconTimer.Start() } else { $script:ecoIconTimer.Stop() }
    $script:ecoStatus.Text = "更新于 {0:HH:mm:ss} · {1} · {2} 项 · 1 神圣 = {3:N1} 混沌 / {4:N1} 崇高 · poe.ninja" -f `
        $script:ecoLastOk, $script:ecoCategory, $script:ecoGrid.Rows.Count, $script:ecoChaosPerDiv, $script:ecoExaltedPerDiv
}

function Sync-CurrencyPrices($res) {
    # Reuse the Currency response. Never take the conversion rate from a different category.
    if ($res.ChaosPerDiv -le 0 -or !$res.Rows.Count -or !($res.Rows | Where-Object { $_.Id -eq 'chaos' -and $_.Divine -gt 0 })) {
        throw 'Currency rates unavailable'
    }
    $script:chaosPerDiv=[double]$res.ChaosPerDiv
    foreach ($item in $script:db.Values) {
        $item.Chaos=[math]::Round($item.Divine*$script:chaosPerDiv,7)
    }
    $added=$false
    foreach ($row in $res.Rows) {
        if (!$row.Name -or $row.Divine -le 0) {continue}
        $key=$row.Name.ToLowerInvariant()
        if (!$script:db.ContainsKey($key)) {$added=$true}
        $script:db[$key]=[pscustomobject]@{Name=$row.Name;Base='Currency';Category='Currency';Divine=$row.Divine;Chaos=$row.Chaos}
    }
    $script:stashDisplayed=$null
    if ($added) { Update-RitualPool; $script:nameIndex=Build-Poe2NameIndex $script:db }
    $script:expLastSig=''
}

function Refresh-EcoData {
    if (-not $script:ecoRefreshBtn -or $script:priceJobs.ContainsKey("Economy")) { return }
    $script:ecoRefreshBtn.Enabled = $false
    $script:ecoStatus.Text = "刷新中…"
    try {
        Start-PriceWork Economy $script:economyWorker @{
            Category=$script:ecoCategory
            Url=($script:ecoApiBase + "&type=" + [uri]::EscapeDataString($script:ecoCategory))
        }
    } catch { $script:ecoRefreshBtn.Enabled=$true; throw }
}
function Set-EconomyResponse($response) {
    $res = Convert-EconomyResponse $response
    if ($script:ecoCategory -eq "Currency") { Sync-CurrencyPrices $res }
    if ($script:ecoCategory -in 'Delirium','Fragments') {
        foreach ($row in $res.Rows) {
            if ($row.Divine -le 0 -or !$row.Name) {continue}
            $key=$row.Name.ToLowerInvariant()
            if ($script:db.ContainsKey($key)) {
                $script:db[$key].Divine=$row.Divine
                $script:db[$key].Chaos=$row.Divine*$script:chaosPerDiv
            }
        }
    }
    $script:ecoRows = $res.Rows
    $script:ecoChaosPerDiv = $res.ChaosPerDiv
    $script:ecoExaltedPerDiv = $res.ExaltedPerDiv
    $script:ecoLastOk = $res.FetchedAt
    Fill-EcoList
    $script:ecoStatus.ForeColor = $C_DIM
}

function Set-EcoCategory([string]$name) {
    if (-not $name) { return }
    $script:ecoCategory = $name
    $script:ecoCatBtn.Text = $script:ecoCategory + "  ▾"
    $script:ecoRows = @()
    $script:ecoFillGen++
    $script:ecoIconQueue.Clear()
    $script:ecoGrid.Rows.Clear()
    $script:ecoStatus.Text = "加载中…"
    Save-ToolkitSettings
    Refresh-EcoData
}

# ---------- ritual ----------
function Build-RitualGroups {
    $script:ritGroups = @()
    if (-not $script:ritResults -or $script:ritResults.Count -eq 0) { return }
    $cols = $script:ritCols; $rows = $script:ritRows
    $visited = @{}
    for ($r = 0; $r -lt $rows; $r++) {
        for ($c = 0; $c -lt $cols; $c++) {
            $i = $r * $cols + $c
            if ($i -ge $script:ritResults.Count) { continue }
            if ($visited.ContainsKey($i)) { continue }
            $name = [string]$script:ritResults[$i].Name
            if (-not $name) { $visited[$i] = $true; continue }
            $stack = New-Object System.Collections.Stack
            $stack.Push(@($c, $r))
            $cells = New-Object System.Collections.ArrayList
            while ($stack.Count -gt 0) {
                $pair = $stack.Pop()
                $cc = [int]$pair[0]; $rr = [int]$pair[1]
                $ii = $rr * $cols + $cc
                if ($visited.ContainsKey($ii)) { continue }
                if ($ii -ge $script:ritResults.Count) { continue }
                if ([string]$script:ritResults[$ii].Name -ne $name) { continue }
                $visited[$ii] = $true
                [void]$cells.Add(@($cc, $rr))
                foreach ($d in @(@(1,0), @(-1,0), @(0,1), @(0,-1))) {
                    $nc = $cc + [int]$d[0]; $nr = $rr + [int]$d[1]
                    if ($nc -ge 0 -and $nc -lt $cols -and $nr -ge 0 -and $nr -lt $rows) {
                        $ni = $nr * $cols + $nc
                        if (-not $visited.ContainsKey($ni) -and $ni -lt $script:ritResults.Count -and [string]$script:ritResults[$ni].Name -eq $name) {
                            $stack.Push(@($nc, $nr))
                        }
                    }
                }
            }
            if ($cells.Count -eq 0) { continue }
            $c0 = $cols; $c1 = 0; $r0 = $rows; $r1 = 0
            foreach ($cell in $cells) {
                if ($cell[0] -lt $c0) { $c0 = $cell[0] }
                if ($cell[0] -gt $c1) { $c1 = $cell[0] }
                if ($cell[1] -lt $r0) { $r0 = $cell[1] }
                if ($cell[1] -gt $r1) { $r1 = $cell[1] }
            }
            $i0 = $r0 * $cols + $c0
            $script:ritGroups += [pscustomobject]@{ Name = $name; Price = $script:ritResults[$i0].Price; C0 = [int]$c0; C1 = [int]$c1; R0 = [int]$r0; R1 = [int]$r1; Cells = [int]$cells.Count }
        }
    }
    if ($script:ritGroups.Count -gt 1) {
        $merged = New-Object System.Collections.ArrayList
        foreach ($g in $script:ritGroups) {
            $hit = $null
            foreach ($m in $merged) {
                # merge only when bounding boxes overlap (e.g. an OCR misread inside one multi-cell item)
                if ($g.C0 -le $m.C1 -and $m.C0 -le $g.C1 -and $g.R0 -le $m.R1 -and $m.R0 -le $g.R1) { $hit = $m; break }
            }
            if ($hit) {
                if ($g.C0 -lt $hit.C0) { $hit.C0 = $g.C0 }
                if ($g.C1 -gt $hit.C1) { $hit.C1 = $g.C1 }
                if ($g.R0 -lt $hit.R0) { $hit.R0 = $g.R0 }
                if ($g.R1 -gt $hit.R1) { $hit.R1 = $g.R1 }
                $total = [int]$hit.Cells + [int]$g.Cells
                if (([int]$g.Cells -gt [int]$hit.Cells) -or (-not $hit.Price -and $g.Price)) {
                    $hit.Name = $g.Name; $hit.Price = $g.Price
                }
                $hit.Cells = $total
            } else { [void]$merged.Add($g) }
        }
        $script:ritGroups = @($merged)
    }
}

function Show-RitualOverlay {
    if (-not $script:ritRect -or -not $script:ritGroups -or $script:ritGroups.Count -eq 0) { $script:ritOverlay.Hide(); return }
    if (!$script:ritOverlay.Bounds.Equals($script:ritRect)) { $script:ritOverlay.Bounds = $script:ritRect }
    if (-not $script:ritOverlay.Visible) { $script:ritOverlay.Show() }
    $script:ritOverlay.Invalidate()
}
function Hide-RitualOverlay { $script:ritOverlay.Hide() }

function Start-RitualCalibration {
    $script:ritCalStart = $null
    $script:ritCalRect = $null
    $script:ritCalib.Show()
    $script:ritCalib.BringToFront()
}

function Clear-Ritual {
    if ($script:ritScanning) { $script:ritCancel=$true }
    if ($script:ritJob -and !$script:ritJob.Cancelled) {
        $script:ritSig=$script:ritJob.Sig
        $script:ritJob.Cancelled=$true
    }
    Hide-RitualOverlay
    $script:ritResults = @(); $script:ritGroups = @()
    $script:ritEmptyRetries = 0; $script:ritHoverScan = $false; $script:ritRebase = $false
    # Keep the baseline so F9 stays clear until the next reroll.
    $script:ritLastSig = $null
    Set-RitStatus "已清除" $C_DIM
}

function Test-RitualCancel {
    if ($script:ritCancel) { return $true }
    try {
        $st = [int][RW.U]::GetAsyncKeyState(0x76)
        $down = (($st -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x76)
        $edge = (($st -band 0x0001) -ne 0)
        if ($edge -or ($down -and -not $script:ritF7Held)) { $script:ritCancel = $true }
        $script:ritF7Held = $down
    } catch { }
    return $script:ritCancel
}

# Manual learning must wait for each score before choosing its next tooltip.
function Wait-RitualMatch($task) {
    while (!$task.IsCompleted) {
        [Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 8
    }
    return $task.GetAwaiter().GetResult()
}

function Scan-Ritual([switch]$Automatic, $Frame = $null) {
    if ($script:ritJob) { return }
    if ($script:ritScanning -or $script:inTooltipRead) { return }
    if (-not $script:ritEnabled) { Set-RitStatus "祭坛价格检查已关闭（勾选『启用价格检查』后使用）" $C_WARN; return }
    if ($script:db.Count -eq 0) { Set-RitStatus "价格库为空，按 F10 更新" $C_WARN; return }
    $game = Get-GameWindow
    if ($game -eq [IntPtr]::Zero) { Set-RitStatus "找不到 Path of Exile 2 窗口" $C_DOWN; return }
    $library=Join-Path $root "_tools\poe2-ritual-thumbs.bin.gz"
    $script:ritScanning = $true
    $script:ritCancel = $false
    $script:ritF7Held = $true
    $scanSw = [System.Diagnostics.Stopwatch]::StartNew()
    $screen = $null
    try {
        $shot = if ($Frame) { $Frame.Shot } else { Get-GameWindowShot $game }
        if (-not $shot) { Set-RitStatus "截图失败，无法读取祭坛" $C_WARN; return }
        $screen = $shot.Bmp
        $wr = $shot.Rect
        $sw0 = $screen.Width; $sh0 = $screen.Height
        $ld = $screen.LockBits((New-Object System.Drawing.Rectangle 0, 0, $sw0, $sh0), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            if ($Frame) {
                # Borrow the confirmed watcher frame and its pinned sampling grid.
                $lum = $Frame.Luma
                $dg = $Frame.Grid
            } else {
                $lum = [TK.RitGrid]::Luma($ld.Scan0, $ld.Stride, $sw0, $sh0)
                $dg = [TK.RitGrid]::DetectGrid($lum, $sw0, $sh0)
            }
            if ($dg -and [TK.RitGrid]::IsDeferMode($ld.Scan0,$ld.Stride,$sw0,$sh0,$dg[0],$dg[1],$dg[2],$dg[3])) {
                # Keep the last clean scan. A first scan in defer mode must never move the cursor.
                if ($script:ritGroups.Count -and (Test-RitualBounds $dg $wr)) { return }
                $Automatic = $true
            }
            if (-not $dg) { Set-RitStatus "未检测到祭坛界面（FAVOURS）：请打开祭坛后按 F7 扫描" $C_WARN; return }
            $dcols = [int]$dg[4]; $drows = [int]$dg[5]
            $occ = [TK.RitGrid]::Occupancy($lum, $sw0, $sh0, [double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $dcols, $drows)
            $occStr = -join ($occ | ForEach-Object { if ($_ -ne 0) { '1' } else { '0' } })
            $sig0 = [TK.RitGrid]::CellSig($ld.Scan0, $ld.Stride, $sw0, $sh0, [double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $dcols, $drows)
            $task = [TK.RitIcons]::ScanGridAsync($ld.Scan0, $ld.Stride, $sw0, $sh0, [double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $dcols, $drows, $occStr, $true, $library)
        } finally { $screen.UnlockBits($ld) }
        $job=@{Task=$task;Sig=$sig0;Grid=$dg;Window=$wr;Game=$game;Clock=$scanSw;Occupied=$occStr;Language=$script:Language}
        $script:ritLearnLog = ""
        if ($Automatic) {
            $script:ritJob=$job
            $script:ritConfirmPending=$true
            return
        }
        $out=Wait-RitualMatch $task
        if ($script:ritCancel -or $script:ocrClosing) {return}
        $dx = $wr.Left + [int][Math]::Round([double]$dg[0])
        $dy = $wr.Top + [int][Math]::Round([double]$dg[1])
        $dw = [int][Math]::Round([double]$dg[2] * $dcols)
        $dh = [int][Math]::Round([double]$dg[3] * $drows)
        # auto-learn icon art variants for low-confidence blocks: hover the block, read the name from the
        # tooltip, learn its true footprint, persist the thumbnail and re-scan (one block per re-scan so the
        # greedy layout is recomputed with the new template)
        $origin = [Windows.Forms.Cursor]::Position
        $lastMove = $null
        try {
            $fgOk = $false
            try { $fgOk = ([RW.U]::GetForegroundWindow() -eq $game) } catch { $fgOk = $false }
            $triedL = @{}
            for ($pass = 0; !$Automatic -and $pass -lt 8 -and $fgOk; $pass++) {
                $pick = $null
                foreach ($ln in ($out -split "`r?`n")) {
                    if (-not $ln) { continue }
                    $p = $ln -split ','
                    if ($p.Count -lt 6) { continue }
                    $sc = 0.0
                    try { $sc = [double]::Parse([string]$p[5], [System.Globalization.CultureInfo]::InvariantCulture) } catch { continue }
                    if ($sc -ge 0.62) { continue }
                    $keyL = ("{0},{1},{2},{3}" -f $p[0], $p[1], $p[2], $p[3])
                    if ($triedL.ContainsKey($keyL)) { continue }
                    $triedL[$keyL] = $true
                    $pick = @([int]$p[0], [int]$p[1])
                    break
                }
                if (-not $pick) { break }
                $c0 = $pick[0]; $r0 = $pick[1]
                $hx = [int]($dx + ($c0 + 0.5) * [double]$dg[2])
                $hy = [int]($dy + ($r0 + 0.5) * [double]$dg[3])
                if ([RW.U]::GetForegroundWindow() -ne $game) { break }
                if (!$lastMove -and [Windows.Forms.Cursor]::Position -ne $origin) { break }
                if ($lastMove -and [Windows.Forms.Cursor]::Position -ne $lastMove) { break }
                if (![RW.U]::SetCursorPos($hx, $hy)) { break }
                $lastMove = [Drawing.Point]::new($hx,$hy)
                Start-Sleep -Milliseconds 40
                if ([Windows.Forms.Cursor]::Position -ne $lastMove) { break }
                if ([RW.U]::SetCursorPos(($hx + 2), ($hy + 2))) {
                    $lastMove = [Drawing.Point]::new(($hx + 2),($hy + 2))
                }
                Start-Sleep -Milliseconds 230
                $nmL = $null
                try {
                    for ($ot = 0; $ot -lt 3 -and -not $nmL; $ot++) {
                        if ($ot -gt 0) { Start-Sleep -Milliseconds 140 }
                        $linesL = Get-TooltipOcrLines $game $hx $hy -Ritual
                        if ($linesL -and $linesL.Count -gt 0) {
                            $hitL = Find-RitualTitle $linesL $hx $hy
                            if ($hitL -and (Test-RitualPrice (Get-Price $hitL.Name))) { $nmL = [string]$hitL.Name }
                        }
                    }
                } catch { $nmL = $null }
                if ([Windows.Forms.Cursor]::Position -ne $lastMove) { break }
                if (-not $nmL) { continue }
                # the game tints the hovered item's whole block green in the grid:
                # measure the highlighted rectangle from a fresh screenshot to get its TRUE footprint
                # (icon-library sizes are sometimes wrong, e.g. "The Eternal Spark" is 2x3 in game)
                $lc = 0; $lr = 0; $fitL = $false
                try {
                    $shotL = Get-GameWindowShot $game
                    if ($shotL) {
                        $hb = $shotL.Bmp
                        try {
                            $gxL = [double]$dg[0]; $gyL = [double]$dg[1]; $cwL = [double]$dg[2]; $chL = [double]$dg[3]
                            $grn = [bool[]]::new($dcols * $drows)
                            for ($rr2 = 0; $rr2 -lt $drows; $rr2++) {
                                for ($cc2 = 0; $cc2 -lt $dcols; $cc2++) {
                                    $gn2 = 0; $nn2 = 0
                                    foreach ($fy2 in @(0.25, 0.5, 0.75)) {
                                        foreach ($fx2 in @(0.3, 0.5, 0.7)) {
                                            $px2 = [int][Math]::Floor($gxL + ($cc2 + $fx2) * $cwL)
                                            $py2 = [int][Math]::Floor($gyL + ($rr2 + $fy2) * $chL)
                                            if ($px2 -ge 0 -and $py2 -ge 0 -and $px2 -lt $hb.Width -and $py2 -lt $hb.Height) {
                                                $c2p = $hb.GetPixel($px2, $py2)
                                                $nn2++
                                                if ($c2p.G -ge ($c2p.R + 10) -and $c2p.G -ge ($c2p.B + 10) -and $c2p.G -ge 15) { $gn2++ }
                                            }
                                        }
                                    }
                                    if ($nn2 -gt 0 -and $gn2 -ge 2) { $grn[$rr2 * $dcols + $cc2] = $true }
                                }
                            }
                            if ($grn[$r0 * $dcols + $c0]) {
                                $vis2 = [bool[]]::new($dcols * $drows)
                                $st2 = New-Object System.Collections.Stack
                                $vis2[$r0 * $dcols + $c0] = $true
                                $st2.Push(@($c0, $r0))
                                $bc0 = $c0; $bc1 = $c0; $br0 = $r0; $br1 = $r0; $cnt2 = 0
                                while ($st2.Count -gt 0) {
                                    $pp2 = $st2.Pop(); $pc2 = [int]$pp2[0]; $pr2 = [int]$pp2[1]; $cnt2++
                                    if ($pc2 -lt $bc0) { $bc0 = $pc2 }; if ($pc2 -gt $bc1) { $bc1 = $pc2 }
                                    if ($pr2 -lt $br0) { $br0 = $pr2 }; if ($pr2 -gt $br1) { $br1 = $pr2 }
                                    foreach ($d2 in @(@(1,0), @(-1,0), @(0,1), @(0,-1))) {
                                        $nc2 = $pc2 + [int]$d2[0]; $nr2 = $pr2 + [int]$d2[1]
                                        if ($nc2 -ge 0 -and $nc2 -lt $dcols -and $nr2 -ge 0 -and $nr2 -lt $drows) {
                                            $ni2 = $nr2 * $dcols + $nc2
                                            if ($grn[$ni2] -and -not $vis2[$ni2]) { $vis2[$ni2] = $true; $st2.Push(@($nc2, $nr2)) }
                                        }
                                    }
                                }
                                # accept only a solid rectangle (the tooltip may cover part of the item)
                                if ($cnt2 -eq (($bc1 - $bc0 + 1) * ($br1 - $br0 + 1))) {
                                    $lc = $bc1 - $bc0 + 1; $lr = $br1 - $br0 + 1
                                    $c0 = $bc0; $r0 = $br0; $fitL = $true
                                }
                            }
                        } finally { $hb.Dispose() }
                    }
                } catch { $lc = 0; $lr = 0; $fitL = $false }
                if (-not $fitL) {
                    $fp = [TK.RitIcons]::FootprintOf($nmL)
                    if (-not $fp) { continue }
                    $fq = $fp -split ','
                    $lc = [int]$fq[0]; $lr = [int]$fq[1]
                    # only learn when the anchor is really the item's top-left (all footprint cells occupied)
                    $fitL = $true
                    if ($c0 + $lc -gt $dcols -or $r0 + $lr -gt $drows) { $fitL = $false }
                    else {
                        for ($rr = $r0; $rr -lt $r0 + $lr -and $fitL; $rr++) {
                            for ($cc = $c0; $cc -lt $c0 + $lc; $cc++) { if ($occStr[$rr * $dcols + $cc] -ne '1') { $fitL = $false; break } }
                        }
                    }
                    # the picked anchor may sit inside the item's rect (hover landed on an interior cell):
                    # look for the true top-left by walking up/left while all footprint cells stay occupied
                    if (-not $fitL) {
                        for ($ry = 0; $ry -lt $lr -and -not $fitL; $ry++) {
                            for ($rx = 0; $rx -lt $lc -and -not $fitL; $rx++) {
                                $tc = $c0 - $rx; $tr = $r0 - $ry
                                if ($tc -lt 0 -or $tr -lt 0 -or $tc + $lc -gt $dcols -or $tr + $lr -gt $drows) { continue }
                                $ok2 = $true
                                for ($rr = $tr; $rr -lt $tr + $lr -and $ok2; $rr++) {
                                    for ($cc = $tc; $cc -lt $tc + $lc; $cc++) { if ($occStr[$rr * $dcols + $cc] -ne '1') { $ok2 = $false; break } }
                                }
                                if ($ok2) { $c0 = $tc; $r0 = $tr; $fitL = $true }
                            }
                        }
                    }
                }
                if (-not $fitL) { continue }
                $ldL = $screen.LockBits((New-Object System.Drawing.Rectangle 0, 0, $sw0, $sh0), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                try { $okL = [TK.RitIcons]::LearnBlock($ldL.Scan0, $ldL.Stride, $sw0, $sh0, [double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $c0, $r0, $lc, $lr, $nmL) }
                finally { $screen.UnlockBits($ldL) }
                if ($okL -gt 0) {
                    $script:ritLearnLog += ("learned {0} {1}x{2} @ {3},{4}; " -f $nmL, $lc, $lr, $c0, $r0)
                    try { [void][TK.RitIcons]::SaveLearned((Join-Path $root "_tools\poe2-ritual-learned.bin.gz")) } catch { }
                    $ldR = $screen.LockBits((New-Object System.Drawing.Rectangle 0, 0, $sw0, $sh0), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                    try { $task = [TK.RitIcons]::ScanGridAsync($ldR.Scan0, $ldR.Stride, $sw0, $sh0, [double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $dcols, $drows, $occStr, $false, $library) }
                    finally { $screen.UnlockBits($ldR) }
                    $out=Wait-RitualMatch $task
                    if ($script:ritCancel -or $script:ocrClosing) {return}
                }
            }
        } catch { Write-KitLog "Ritual learning: $_" } finally {
            if ($lastMove -and [Windows.Forms.Cursor]::Position -eq $lastMove) {
                [Windows.Forms.Cursor]::Position = $origin
            }
        }
        if (!$script:ritCancel -and !$script:ocrClosing) { Publish-RitualMatches $job $out }
    } catch {
        if ($Automatic) { Suspend-RitualPrices }
        Set-RitStatus ("扫描失败：" + $_.Exception.Message) $C_DOWN
    } finally {
        try { if ($screen -and !$Frame) { $screen.Dispose() } } catch { }
        $script:ritScanning = $false
        if ($script:ritPoolPending -and !$script:ritJob) { Update-RitualPool }
    }
}

function Publish-RitualMatches($job,$out,[switch]$Automatic) {
    $dg=$job.Grid; $wr=$job.Window; $sig0=$job.Sig
    $dcols=[int]$dg[4]; $drows=[int]$dg[5]
    $occStr=$job.Occupied; $scanSw=$job.Clock
        Write-KitLog "Ritual blocks matched=$([TK.RitIcons]::MatchedBlocks) reused=$([TK.RitIcons]::ReusedBlocks) elapsedMs=$($scanSw.ElapsedMilliseconds)"
    $dx = $wr.Left + [int][Math]::Round([double]$dg[0])
    $dy = $wr.Top + [int][Math]::Round([double]$dg[1])
    $dw = [int][Math]::Round([double]$dg[2] * $dcols)
    $dh = [int][Math]::Round([double]$dg[3] * $drows)
    $script:ritRect = New-Object System.Drawing.Rectangle $dx, $dy, $dw, $dh
    $script:ritCols = $dcols; $script:ritRows = $drows
    $script:ritGeo = @([double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $dcols, $drows)
    $script:ritSig = $sig0
    $script:ritLastSig = $null
    $script:ritRebase = $false
    try { $script:ritPosInfo.Text = "祭坛区域已识别" } catch { }
    $nCells = $dcols * $drows
    $script:ritResults = @()
    for ($i = 0; $i -lt $nCells; $i++) { $script:ritResults += [pscustomobject]@{ Name = ""; Price = $null } }
    $groups = New-Object System.Collections.ArrayList
    foreach ($ln in ($out -split "`r?`n")) {
        if (-not $ln) { continue }
        $p = $ln -split ','
        if ($p.Count -lt 6) { continue }
        $c0 = [int]$p[0]; $r0 = [int]$p[1]; $c1 = [int]$p[2]; $r1 = [int]$p[3]
        $nm = [string]$p[4].Trim()
        $price = Get-Price $nm
        if (!(Test-RitualPrice $price) -or [double]$p[5] -lt 0.50) {
            Write-KitLog "Ritual skipped $nm at $c0,$r0 score=$($p[5])" "rit-skip-$c0-$r0" 10
            continue
        }
        $disp = [string]$price.Name
        for ($rr = $r0; $rr -le $r1; $rr++) {
            for ($cc = $c0; $cc -le $c1; $cc++) {
                $ii = $rr * $dcols + $cc
                if ($ii -ge 0 -and $ii -lt $nCells) { $script:ritResults[$ii] = [pscustomobject]@{ Name = $disp; Price = $price } }
            }
        }
        [void]$groups.Add([pscustomobject]@{ Name = $disp; Price = $price; C0 = $c0; C1 = $c1; R0 = $r0; R1 = $r1; Cells = [int](($c1 - $c0 + 1) * ($r1 - $r0 + 1)); Score = [double]$p[5] })
    }
    $script:ritGroups = @($groups)
    if (!$groups.Count) { Hide-RitualOverlay }
    if ($Automatic) { Update-RitualRetry $groups.Count $occStr }
    if ($env:POE2_RITUAL_DUMP) {
        try {
            $dl = New-Object System.Collections.ArrayList
            [void]$dl.Add(("GRID {0},{1} cw={2:F1} ch={3:F1} cols={4} rows={5}" -f $dx, $dy, ($dw / [double]$dcols), ($dh / [double]$drows), $dcols, $drows))
            for ($rr = 0; $rr -lt $drows; $rr++) {
                for ($cc = 0; $cc -lt $dcols; $cc++) {
                    $t = $script:ritResults[$rr * $dcols + $cc]
                    if ($t -and $t.Name) { [void]$dl.Add(("CELL {0},{1} {2}" -f $cc, $rr, $t.Name)) }
                }
            }
            foreach ($g in $script:ritGroups) { [void]$dl.Add(("GROUP {0} | {1} | C{2}-{3} R{4}-{5} cells={6} score={7}" -f $g.Name, $g.Price, $g.C0, $g.C1, $g.R0, $g.R1, $g.Cells, $g.Score)) }
            [void]$dl.Add(("MASK " + $occStr))
            Set-Content -LiteralPath (Join-Path $root "_t\ritual_dump.txt") -Value $dl -Encoding UTF8
        } catch { }
    }
    $known = (@($script:ritGroups | Where-Object { $_.Price })).Count
    $stL = ("扫描完成：{0}/{1} 件有价格 · {2:F2} 秒（图标识别，不悬停）" -f $known, $script:ritGroups.Count, $scanSw.Elapsed.TotalSeconds)
    if ($script:ritLearnLog) { $stL += (" · 新图标: " + $script:ritLearnLog) }
    Set-RitStatus $stL $C_UP
    if ($script:ritEnabled -and $script:ritGroups.Count) { Show-RitualOverlay }
}

# Only publish against a current, matching watcher frame. A cancelled job
# still owns the matcher until it finishes, so there is never a second writer.
function Receive-RitualMatch($signature,$frame) {
    $job=$script:ritJob
    if (!$job) {return}
    if (!$job.Cancelled) {
        if (!$signature -or $job.Sig.Length -ne $signature.Length -or
            $job.Window -ne $frame.Shot.Rect -or $job.Language -ne $script:Language) {
            $job.Cancelled=$true
        } else {
            $diff=[TK.RitGrid]::SigDiff($job.Sig,$signature)
            if ($diff[0] -or $diff[1]) { $job.Cancelled=$true }
        }
    }
    if (!$job.Task.IsCompleted) { $script:ritConfirmPending=$true; return }
    $script:ritJob=$null
    try {
        $out=$job.Task.GetAwaiter().GetResult()
        if (!$job.Cancelled -and $script:ritEnabled -and !$script:ocrClosing) {
            Publish-RitualMatches $job $out -Automatic
        }
    } catch {
        Write-KitLog "Ritual icon matching failed: $_"
        if (!$job.Cancelled) {
            Suspend-RitualPrices
            if (![TK.RitIcons]::Count()) { Set-RitStatus ("图标库加载失败：" + [TK.RitIcons]::LastError()) $C_DOWN }
        }
    } finally {
        if ($script:ritPoolPending) { Update-RitualPool }
    }
}

function Scan-RitualHover {
    if ($script:ritJob) {return}
    if ($script:ritScanning) { return }
    if (-not $script:ritEnabled) { Set-RitStatus "祭坛价格检查已关闭（勾选『启用价格检查』后使用）" $C_WARN; return }
    if ($script:db.Count -eq 0) { Set-RitStatus "价格库为空，按 F10 更新" $C_WARN; return }
    $game = Get-GameWindow
    if ($game -eq [IntPtr]::Zero) { Set-RitStatus "找不到 Path of Exile 2 窗口" $C_DOWN; return }
    $script:ritScanning = $true
    $script:ritCancel = $false
    try { $script:ritF7Held = ((([int][RW.U]::GetAsyncKeyState(0x76) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x76)) } catch { $script:ritF7Held = $false }
    $scanSw = [System.Diagnostics.Stopwatch]::StartNew()
    $prof = @{ Ocr = 0; Fb = 0 }
    $oldCur = $null; $screen = $null; $wr = New-Object RW.RECT
    try {
        [void][RW.U]::SetForegroundWindow($game)
        Start-Sleep -Milliseconds 220
        try { $oldCur = [System.Windows.Forms.Cursor]::Position } catch { }
        # auto-detect the ritual grid from the captured frame (retry while the window is still animating)
        $occ = $null; $dg = $null; $sig0 = $null
        for ($att = 0; $att -lt 3 -and -not $dg; $att++) {
            if ($screen) { try { $screen.Dispose() } catch { }; $screen = $null }
            try {
                if ([RW.U]::GetWindowRect($game, [ref]$wr)) {
                    # park the cursor away from the grid so no tooltip/hover box pollutes the capture
                    try { [void][RW.U]::SetCursorPos(($wr.Right - 12), ($wr.Bottom - 12)) } catch { }
                    Start-Sleep -Milliseconds 170
                    $gw = $wr.Right - $wr.Left; $gh = $wr.Bottom - $wr.Top
                    $screen = New-Object System.Drawing.Bitmap ($gw, $gh)
                    $sg = [System.Drawing.Graphics]::FromImage($screen)
                    $hdc = $sg.GetHdc()
                    $okR = [RW.U]::PrintWindow($game, $hdc, 2)
                    $sg.ReleaseHdc($hdc); $sg.Dispose()
                    if (-not $okR) {
                        try {
                            $sg2 = [System.Drawing.Graphics]::FromImage($screen)
                            try { $sg2.CopyFromScreen($wr.Left, $wr.Top, 0, 0, (New-Object System.Drawing.Size $gw, $gh)) } finally { $sg2.Dispose() }
                        } catch { }
                    }
                }
            } catch { $screen = $null }
            if ($screen) {
                try {
                    $sw0 = $screen.Width; $sh0 = $screen.Height
                    $ld = $screen.LockBits((New-Object System.Drawing.Rectangle 0, 0, $sw0, $sh0), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                    try {
                        $lum = [TK.RitGrid]::Luma($ld.Scan0, $ld.Stride, $sw0, $sh0)
                        $dg = [TK.RitGrid]::DetectGrid($lum, $sw0, $sh0)
                        if ($dg) { $sig0 = [TK.RitGrid]::CellSig($ld.Scan0, $ld.Stride, $sw0, $sh0, [double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], [int]$dg[4], [int]$dg[5]) }
                    } finally { $screen.UnlockBits($ld) }
                    if ($dg) {
                        $dcols = [int]$dg[4]; $drows = [int]$dg[5]
                        $dx = $wr.Left + [int][Math]::Round($dg[0])
                        $dy = $wr.Top + [int][Math]::Round($dg[1])
                        $dw = [int][Math]::Round($dg[2] * $dcols)
                        $dh = [int][Math]::Round($dg[3] * $drows)
                        $script:ritRect = New-Object System.Drawing.Rectangle $dx, $dy, $dw, $dh
                        $script:ritCols = $dcols; $script:ritRows = $drows
                        $script:ritGeo = @([double]$dg[0], [double]$dg[1], [double]$dg[2], [double]$dg[3], $dcols, $drows)
                        $script:ritSig = $sig0
                        $script:ritLastSig = $null
                        $script:ritRebase = $false
                        try { $script:ritPosInfo.Text = "祭坛区域已识别" } catch { }
                        try { Save-ToolkitSettings } catch { }
                        $occ = [TK.RitGrid]::Occupancy($lum, $sw0, $sh0, $dg[0], $dg[1], $dg[2], $dg[3], $dcols, $drows)
                    }
                } catch { $dg = $null; $occ = $null }
            }
            if (-not $dg -and $att -lt 2) { Start-Sleep -Milliseconds 400 }
        }
        if (-not $dg) {
            Set-RitStatus "未检测到祭坛界面（FAVOURS）：请打开祭坛后按 F7 扫描" $C_WARN
            return
        }
        if (Test-RitualCancel) { Set-RitStatus "已停止扫描" $C_WARN; return }
        $rect = $script:ritRect
        $cw = $rect.Width / [double]$script:ritCols
        $ch = $rect.Height / [double]$script:ritRows
        # baseline capture of the grid (cursor is parked away, no hover highlight / tooltip)
        $baseBmp = $null
        try {
            if ($screen) {
                $bBox = New-Object System.Drawing.Rectangle ([int]($rect.X - $wr.Left)), ([int]($rect.Y - $wr.Top)), ([int]$rect.Width), ([int]$rect.Height)
                $baseBmp = $screen.Clone($bBox, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            }
        } catch { if ($baseBmp) { try { $baseBmp.Dispose() } catch { } }; $baseBmp = $null }
        $script:ritResults = @()
        $script:ritGroups = @()
        $nCells = $script:ritCols * $script:ritRows
        for ($i = 0; $i -lt $nCells; $i++) { $script:ritResults += [pscustomobject]@{ Name = ""; Price = $null } }
        $assigned = New-Object 'bool[]' $nCells
        $items = New-Object System.Collections.ArrayList
        $greenThr = 0.06
        $failStreak = 0; $ritGone = $false
        $useOcr = $false
        if (Get-Command Find-Poe2ItemInLines -ErrorAction SilentlyContinue) {
            try { $useOcr = ($script:Language -ne 'en' -or (Initialize-Poe2Ocr)) } catch { $useOcr = $false }
        }
        Hide-RitualOverlay
        if ($script:form.Visible -and $script:form.Left -gt -10000 -and $script:form.Top -gt -10000) { $script:formPosLeft = $script:form.Left; $script:formPosTop = $script:form.Top }
        try { $script:form.Hide() } catch { }
        for ($r = 0; $r -lt $script:ritRows; $r++) {
            if (Test-RitualCancel) { break }
            for ($c = 0; $c -lt $script:ritCols; $c++) {
                if (Test-RitualCancel) { break }
                $i = $r * $script:ritCols + $c
                if ($assigned[$i]) { continue }
                $x = [int]($rect.X + $c * $cw + $cw / 2)
                $y = [int]($rect.Y + $r * $ch + $ch / 2)
                if ($occ) {
                    if ($occ[$i] -eq 0) { continue }
                } elseif ($screen) {
                    $std = Get-CellStd $screen $x $y ([int]$cw) ([int]$ch) $wr.Left $wr.Top
                    if ($std -ge 0 -and $std -lt 14) { continue }
                }
                $hx = $x + 2; $hy = $y + 2
                [void][RW.U]::SetCursorPos($x, $y)
                Start-Sleep -Milliseconds 15
                [void][RW.U]::SetCursorPos($hx, $hy)
                Start-Sleep -Milliseconds 70
                $nm = $null; $price = $null
                if ($useOcr -and $script:nameIndex) {
                    try {
                        for ($ot = 0; $ot -lt 2 -and -not $nm; $ot++) {
                            if (Test-RitualCancel) { break }
                            if ($ot -gt 0) { Start-Sleep -Milliseconds 60 }
                            $lines = Get-TooltipOcrLines $game $hx $hy -Ritual
                            if ($lines -and $lines.Count -gt 0) {
                                $hit = Find-RitualTitle $lines $hx $hy
                                if ($hit -and (Test-RitualPrice (Get-Price $hit.Name))) {
                                    $price = Get-Price $hit.Name
                                    if ($script:db.ContainsKey($hit.Name)) { $nm = [string]$script:db[$hit.Name].Name } else { $nm = [string]$hit.Name }
                                }
                            }
                        }
                    } catch { $nm = $null }
                }
                if (Test-RitualCancel) { break }
                if ($nm) { $prof.Ocr++ } else {
                    $txt = $null
                    for ($try = 0; $try -lt 2 -and -not $txt; $try++) {
                        if (Test-RitualCancel) { break }
                        if ($try -eq 0) { $px = $x; $py = $y } else { $px = $x + [int]($cw * 0.2); $py = $y + [int]($ch * 0.2) }
                        [void][RW.U]::SetCursorPos($px, $py)
                        Start-Sleep -Milliseconds 40
                        [void][RW.U]::SetCursorPos(($px + 2), ($py + 2))
                        Start-Sleep -Milliseconds 140
                        try { [System.Windows.Forms.Clipboard]::Clear() } catch { }
                        Start-Sleep -Milliseconds 20
                        [RW.U]::keybd_event(0x11, 0, 0, [IntPtr]::Zero)
                        Start-Sleep -Milliseconds 15
                        [RW.U]::keybd_event(0x43, 0, 0, [IntPtr]::Zero)
                        Start-Sleep -Milliseconds 20
                        [RW.U]::keybd_event(0x43, 0, 2, [IntPtr]::Zero)
                        [RW.U]::keybd_event(0x11, 0, 2, [IntPtr]::Zero)
                        $pollSw = [System.Diagnostics.Stopwatch]::StartNew()
                        while ($pollSw.ElapsedMilliseconds -lt 450) {
                            if (Test-RitualCancel) { break }
                            try { $txt = [System.Windows.Forms.Clipboard]::GetText() } catch { }
                            if ($txt) { break }
                            Start-Sleep -Milliseconds 20
                        }
                    }
                    if ($txt) { $nm = Get-ItemNameFromText $txt; if ($nm) { $price = Get-Price $nm } }
                    if (!(Test-RitualPrice $price)) { $nm=$null; $price=$null }
                    if ($nm) { $prof.Fb++ }
                }
                if (Test-RitualCancel) { break }
                if (-not $nm) { $failStreak++ } else { $failStreak = 0 }
                if ($failStreak -ge 3) { $script:ritCancel = $true; $ritGone = $true; break }
                # item bounds = cells whose pixels turned into the game's green hover highlight vs. baseline
                $bC0 = $c; $bC1 = $c; $bR0 = $r; $bR1 = $r
                try {
                    $gr = $null
                    $gs = Get-GameWindowShot $game
                    if ($gs) {
                        try {
                            $gBox = New-Object System.Drawing.Rectangle ([int]($rect.X - $gs.Rect.Left)), ([int]($rect.Y - $gs.Rect.Top)), ([int]$rect.Width), ([int]$rect.Height)
                            $gr = $gs.Bmp.Clone($gBox, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                        } finally { $gs.Bmp.Dispose() }
                    }
                    $gld = $gr.LockBits((New-Object System.Drawing.Rectangle 0, 0, $gr.Width, $gr.Height), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                    try {
                        if ($baseBmp) {
                            $bld = $baseBmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $baseBmp.Width, $baseBmp.Height), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                            try { $gfr = [TK.RitGrid]::HoverCells($bld.Scan0, $bld.Stride, $gld.Scan0, $gld.Stride, $gr.Width, $gr.Height, $cw, $ch, $script:ritCols, $script:ritRows) }
                            finally { $baseBmp.UnlockBits($bld) }
                        } else {
                            $gfr = [TK.RitGrid]::GreenCells($gld.Scan0, $gld.Stride, $gr.Width, $gr.Height, $cw, $ch, $script:ritCols, $script:ritRows)
                        }
                    } finally { $gr.UnlockBits($gld) }
                    $gr.Dispose()
                    if ($gfr -and $gfr[$i] -ge $greenThr) {
                        $good = New-Object 'bool[]' $nCells
                        for ($k = 0; $k -lt $nCells; $k++) { if ($gfr[$k] -ge $greenThr) { $good[$k] = $true } }
                        $seen = New-Object 'bool[]' $nCells
                        $stack = New-Object System.Collections.Stack
                        $stack.Push($i); $seen[$i] = $true
                        $gc0 = $c; $gc1 = $c; $gr0 = $r; $gr1 = $r; $gn = 0
                        while ($stack.Count -gt 0) {
                            $k = [int]$stack.Pop(); $gn++
                            $kc = $k % $script:ritCols; $kr = [int][Math]::Floor($k / $script:ritCols)
                            if ($kc -lt $gc0) { $gc0 = $kc }
                            if ($kc -gt $gc1) { $gc1 = $kc }
                            if ($kr -lt $gr0) { $gr0 = $kr }
                            if ($kr -gt $gr1) { $gr1 = $kr }
                            if ($kc + 1 -lt $script:ritCols) { $nk = $k + 1; if ($good[$nk] -and -not $seen[$nk]) { $seen[$nk] = $true; $stack.Push($nk) } }
                            if ($kc - 1 -ge 0) { $nk = $k - 1; if ($good[$nk] -and -not $seen[$nk]) { $seen[$nk] = $true; $stack.Push($nk) } }
                            if ($kr + 1 -lt $script:ritRows) { $nk = $k + $script:ritCols; if ($good[$nk] -and -not $seen[$nk]) { $seen[$nk] = $true; $stack.Push($nk) } }
                            if ($kr - 1 -ge 0) { $nk = $k - $script:ritCols; if ($good[$nk] -and -not $seen[$nk]) { $seen[$nk] = $true; $stack.Push($nk) } }
                            }
                        if ($gn -gt 0 -and $gn -le 48 -and $gc1 -ge $gc0 -and $gr1 -ge $gr0) {
                            $bC0 = $gc0; $bC1 = $gc1; $bR0 = $gr0; $bR1 = $gr1
                        }
                    }
                } catch { }
                [void]$items.Add([pscustomobject]@{ Name = $nm; Price = $price; C0 = [int]$bC0; C1 = [int]$bC1; R0 = [int]$bR0; R1 = [int]$bR1 })
                for ($ar = $bR0; $ar -le $bR1; $ar++) {
                    for ($ac = $bC0; $ac -le $bC1; $ac++) {
                        $ai = $ar * $script:ritCols + $ac
                        $assigned[$ai] = $true
                        if (-not $script:ritResults[$ai].Name) { $script:ritResults[$ai] = [pscustomobject]@{ Name = $nm; Price = $price } }
                    }
                }
            }
        }
        # drop items whose bounds are fully inside a larger item (stale duplicate from a failed highlight read), and dedupe identical bounds
        $ordered = @($items | Sort-Object @{ Expression = { (($_.C1 - $_.C0 + 1) * ($_.R1 - $_.R0 + 1)) }; Descending = $true })
        $kept = New-Object System.Collections.ArrayList
        foreach ($it in $ordered) {
            $inside = $false
            foreach ($k in $kept) {
                if ($it.C0 -ge $k.C0 -and $it.C1 -le $k.C1 -and $it.R0 -ge $k.R0 -and $it.R1 -le $k.R1) {
                    $same = ($it.C0 -eq $k.C0 -and $it.C1 -eq $k.C1 -and $it.R0 -eq $k.R0 -and $it.R1 -eq $k.R1)
                    if (-not $same -or -not $it.Price -or $k.Price) { $inside = $true }
                    elseif (-not $k.Price -and $it.Price) {
                        $k.Name = $it.Name; $k.Price = $it.Price; $inside = $true
                    }
                    if ($inside) { break }
                }
            }
            if (-not $inside) { [void]$kept.Add($it) }
        }
        $script:ritGroups = @($kept | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Price = $_.Price; C0 = [int]$_.C0; C1 = [int]$_.C1; R0 = [int]$_.R0; R1 = [int]$_.R1; Cells = [int](($_.C1 - $_.C0 + 1) * ($_.R1 - $_.R0 + 1)) } })
        if ($env:POE2_RITUAL_DUMP) {
            try {
                $dl2 = New-Object System.Collections.ArrayList
                foreach ($it in $ordered) { [void]$dl2.Add(("RAW {0} | {1} | C{2}-{3} R{4}-{5}" -f $it.Name, $it.Price, $it.C0, $it.C1, $it.R0, $it.R1)) }
                Add-Content -LiteralPath (Join-Path $root "_t\ritual_dump.txt") -Value ("--- RAW ---") -Encoding UTF8
                Add-Content -LiteralPath (Join-Path $root "_t\ritual_dump.txt") -Value $dl2 -Encoding UTF8
            } catch { }
        }
        if ($env:POE2_RITUAL_DUMP) {
            try {
                $dl = New-Object System.Collections.ArrayList
                [void]$dl.Add(("GRID {0},{1} cw={2:F1} ch={3:F1} cols={4} rows={5}" -f $rect.X, $rect.Y, $cw, $ch, $script:ritCols, $script:ritRows))
                for ($rr = 0; $rr -lt $script:ritRows; $rr++) {
                    for ($cc = 0; $cc -lt $script:ritCols; $cc++) {
                        $t = $script:ritResults[$rr * $script:ritCols + $cc]
                        if ($t -and $t.Name) { [void]$dl.Add(("CELL {0},{1} {2}" -f $cc, $rr, $t.Name)) }
                    }
                }
                foreach ($g in $script:ritGroups) { [void]$dl.Add(("GROUP {0} | {1} | C{2}-{3} R{4}-{5} cells={6}" -f $g.Name, $g.Price, $g.C0, $g.C1, $g.R0, $g.R1, $g.Cells)) }
                Set-Content -LiteralPath (Join-Path $root "_t\ritual_dump.txt") -Value $dl -Encoding UTF8
            } catch { }
        }
        $known = (@($script:ritGroups | Where-Object { $_.Price })).Count
        if ($ritGone) {
            Set-RitStatus ("连续读取失败，已停止扫描：祭坛界面可能已关闭（已处理 {0} 件 · {1:N1} 秒）" -f $items.Count, $scanSw.Elapsed.TotalSeconds) $C_WARN
        } elseif ($script:ritCancel) {
            Set-RitStatus ("已停止扫描：已处理 {0} 件 · {1:N1} 秒" -f $items.Count, $scanSw.Elapsed.TotalSeconds) $C_WARN
        } else {
            Set-RitStatus ("扫描完成：{0}/{1} 件有价格 · {2:N1} 秒" -f $known, $script:ritGroups.Count, $scanSw.Elapsed.TotalSeconds) $C_UP
        }
    } catch {
        Set-RitStatus ("扫描失败：" + $_.Exception.Message) $C_DOWN
    } finally {
        try { if ($screen) { $screen.Dispose() } } catch { }
        try { if ($baseBmp) { $baseBmp.Dispose() } } catch { }
        try { if ($oldCur) { [System.Windows.Forms.Cursor]::Position = $oldCur } } catch { }
        try { if (-not $script:form.Visible) { $script:form.Show() } } catch { try { $script:form.Visible = $true } catch { } }
        try { if ($script:ritEnabled -and $script:ritGroups -and $script:ritGroups.Count -gt 0) { Show-RitualOverlay } } catch { }
        $script:ritScanning = $false
    }
}

function Update-RitualRewards([double[]]$sigNow, [bool]$defMode, $frame = $null) {
    # Require two matching frames. Never compare arrays from different layouts.
    $prev = $script:ritLastSig
    $script:ritLastSig = $sigNow
    if ($defMode) { $script:ritLastSig = $null; return }
    if (!$prev -or $prev.Length -ne $sigNow.Length) { $script:ritConfirmPending = $true; return }
    $delta = [TK.RitGrid]::SigDiff($prev,$sigNow)
    if ($delta[0] + $delta[1] + $delta[2] -ne 0) {
        # Keep the last complete overlay while animations settle.
        $script:ritConfirmPending = $true
        return
    }

    $baseline = $script:ritSig
    if ($baseline -and $baseline.Length -eq $sigNow.Length -and !$script:ritRebase) {
        $diff = [TK.RitGrid]::SigDiff($baseline,$sigNow)
        $removed = $diff[0]
        $replaced = $diff[1]
        if ($diff[2] -gt 0 -and !$replaced) { return }
        if (!$replaced) {
            if (!$removed) { return }
            # Purchasing or deferring removes labels without running another scan.
            $gone = [Collections.Generic.HashSet[int]]::new()
            for ($i=0; $i -lt $removed; $i++) { [void]$gone.Add($diff[3+$i]) }
            $script:ritGroups = @(foreach ($grp in $script:ritGroups) {
                $hit = $false
                for ($r=$grp.R0; $r -le $grp.R1 -and !$hit; $r++) {
                    for ($c=$grp.C0; $c -le $grp.C1; $c++) {
                        if ($gone.Contains($r*$script:ritCols+$c)) { $hit=$true; break }
                    }
                }
                if (!$hit) { $grp }
            })
            $script:ritSig = $sigNow
            if ($script:ritGroups.Count) { Show-RitualOverlay } else { Hide-RitualOverlay }
            return
        }
    }
    if (!$script:ritRebase) { $script:ritEmptyRetries = 0 }
    # Opening, rerolling (even a small grid), or changing layouts needs new prices.
    if (!$script:db.Count) { return }
    $script:ritLastSig = $null
    Scan-Ritual -Automatic -Frame $frame
}

function Update-RitualRetry([int]$count, [string]$occupied) {
    if ($count) { $script:ritEmptyRetries = 0; return }
    if ($script:ritEmptyRetries -ge 2) { return }
    $script:ritEmptyRetries++
    $script:ritRebase = $true
    Write-KitLog "Ritual empty result, retry $script:ritEmptyRetries occupied=$($occupied.Replace('0','').Length)"
}

function Update-RitualFrame($signature, [bool]$defer, [bool]$hovering, $frame = $null) {
    if ($script:ritJob) {
        Receive-RitualMatch $signature $frame
        if ($script:ritJob) {return}
    }
    if (!$signature -or $defer) { $script:ritLastSig = $null; return }
    # Read the first stable frame even if the pointer is over an item.
    # Ignore further tooltip changes until the unobstructed grid returns.
    if ($hovering -and $script:ritSig) { $script:ritLastSig = $null; return }
    if (!$hovering -and $script:ritHoverScan) {
        $script:ritRebase = $true
        $script:ritHoverScan = $false
        $script:ritLastSig = $null
    }
    Update-RitualRewards $signature $false $frame
    if ($hovering -and $script:ritSig) { $script:ritHoverScan = $true }
}

function Test-RitualBounds($grid,$window) {
    $rect = $script:ritRect
    if (!$rect -or !$grid -or !$window) { return $false }
    $tol = [double]$grid[2] * 0.15
    return ([Math]::Abs($rect.X - $window.Left - $grid[0]) -le $tol -and
            [Math]::Abs($rect.Y - $window.Top - $grid[1]) -le $tol -and
            [Math]::Abs($rect.Right - $window.Left - $grid[0] - $grid[2]*$grid[4]) -le $tol -and
            [Math]::Abs($rect.Bottom - $window.Top - $grid[1] - $grid[3]*$grid[5]) -le $tol)
}

function Suspend-RitualPrices {
    if ($script:ritJob) { $script:ritJob.Cancelled=$true }
    Hide-RitualOverlay
    $script:ritGroups = @(); $script:ritResults = @()
    $script:ritSig = $null; $script:ritLastSig = $null
    $script:ritRebase = $false; $script:ritHoverScan = $false
    $script:ritEmptyRetries = 0
}

function Test-AutoCapture($game) {
    if (!$game -or [RW.U]::IsIconic($game)) { return $false }
    return [RW.U]::GetForegroundWindow() -in @($game,$script:form.Handle,$script:wellOverlay.Handle)
}

$script:nextStashCheck = [datetime]::MinValue
function Update-RitualWatch([switch]$Scheduled) {
    $script:ritConfirmPending = $false
    if ($script:ritJob -and ($script:ritJob.Cancelled -or !$script:ritEnabled)) { Receive-RitualMatch $null $null }
    if ($script:ritScanning -or $script:inTooltipRead -or $Demo) { return }
    if (-not $script:ritEnabled) {
        if ($script:ritAltarOpen -or $script:ritOverlay.Visible) {
            $script:ritAltarOpen = $false; $script:ritEmptyRetries = 0; $script:ritHoverScan = $false; $script:ritClosedStreak = 0
            Hide-RitualOverlay
            $script:ritResults = @(); $script:ritGroups = @(); $script:ritSig = $null; $script:ritLastSig = $null
        }
    }
    $game = Get-GameWindow
    if ($script:ritJob -and $script:ritJob.Game -ne $game) { $script:ritJob.Cancelled=$true }
    if (!$game -or ($Scheduled -and !(Test-AutoCapture $game))) {
        foreach ($kind in 'Well','Expedition','Stash') { Cancel-OcrWork $kind }
        if ($script:stashAuto) { Hide-StashValueOverlay }
        if ($script:expAuto -and $script:expOverlay.Visible) { Hide-ExpeditionOverlay; $script:expLastSig='' }
        $script:nextStashCheck = [datetime]::MinValue
        if ($script:ritAltarOpen -or $script:ritOverlay.Visible) { Suspend-RitualPrices }
        $script:ritAltarOpen = $false
        Reset-WellWatch
        return
    }
    # detect the FAVOURS window by reading the game process frame (PrintWindow): works even when the game is covered
    $open = $false
    $defMode = $false
    try {
        $shot = Get-GameWindowShot $game
        if (!$shot) {Reset-WellWatch}
        if ($shot) {
            try {
                $bmp = $shot.Bmp
                # Automatic scans borrow this frame. Only this watcher disposes it.
                if ($Scheduled -and $script:stashAuto -and !$script:stashScanning -and [datetime]::UtcNow -ge $script:nextStashCheck) {
                    $script:nextStashCheck = [datetime]::UtcNow.AddMilliseconds(1500)
                    Update-StashScan $true -Frame $shot -GameHandle $game
                }
                try {
                    if ([RW.U]::GetForegroundWindow() -in @($game,$script:form.Handle,$script:wellOverlay.Handle)) {
                        Update-WellWatch $game $shot
                    } else { Reset-WellWatch }
                } catch { Reset-WellWatch; Write-KitLog "Well scan: $_" 'well-watch' 30 }
                if (!$script:ritEnabled) {return}
                $sw0 = $bmp.Width; $sh0 = $bmp.Height
                $ld = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $sw0, $sh0), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                $sigNow = $null
                $dgW = $null
                try {
                    $lum = [TK.RitGrid]::WatchLuma($ld.Scan0, $ld.Stride, $sw0, $sh0)
                    $dgW = [TK.RitGrid]::DetectGrid($lum, $sw0, $sh0)
                    $gx0 = 0.1609 * $sw0; $gy0 = 0.2465 * $sh0; $gcw = 0.0487 * $sh0; $gch = $gcw
                    if ($script:ritGeo) {
                        $gx0 = [double]$script:ritGeo[0]; $gy0 = [double]$script:ritGeo[1]; $gcw = [double]$script:ritGeo[2]; $gch = [double]$script:ritGeo[3]
                    }
                    $probe = if ($dgW) { $dgW } else { @($gx0,$gy0,$gcw,$gch) }
                    $deferActive = [TK.RitGrid]::IsDeferMode($ld.Scan0,$ld.Stride,$sw0,$sh0,$probe[0],$probe[1],$probe[2],$probe[3])
                    # Selection borders change both the grid fit and cell signatures.
                    # Keep validated prices. A shifted scan has wrong item identities
                    # and must be recomputed, not just translated onscreen.
                    if ($deferActive -and $dgW -and $script:ritGroups.Count -and !(Test-RitualBounds $dgW $shot.Rect)) {
                        Write-KitLog "Ritual rejected stale bounds $script:ritRect grid=$dgW" 'rit-bounds' 5
                        Suspend-RitualPrices
                        $script:ritGeo = $null
                    }
                    if ($deferActive -and !$script:ritJob -and $script:ritSig -and ($dgW -or [TK.RitGrid]::AltarAlive($lum,$sw0,$sh0,$gx0,$gy0,$gcw,$gch,12,$script:ritRows))) {
                        $script:ritLastSig = $null
                        $script:ritAltarOpen = $true
                        $script:ritClosedStreak = 0
                        if ($script:ritGroups.Count -and !$script:ritOverlay.Visible) { Show-RitualOverlay }
                        return
                    }
                    if ($dgW -and [int]$dgW[4] -eq 12 -and [int]$dgW[5] -ge 8 -and [int]$dgW[5] -le 10 -and [double]$dgW[2] -ge (64 * $sh0/1440) -and [double]$dgW[2] -le (76 * $sh0/1440)) {
                        $newGeo = @([double]$dgW[0], [double]$dgW[1], [double]$dgW[2], [double]$dgW[3], 12, [int]$dgW[5])
                        # Compare edges independently. Opposite edge jitter adds up in width.
                        $geoMoved = !$script:ritGeo -or !(Test-RitualBounds $newGeo $shot.Rect)
                        if ($geoMoved) {
                            $script:ritLastSig = $null
                            Write-KitLog "Ritual layout: $newGeo frame=$sw0 x $sh0" 'rit-layout' 5

                            $script:ritGeo = $newGeo
                            $script:ritCols = 12; $script:ritRows = [int]$newGeo[5]
                            $wrap = $shot.Rect
                            if ($wrap) {
                                $script:ritRect = New-Object System.Drawing.Rectangle ([int]($wrap.Left + [double]$newGeo[0])), ([int]($wrap.Top + [double]$newGeo[1])), ([int][Math]::Round([double]$newGeo[2] * 12)), ([int][Math]::Round([double]$newGeo[3] * [int]$newGeo[5]))
                            }
                            if ($script:ritSig -or $script:ritJob) { Suspend-RitualPrices }
                        }
                        $gx0 = [double]$newGeo[0]; $gy0 = [double]$newGeo[1]; $gcw = [double]$newGeo[2]; $gch = [double]$newGeo[3]
                    }
                    if ($dgW -and $script:ritGeo -and $dgW[4] -eq 12 -and $dgW[5] -eq $script:ritGeo[5] -and $dgW[2] -ge (64 * $sh0/1440) -and $dgW[2] -le (76 * $sh0/1440)) {
                        try { $sigNow = [TK.RitGrid]::CellSig($ld.Scan0, $ld.Stride, $sw0, $sh0, [double]$script:ritGeo[0], [double]$script:ritGeo[1], [double]$script:ritGeo[2], [double]$script:ritGeo[3], 12, [int]$script:ritGeo[5]) } catch { $sigNow = $null }
                    }

                } finally { $bmp.UnlockBits($ld) }
                if ($dgW) {
                    # a hover tooltip can hide part of the grid, so accept the loose match (12 cols, 8..10 rows, square cells)
                    $wc = [int]$dgW[4]; $wrw = [int]$dgW[5]; $wpt = [double]$dgW[2]
                    if ($wc -eq 12 -and $wrw -ge 8 -and $wrw -le 10 -and $wpt -ge (64 * $sh0/1440) -and $wpt -le (76 * $sh0/1440)) {
                        $open = $true
                    }
                }
                if (-not $open) {
                    # tooltip / covered grid: judge by the grid lines that stay visible in the bottom rows
                    $gridRows = if ($script:ritGeo) { [int]$script:ritGeo[5] } else { 10 }
                    if ([TK.RitGrid]::AltarAlive($lum, $sw0, $sh0, $gx0, $gy0, $gcw, $gch, 12, $gridRows)) { $open = $true }
                }
                if ($open) {
                    $script:ritClosedStreak = 0
                    if (-not $script:ritAltarOpen) {
                        $script:ritAltarOpen = $true
                        if (!$script:ritSig) { Set-RitStatus "祭坛已打开，等待奖励列表稳定后自动扫描" $C_DIM }
                    }
                    $hovering = $script:ritRect -and $script:ritRect.Contains([Windows.Forms.Cursor]::Position)
                    Update-RitualFrame $sigNow $defMode $hovering @{Shot=$shot; Luma=$lum; Grid=$script:ritGeo}
                }
            } finally { $shot.Bmp.Dispose() }
        }
    } catch { Write-KitLog "Ritual detection: $_" 'rit-detect' 20; $open = $false }
    if (!$open -and $script:ritJob) { Receive-RitualMatch $null $null }
    if (!$open -and $script:ritAltarOpen) {
        $script:ritLastSig = $null
        # hover tooltips do not hide the bottom grid lines, so only a really closed altar counts
        $script:ritClosedStreak++
        if ($script:ritClosedStreak -ge 5) {
            $script:ritClosedStreak = 0
            $script:ritAltarOpen = $false; $script:ritEmptyRetries = 0; $script:ritHoverScan = $false
            Hide-RitualOverlay
            $script:ritResults = @(); $script:ritGroups = @(); $script:ritSig = $null; $script:ritLastSig = $null
            Set-RitStatus "祭坛已关闭，已自动清除价格" $C_DIM
        }
    }
}

# ---------- expedition ----------
function Show-ExpeditionOverlay {
    if (-not $script:expRect -or -not $script:expItems -or $script:expItems.Count -eq 0) { $script:expOverlay.Hide(); return }
    $ow = [int]($script:expRect.Width + 300)
    $script:expOverlay.SetBounds($script:expRect.X, $script:expRect.Y, $ow, $script:expRect.Height)
    if (-not $script:expOverlay.Visible) { $script:expOverlay.Show() }
    $script:expOverlay.BringToFront()
    $script:expOverlay.Invalidate()
}
function Hide-ExpeditionOverlay { $script:expOverlay.Hide() }

function Start-ExpeditionCalibration {
    $script:expCalStart = $null
    $script:expCalRect = $null
    $script:expCalib.Show()
    $script:expCalib.BringToFront()
}

function Clear-Expedition {
    Cancel-OcrWork Expedition
    $script:expAuto = $false
    $script:chkExpAuto.Checked = $false
    $script:expItems = @(); $script:expLastSig = ""
    Hide-ExpeditionOverlay
    Set-ExpStatus "已清除" $C_DIM
}

function Start-ExpeditionAuto {
    # CheckedChanged performs the initial scan when enabling auto mode.
    if ($script:chkExpAuto.Checked) { Invoke-ExpeditionScan $false }
    else { $script:chkExpAuto.Checked=$true }
}

function Stop-ExpeditionAuto {
    Cancel-OcrWork Expedition
    $script:expAuto = $false
    try { $script:chkExpAuto.Checked = $false } catch { }
    $script:expCancel = $true
    Set-ExpStatus "已停止扫描/自动刷新" $C_WARN
}

# ---------- trade2 gem prices (Runeshape "Skill: X" / "Support: X" rows) ----------
function Write-KitLog([string]$msg, [string]$key = '', [int]$throttleSec = 0) {
    try {
        $dir = if ($script:settingsDirData) { [string]$script:settingsDirData } else { Split-Path -Parent $settingsPath }
        if (-not $dir) { $dir = Join-Path $env:LOCALAPPDATA 'poe2-toolkit' }
        $now = Get-Date
        if ($key -and $throttleSec -gt 0) {
            $last = $script:klogLast[$key]
            if ($last -and (($now - $last).TotalSeconds -lt $throttleSec)) { return }
            $script:klogLast[$key] = $now
        }
        $p = Join-Path $dir 'toolkit.log'
        try {
            $fi = Get-Item -LiteralPath $p -ErrorAction SilentlyContinue
            if ($fi -and $fi.Length -gt 262144) { Move-Item -LiteralPath $p -Destination ($p + '.1') -Force -ErrorAction SilentlyContinue }
        } catch { }
        [System.IO.File]::AppendAllText($p, ("[{0:yyyy-MM-dd HH:mm:ss.fff}] {1}`r`n" -f $now, (Protect-ToolkitLog $msg)), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Get-Trade2WorkerState {
    try {
        $dir = if ($script:settingsDirData) { [string]$script:settingsDirData } else { Split-Path -Parent $settingsPath }
        $p = Join-Path $dir 'trade-worker-state.json'
        if (-not (Test-Path -LiteralPath $p)) { return $null }
        $txt = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
        if (-not $txt) { return $null }
        return ($txt | ConvertFrom-Json)
    } catch { return $null }
}

function Get-Trade2CooldownRemaining {
    try {
        $st = Get-Trade2WorkerState
        if ($st -and $st.PSObject.Properties['NextAt']) {
            $rem = [double]$st.NextAt - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            if ($rem -gt 0) { return [int][Math]::Ceiling($rem) }
        }
    } catch { }
    return 0
}

function Test-Trade2WorkerRunning {
    try {
        $st = Get-Trade2WorkerState
        if ($st -and $st.PSObject.Properties['Pid']) {
            $wpid = 0; [void][int]::TryParse([string]$st.Pid, [ref]$wpid)
            if ($wpid -gt 0) {
                $pr = Get-Process -Id $wpid -ErrorAction SilentlyContinue
                if ($pr -and $pr.ProcessName -eq 'powershell') { return $true }
            }
        }
    } catch { }
    return $false
}

function Test-Trade2WorkerProcessAny {
    try {
        $pl = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -match 'poe2-trade2\.ps1' })
        if ($pl.Count -gt 0) { return $true }
    } catch { }
    return $false
}

function Import-Trade2Queue {
    try {
        $dir = if ($script:settingsDirData) { [string]$script:settingsDirData } else { Split-Path -Parent $settingsPath }
        $p = Join-Path $dir 'trade-queue.json'
        if (-not (Test-Path -LiteralPath $p)) { return }
        $txt = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
        if (-not $txt) { return }
        $arr = $txt | ConvertFrom-Json
        $script:tradeQueue.Clear()
        $pruned = 0
        foreach ($e in @($arr)) {
            if (-not ($e -and $e.Key)) { continue }
            if (Test-PausedTradeRequest $e) { $pruned++; continue }
            $k = [string]$e.Key; $fresh = $false
            if ($script:tradePrices.ContainsKey($k)) {
                try { if ([double]$script:tradePrices[$k].Ts -ge [double]$e.MinTs) { $fresh = $true } } catch { }
            }
            if ($fresh) { $pruned++; continue }
            [void]$script:tradeQueue.Add($e)
        }
        if ($pruned -gt 0) { Write-KitLog ('Import-Trade2Queue pruned ' + [string]$pruned + ' fresh entries') 'prune' 60; try { Save-Trade2Queue } catch { } }
    } catch { Write-KitLog ('Import-Trade2Queue error: ' + $_.Exception.Message) 'import-queue' 20 }
}

function Ensure-Trade2Worker {
    try {
        $now = Get-Date
        if (($now - $script:tradeLastSpawn).TotalSeconds -lt 8) { return }
        $pendingAny = $false
        foreach ($q in $script:tradeQueue) {
            $k = [string]$q.Key
            if (-not $k) { continue }
            $fresh = $false
            if ($script:tradePrices.ContainsKey($k)) {
                try { if ([double]$script:tradePrices[$k].Ts -ge [double]$q.MinTs) { $fresh = $true } } catch { }
            }
            if (-not $fresh) { $pendingAny = $true; break }
        }
        if (-not $pendingAny) { return }
        if ((Get-Trade2CooldownRemaining) -gt 0) { return }
        if (Test-Trade2WorkerRunning) { return }
        if (Test-Trade2WorkerProcessAny) { return }
        Write-KitLog ('watchdog: starting trade2 worker (queue=' + [string]@($script:tradeQueue).Count + ')') 'watchdog' 30
        Start-Trade2Worker
    } catch { Write-KitLog ('Ensure-Trade2Worker error: ' + $_.Exception.Message) 'watchdog-err' 30 }
}

function Import-Trade2Prices {
    $p = Join-Path (Split-Path -Parent $settingsPath) "trade-prices.json"
    if (-not (Test-Path -LiteralPath $p)) { return }
    try {
        $fi = Get-Item -LiteralPath $p
        if ($fi.LastWriteTimeUtc -le $script:tradePricesStamp) { return }
        $txt = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
        $obj = $txt | ConvertFrom-Json
        $h = @{}
        foreach ($pp in $obj.PSObject.Properties) { $h[$pp.Name] = $pp.Value }
        $script:tradePrices = $h
        $script:tradePricesStamp = $fi.LastWriteTimeUtc
    } catch {
        Write-KitLog ('Import-Trade2Prices error: ' + $_.Exception.Message) 'import-prices' 20
    }
}

function Save-Trade2Queue {
    $dir = if ($script:settingsDirData) { [string]$script:settingsDirData } else { Split-Path -Parent $settingsPath }
    $p = Join-Path $dir "trade-queue.json"
    try {
        $arr = New-Object System.Collections.ArrayList
        foreach ($q in $script:tradeQueue) {
            $k = [string]$q.Key; $fresh = $false
            if ($k -and $script:tradePrices.ContainsKey($k)) {
                try { if ([double]$script:tradePrices[$k].Ts -ge [double]$q.MinTs) { $fresh = $true } } catch { }
            }
            if (-not $fresh) { [void]$arr.Add($q) }
        }
        $json = ConvertTo-Json -InputObject @($arr) -Depth 6
        $tmp = $p + '.tmp'
        [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        try { Move-Item -LiteralPath $tmp -Destination $p -Force }
        catch {
            [System.IO.File]::Copy($tmp, $p, $true)
            [System.IO.File]::Delete($tmp)
        }
    } catch {
        Write-KitLog ('Save-Trade2Queue error: ' + $_.Exception.Message) 'saveq' 10
        try { [System.IO.File]::AppendAllText((Join-Path $dir 'tbl-debug.log'), ((Get-Date -Format 'HH:mm:ss') + " saveQ err: " + $_.Exception.Message + "`r`n")) } catch { }
    }
}

function Start-Trade2Worker {
    try {
        $now = Get-Date
        if ($script:tradeWorker -and -not $script:tradeWorker.HasExited) { return }
        if (($now - $script:tradeLastSpawn).TotalSeconds -lt 8) { return }
        if (Test-Trade2WorkerRunning) { return }
        $td = if ($script:toolsDirData) { [string]$script:toolsDirData } else { Join-Path $root "_tools" }
        $wp = Join-Path $td "poe2-trade2.ps1"
        if (-not (Test-Path -LiteralPath $wp)) { return }
        $dir = if ($script:settingsDirData) { [string]$script:settingsDirData } else { Split-Path -Parent $settingsPath }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell.exe"
        $psi.Arguments = ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -DataDir "{1}"' -f $wp, $dir)
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $script:tradeWorker = [System.Diagnostics.Process]::Start($psi)
        $script:tradeLastSpawn = $now
        Write-KitLog ('trade2 worker spawned pid=' + [string]$script:tradeWorker.Id) 'spawn' 5
    } catch {
        Write-KitLog ('Start-Trade2Worker error: ' + $_.Exception.Message) 'spawn-err' 10
        try {
            $dd = if ($script:settingsDirData) { [string]$script:settingsDirData } else { $env:TEMP }
            [System.IO.File]::AppendAllText((Join-Path $dd 'tbl-debug.log'), ((Get-Date -Format 'HH:mm:ss') + " worker err: " + $_.Exception.Message + "`r`n"))
        } catch { }
    }
}

function Get-Trade2GemPrice([string]$kind, [string]$name, [int]$level) {
    $key = ("{0}|{1}|{2}" -f $kind, $name.ToLowerInvariant().Trim(), $level)
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($script:tradePrices.ContainsKey($key)) {
        $rec = $script:tradePrices[$key]
        $ts = 0.0
        try { $ts = [double]$rec.Ts } catch { }
        if (($now - $ts) -lt $script:tradeTtlSec) {
            if ($rec.NotFound) { return @{ Status = 'none'; Key = $key } }
            return @{ Status = 'ok'; Key = $key; Chaos = [double]$rec.Chaos }
        }
    }
    $found = $false
    foreach ($q in $script:tradeQueue) {
        if ($q.Key -eq $key) { if ([double]$q.MinTs -lt $now) { $q.MinTs = $now }; $found = $true; break }
    }
    if (-not $found) {
        [void]$script:tradeQueue.Add(@{ Key = $key; Kind = $kind; Name = $name; Level = $level; MinTs = $now })
        Save-Trade2Queue
    }
    Start-Trade2Worker
    return @{ Status = 'pending'; Key = $key }
}

# ---------- tablet price checker (stash -> Tablets sub-tab) ----------
function Set-TblStatus([string]$msg, $color) {
    try { if ($script:tblStatus) { $script:tblStatus.ForeColor = $color; $script:tblStatus.Text = $msg } } catch { }
}

function Get-TabletShotGeometry($bmp) {
    $sc = [double]$bmp.Width / 2560.0
    return [pscustomobject]@{
        Sc = $sc; X = 67.0 * $sc; Y = 431.0 * $sc; Cell = 65.0 * $sc
        TileW = 47.0 * $sc; TileH = 54.0 * $sc; Cols = 12; Rows = 8
    }
}

function Test-TabletScreen($bmp) {
    $res = @{ Ok = $false; Msg = ''; Geo = $null }
    if (-not $bmp) { $res.Msg = '没有截图'; return $res }
    $st = Get-StashScreenState $bmp -HeadingOnly
    if (-not $st.Open) { $res.Msg = '未检测到仓库界面'; return $res }
    $res.Language = $st.Language
    $geo = Get-TabletShotGeometry $bmp
    $sc = [double]$geo.Sc
    # The Traditional Chinese tabs have an orange underline below the label.
    $stripY = if ($st.Language -eq 'tw') { 220 } else { 176 }
    $stripH = if ($st.Language -eq 'tw') { 19 } else { 26 }
    try {
        $wT = [TblVision]::MeanWarmth($bmp, [int](335 * $sc), [int]($stripY * $sc), [int](205 * $sc), [int]($stripH * $sc))
        $wF = [TblVision]::MeanWarmth($bmp, [int](100 * $sc), [int]($stripY * $sc), [int](220 * $sc), [int]($stripH * $sc))
        $wR = [TblVision]::MeanWarmth($bmp, [int](555 * $sc), [int]($stripY * $sc), [int](210 * $sc), [int]($stripH * $sc))
        if (-not ($wT -gt ($wF + 3.0) -and $wT -gt ($wR + 3.0))) { $res.Msg = '请切换到 Tablets 子页签'; return $res }
        # TW category buttons have a repeating bright rim above a dark inset.
        if ($st.Language -eq 'tw') {
            $matchesFound = 0
            for ($n = 0; $n -lt 9; $n++) {
                $x = [int]((90 + 83 * $n) * $sc)
                $rim = [TblVision]::MeanGray($bmp,$x,[int](344*$sc),[int](45*$sc),[int](4*$sc))
                $inset = [TblVision]::MeanGray($bmp,$x,[int](348*$sc),[int](45*$sc),[int](3*$sc))
                if ($rim -gt $inset + 8) { $matchesFound++ }
            }
            if ($matchesFound -lt 5) { $res.Msg = '请切换到 Tablets（碑牌）子页签'; return $res }
        }
    } catch { $res.Msg = '请切换到 Tablets（碑牌）子页签'; return $res }
    $res.Ok = $true; $res.Geo = $geo
    return $res
}

function Get-TabletOccupancy($bmp, $geo) {
    $occ = New-Object System.Collections.ArrayList
    $sc = [double]$geo.Sc
    for ($r = 0; $r -lt $geo.Rows; $r++) {
        for ($c = 0; $c -lt $geo.Cols; $c++) {
            $rx = [int]($geo.X + $c * $geo.Cell + 8 * $sc)
            $ry = [int]($geo.Y + $r * $geo.Cell + 6 * $sc)
            $mg = [TblVision]::MeanGray($bmp, $rx, $ry, [int](32 * $sc), [int](46 * $sc))
            if ($mg -ge 18.0) { [void]$occ.Add(@{ C = $c; R = $r }) }
        }
    }
    return $occ
}

function Get-TabletPriceState($item) {
    if (-not $item -or -not $item.Ok -or -not $item.Key) { return @{ State = 'bad' } }
    if ($script:stashTradePaused) { return @{ State = 'paused' } }
    $rec = $null
    if ($script:tradePrices.ContainsKey([string]$item.Key)) { $rec = $script:tradePrices[[string]$item.Key] }
    if (-not $rec) { return @{ State = 'pending' } }
    $ts = 0.0; try { $ts = [double]$rec.Ts } catch { }
    if (([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $ts) -gt $script:tradeTtlSec) { return @{ State = 'stale'; Rec = $rec } }
    if ($rec.NotFound) {
        # no exact listing: fall back to per-mod price index and show a price-weighted estimate
        try { Ensure-TabletIndexQueries $item } catch { }
        $est = Get-TabletEstimate $item
        if ($est -and $est.State -eq 'ok') { return @{ State = 'est'; Rec = $rec; Chaos = [double]$est.Chaos; Base = [double]$est.Base; Partial = [bool]$est.Partial; Weights = @($est.Weights) } }
        return @{ State = 'none'; Rec = $rec }
    }
    return @{ State = 'ok'; Rec = $rec; Chaos = [double]$rec.Chaos }
}

function Request-TabletPrice($q) {
    if ($script:stashTradePaused) { return }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $key = [string]$q.Key
    if ($script:tradePrices.ContainsKey($key)) {
        $rec = $script:tradePrices[$key]
        $ts = 0.0; try { $ts = [double]$rec.Ts } catch { }
        if (($now - $ts) -lt $script:tradeTtlSec) { return }
    }
    $found = $false
    foreach ($f in $script:tradeQueue) {
        if ([string]$f.Key -eq $key) { if ([double]$f.MinTs -lt $now) { $f.MinTs = $now }; $found = $true; break }
    }
    if (-not $found) {
        [void]$script:tradeQueue.Add(@{ Key = $key; Kind = 'tablet'; Name = [string]$q.Base; Level = 0; Query = [string]$q.Body; MinTs = $now })
        Save-Trade2Queue
    }
    Start-Trade2Worker
}

# ---------- tablet mod price index (per-mod cheapest listing -> price-weighted estimate) ----------
function Get-TabletIndexState([string]$key, [double]$ttl) {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($script:tradePrices.ContainsKey($key)) {
        $rec = $script:tradePrices[$key]
        $ts = 0.0; try { $ts = [double]$rec.Ts } catch { }
        if (($now - $ts) -lt $ttl) {
            if ($rec.NotFound) { return @{ State = 'none'; Chaos = 0.0 } }
            return @{ State = 'ok'; Chaos = [double]$rec.Chaos }
        }
    }
    foreach ($f in $script:tradeQueue) { if ([string]$f.Key -eq $key) { return @{ State = 'pending' } } }
    return @{ State = 'missing' }
}

function Add-TabletPriceQuery([string]$key, [string]$kind, [string]$name, [string]$body, [double]$ttl, [ref]$added) {
    if ($script:stashTradePaused) { return }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($script:tradePrices.ContainsKey($key)) {
        $rec = $script:tradePrices[$key]
        $ts = 0.0; try { $ts = [double]$rec.Ts } catch { }
        if (($now - $ts) -lt $ttl) { return }
    }
    $found = $false
    foreach ($f in $script:tradeQueue) {
        if ([string]$f.Key -eq $key) { if ([double]$f.MinTs -lt $now) { $f.MinTs = $now }; $found = $true; break }
    }
    if (-not $found) {
        [void]$script:tradeQueue.Add(@{ Key = $key; Kind = $kind; Name = $name; Level = 0; Query = $body; MinTs = $now })
        $added.Value = $true
    }
}

function Ensure-TabletIndexQueries($item) {
    if ($script:stashTradePaused) { return }
    if (-not $item -or -not $item.Ok -or $item.Unique) { return }
    $base = [string]$item.Base
    if (-not $base) { return }
    $bl = $base.ToLowerInvariant()
    $added = $false
    $qb = @{ query = @{ status = @{ option = 'securable' }; type = $base }; sort = @{ price = 'asc' } } | ConvertTo-Json -Depth 8 -Compress
    Add-TabletPriceQuery ('tbase|' + $bl) 'tabletbase' $base $qb $script:tblIdxTtlSec ([ref]$added)
    foreach ($m in @($item.Mods)) {
        $sid = [string]$m.StatId
        if (-not $sid) { continue }
        $qm = @{ query = @{ status = @{ option = 'securable' }; type = $base; stats = @(@{ type = 'and'; filters = @(@{ id = $sid }) }) }; sort = @{ price = 'asc' } } | ConvertTo-Json -Depth 10 -Compress
        Add-TabletPriceQuery ('tmod|' + $bl + '|' + $sid) 'tabletmod' $base $qm $script:tblIdxTtlSec ([ref]$added)
    }
    if ($added) { Save-Trade2Queue; Start-Trade2Worker }
}

function Get-TabletEstimate($item) {
    if (-not $item -or -not $item.Ok -or $item.Unique) { return $null }
    $base = [string]$item.Base
    if (-not $base) { return $null }
    $bl = $base.ToLowerInvariant()
    $mods = @($item.Mods)
    $bs = Get-TabletIndexState ('tbase|' + $bl) $script:tblIdxTtlSec
    if ($bs.State -ne 'ok') { return @{ State = 'pending'; Chaos = 0.0 } }
    $b = [double]$bs.Chaos
    if ($mods.Count -eq 0) { return @{ State = 'ok'; Chaos = $b; Base = $b; Sum = 0.0; Partial = $false; Weights = @() } }
    $prems = New-Object System.Collections.ArrayList
    $known = 0; $sum = 0.0
    foreach ($m in $mods) {
        $sid = [string]$m.StatId
        if (-not $sid) { continue }
        $ms = Get-TabletIndexState ('tmod|' + $bl + '|' + $sid) $script:tblIdxTtlSec
        if ($ms.State -eq 'ok') {
            $prem = [Math]::Max(0.0, [double]$ms.Chaos - $b)
            $sum += $prem; $known++
            [void]$prems.Add(@{ StatId = $sid; Price = [double]$ms.Chaos; Premium = $prem })
        }
    }
    if ($known -eq 0) { return @{ State = 'pending'; Chaos = 0.0 } }
    # additive premium model: base + sum(mod price - base), scaled if only some mods are indexed so far
    $est = $b + $sum * ($mods.Count / [double]$known)
    $weights = @()
    if ($sum -gt 0) { foreach ($p in $prems) { $weights += @{ StatId = $p.StatId; Weight = [Math]::Round(100.0 * $p.Premium / $sum, 1); Price = $p.Price } } }
    return @{ State = 'ok'; Chaos = $est; Base = $b; Sum = $sum; Partial = ($known -lt $mods.Count); Weights = $weights }
}

function Show-TabletOverlay {
    if ($script:stashTradePaused) { return }
    try {
        if (-not $script:tblOverlay) { return }
        $r = $script:tblWinRect
        if (-not $r) { return }
        $script:tblOverlay.SetBounds([int]$r.Left, [int]$r.Top, [int]$r.Width, [int]$r.Height)
        if (-not $script:tblOverlay.Visible) { $script:tblOverlay.Show() }
        try { $script:tblOverlay.BringToFront() } catch { }
        $script:tblOverlay.Invalidate()
    } catch { }
}

function Hide-TabletOverlay { try { if ($script:tblOverlay) { $script:tblOverlay.Hide() } } catch { } }

function Clear-Tablet {
    if ($script:tblScanning) { $script:tblCancel = $true }
    Hide-TabletOverlay
    $script:tblResults = @()
    Update-TabletInfoText
    Set-TblStatus '已清除' $C_DIM
}

function Update-TabletInfoText {
    try {
        if (-not $script:tblInfo) { return }
        $sb = New-Object System.Text.StringBuilder
        $cdTxt = ''
        try { $cdN = Get-Trade2CooldownRemaining; if ($cdN -gt 0) { $cdTxt = ('（等待 ' + [string]$cdN + 's）') } } catch { }
        foreach ($it in $script:tblResults) {
            if (-not $it) { continue }
            if ($it.Skipped) {
                $rt0 = '非稀有'
                if ([string]$it.Rarity -eq 'magic') { $rt0 = '魔法' } elseif ([string]$it.Rarity -eq 'normal') { $rt0 = '普通' }
                [void]$sb.AppendLine(('[{0},{1}] 跳过（{2}）  {3}' -f $it.C, $it.R, $rt0, [string]$it.Name))
                continue
            }
            $st = Get-TabletPriceState $it
            $ptxt = ''
            switch ($st.State) {
                'ok'      { $div = [double]$script:chaosPerDiv; if ($div -le 0) { $div = 21.4 }
                            $ptxt = Format-OverlayPrice ([pscustomobject]@{ Chaos = [double]$st.Chaos; Divine = ([double]$st.Chaos / $div) }) $script:tblPriceMode }
                'est'     { $div = [double]$script:chaosPerDiv; if ($div -le 0) { $div = 21.4 }
                            $ptxt = '≈' + (Format-OverlayPrice ([pscustomobject]@{ Chaos = [double]$st.Chaos; Divine = ([double]$st.Chaos / $div) }) $script:tblPriceMode)
                            if ($st.Partial) { $ptxt += ' (部分)' } }
                'none'    { $ptxt = '无挂单' }
                'paused'  { $ptxt = '已识别' }
                'pending' { $ptxt = '查价中...' + $cdTxt }
                'stale'   { $ptxt = '查价中...' + $cdTxt }
                default   { $ptxt = '未识别' }
            }
            $nm = [string]$it.Name
            if (-not $nm) { $nm = [string]$it.Base }
            $mods = ''
            if ($it.Ok) {
                if ($it.Unique) { $mods = ' [独特]' }
                elseif (@($it.Mods).Count -gt 0) { $mods = (' [{0} 条词缀]' -f @($it.Mods).Count) }
            }
            $err = if ($it.Err) { '  ' + $it.Err } else { '' }
            [void]$sb.AppendLine(('[{0},{1}] {2}  {3}{4}{5}' -f $it.C, $it.R, $ptxt, $nm, $mods, $err))
        }
        $nextText=if ($sb.Length) { $sb.ToString().TrimEnd() } else { '（等待扫描）' }
        if ($script:tblInfo.Text -cne $nextText) {
            $script:tblInfo.Text=$nextText
            if ($script:tblOverlay.Visible) { $script:tblOverlay.Invalidate() }
        }
    } catch { }
}

function Invoke-TabletScan([bool]$silent = $false, [switch]$TabletsOnly) {
    if ($script:tblScanning) { return }
    if (-not (Get-Command Resolve-TabletTooltip -ErrorAction SilentlyContinue)) { Set-TblStatus 'tablet 模块未加载（_tools\poe2-tablet.ps1）' $C_DOWN; return }
    if (-not (Test-Path -LiteralPath (Join-Path $root '_tools\poe2-trade-stats.txt'))) { Set-TblStatus '缺少词缀模板文件 _tools\poe2-trade-stats.txt' $C_DOWN; return }
    if (-not (Get-Command Initialize-Poe2Ocr -ErrorAction SilentlyContinue)) { Set-TblStatus 'OCR 不可用' $C_DOWN; return }
    $game = Get-GameWindow
    if ($game -eq [IntPtr]::Zero) { Set-TblStatus '找不到 Path of Exile 2 窗口' $C_DOWN; return }
    if (-not (Initialize-Poe2Ocr)) { Set-TblStatus 'Windows OCR 不可用' $C_DOWN; return }
    $tsOk = $false
    try { $tsOk = Initialize-TabletStats (Join-Path $root '_tools') } catch { Set-TblStatus ('词缀模板加载失败：' + $_.Exception.Message) $C_DOWN; return }
    if (-not $tsOk) { Set-TblStatus '缺少词缀模板文件 _tools\poe2-trade-stats.txt' $C_DOWN; return }
    Import-Trade2Prices
    $script:tblScanning = $true
    $script:tblCancel = $false
    $origCur = New-Object RW.POINT; $hasOrigCur = $false
    try { $hasOrigCur = [RW.U]::GetCursorPos([ref]$origCur) } catch { }
    try {
        # move the cursor to a neutral spot so a lingering item tooltip does not cover the STASH title
        try {
            $wr0 = New-Object RW.RECT
            if ([RW.U]::GetWindowRect($game, [ref]$wr0)) {
                $ww0 = $wr0.Right - $wr0.Left; $wh0 = $wr0.Bottom - $wr0.Top
                if ($ww0 -gt 0 -and $wh0 -gt 0) {
                    [void][RW.U]::SetCursorPos([int]($wr0.Left + 1300 * $ww0 / 2560.0), [int]($wr0.Top + 1250 * $wh0 / 1440.0))
                    Start-Sleep -Milliseconds 420
                }
            }
        } catch { }
        $shot = Get-GameWindowShot $game
        if (-not $shot) { Set-TblStatus '截图失败' $C_DOWN; return }
        $wr = $shot.Rect
        $chk = Test-TabletScreen $shot.Bmp
        $isWay = $false
        if (!$chk.Ok -and !$TabletsOnly) { try { $wchk = Test-WaystoneScreen $shot.Bmp; if ($wchk.Ok) { $isWay = $true } } catch { } }
        if ($isWay) {
            try { $shot.Bmp.Dispose() } catch { }
            $script:tblScanning = $false
            Invoke-WaystoneScan $silent
            return
        }
        $geo = $null; $occ = @()
        try {
            if (-not $chk.Ok) {
                Set-TblStatus $chk.Msg $C_WARN
                $script:tblResults = @(); Hide-TabletOverlay; Update-TabletInfoText
                return
            }
            $useTw = $chk.Language -eq "tw"
            $geo = $chk.Geo
            $occ = @(Get-TabletOccupancy $shot.Bmp $geo)
        } finally { try { $shot.Bmp.Dispose() } catch { } }
        if ($occ.Count -eq 0) {
            Set-TblStatus 'Tablets 子页没有识别到石板' $C_WARN
            $script:tblResults = @(); Hide-TabletOverlay; Update-TabletInfoText
            return
        }
        $script:tblWinRect = @{ Left = [int]$wr.Left; Top = [int]$wr.Top; Width = [int]($wr.Right - $wr.Left); Height = [int]($wr.Bottom - $wr.Top) }
        $script:tblOverlayGeo = $geo
        $script:tblResults = @()
        $total = $occ.Count; $idx = 0; $okN = 0; $skipN = 0
        Set-TblStatus ("扫描中 0/{0}..." -f $total) $C_WARN
        foreach ($ci in $occ) {
            if ($script:tblCancel) { break }
            $idx++
            $c = [int]$ci.C; $r = [int]$ci.R
            $gx = [int]($geo.X + $c * $geo.Cell + 24 * $geo.Sc)
            $gy = [int]($geo.Y + $r * $geo.Cell + 27 * $geo.Sc)
            $sx = [int]($wr.Left + $gx); $sy = [int]($wr.Top + $gy)
            $entry = [pscustomobject]@{ C = $c; R = $r; Ok = $false; Skipped = $false; Rarity = ''; Key = ''; Name = ''; Base = ''; Unique = ''; Mods = @(); Err = '' }
            try {
              for ($attempt = 1; $attempt -le 2 -and -not $entry.Ok; $attempt++) {
                if ($attempt -gt 1) { $entry.Err = '' }
                if ($attempt -gt 1 -or $idx -eq 1) {
                    $hover=$null
                    [void][RW.U]::SetCursorPos([int]($wr.Left + 1300 * $geo.Sc), [int]($wr.Top + 1250 * $geo.Sc))
                    Start-Sleep -Milliseconds 45
                }
                if (!$hover) { $hover=Start-StashItemHover $wr $geo $ci }
                $delay=if ($attempt -eq 1) {190} else {410}
                $remain=$delay-$hover.ElapsedMilliseconds
                if ($remain -gt 0) { Start-Sleep -Milliseconds $remain }
                $hover=$null
                # If another window (chat, browser, other overlay) covers the cell, the game never receives the hover and the
                # previous cell's tooltip stays on screen. Detect that instead of reading a stale tooltip.
                $occluded = $false
                try {
                    $ptO = New-Object RW.POINT
                    if ([RW.U]::GetCursorPos([ref]$ptO)) {
                        $hwO = [RW.U]::WindowFromPoint($ptO)
                        $rtO = [RW.U]::GetAncestor($hwO, 2)
                        if ($rtO -ne $game -and $hwO -ne $game) { $occluded = $true }
                    }
                } catch { }
                if ($occluded) { $entry.Err = '被其他窗口遮挡（请移开遮挡窗口后重扫）'; break }
                $shot2 = Get-GameWindowShot $game
                if ($shot2) {
                    try {
                        # Let the next tooltip settle while reading this captured frame.
                        if ($idx -lt $total -and !$script:tblCancel) {
                            $hover=Start-StashItemHover $wr $geo $occ[$idx]
                        }
                        $b2 = $shot2.Bmp
                        $sc2 = [double]$b2.Width / 2560.0
                        if ($useTw) {
                            $parsed = Read-TwTabletTooltip $b2 $gx $gy $sc2 $attempt
                        } else {
                            $y0c = [int][Math]::Max(0, $gy - 520 * $sc2); $y1c = [int][Math]::Min($b2.Height, $gy + 70 * $sc2)
                            $cw2 = [int][Math]::Min($b2.Width, 1100 * $sc2)
                            $rh = $y1c - $y0c
                            if ($rh -lt 20 -or $cw2 -lt 40) { $entry.Err = 'crop empty'; continue }
                            $crop = [TblVision]::CropGray($b2, 0, $y0c, $cw2, $rh)
                            try { $lines = @(Get-Poe2OcrLines $crop 0 $y0c 2.0) } finally { $crop.Dispose() }
                            $parsed = Resolve-TabletTooltip $lines $b2 $sc2
                        }
                        if ($parsed.Ok) {
                            $parRar = [string]$parsed.Rarity
                            if ($script:tblOnlyRare -and ($parRar -eq 'normal' -or $parRar -eq 'magic')) {
                                $entry.Skipped = $true; $entry.Rarity = $parRar; $entry.Name = [string]$parsed.Name; $entry.Base = [string]$parsed.Base
                                $entry.Err = $(if ($parRar -eq 'magic') { '魔法品质，已跳过' } else { '普通品质，已跳过' })
                                break
                            }
                            $q = New-TabletQuery $parsed
                            $entry.Ok = $true; $entry.Rarity = $parRar; $entry.Key = [string]$q.Key; $entry.Name = [string]$q.Name; $entry.Base = [string]$q.Base; $entry.Unique = [string]$q.Unique; $entry.Mods = @($parsed.Mods)
                            Request-TabletPrice $q
                        } else { $entry.Err = [string]$parsed.Error }
                    } catch { $entry.Err = ('ocr error: ' + $_.Exception.Message) }
                    finally { try { $shot2.Bmp.Dispose() } catch { } }
                } else { $entry.Err = 'capture failed' }
              }
            } catch { $entry.Err = ('hover error: ' + $_.Exception.Message) }
            if ($entry.Skipped) { $skipN++ } elseif ($entry.Ok) { $okN++ }
            if ($TabletsOnly) { Write-KitLog ("Tablet {0}/{1} recognized={2} skipped={3} {4}" -f $idx,$total,$okN,$skipN,$entry.Err) }
            $script:tblResults = @($script:tblResults) + @($entry)
            Update-TabletInfoText
            Show-TabletOverlay
            Set-TblStatus ("扫描中 {0}/{1} · 已识别 {2}" -f $idx, $total, $okN) $C_WARN
            try { [System.Windows.Forms.Application]::DoEvents() } catch { }
            Start-Sleep -Milliseconds 10
        }
        $pend = 0; $priced = 0
        foreach ($it in $script:tblResults) { $ps0 = Get-TabletPriceState $it; if ($ps0.State -eq 'ok') { $priced++ } elseif ($ps0.State -eq 'pending' -or $ps0.State -eq 'stale') { $pend++ } }
        Update-TabletInfoText
        if ($script:tblResults.Count -gt 0) { Show-TabletOverlay } else { Hide-TabletOverlay }
        $stopTxt = if ($script:tblCancel) { '（已停止）' } else { '' }
        if ($script:stashTradePaused) {
            Set-TblStatus ("扫描完成{0}：{1}/{2} 已识别，跳过 {3}" -f $stopTxt, $okN, $total, $skipN) $C_UP
        } else { Set-TblStatus ("扫描完成{0}：{1}/{2} 已识别，{3} 非稀有跳过，{4} 已有价格，{5} 等待查价" -f $stopTxt, $okN, $total, $skipN, $priced, $pend) $C_UP }
    } catch {
        Set-TblStatus ('扫描出错：' + $_.Exception.Message) $C_DOWN
        Write-KitLog ('Tablet scan error: ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.PositionMessage) 'tbl-scan' 5
    } finally {
        $script:tblScanning = $false
        if ($hasOrigCur) { try { [void][RW.U]::SetCursorPos([int]$origCur.X, [int]$origCur.Y) } catch { } }
    }
}

# ---------- waystone price checker (stash -> Map tab; endgame filters, ignore mods) ----------
function Set-WayStatus([string]$msg, $color) {
    try { if ($script:wayStatus) { $script:wayStatus.ForeColor = $color; $script:wayStatus.Text = $msg } } catch { }
}

function Get-WaystoneShotGeometry($bmp) {
    $sc = [double]$bmp.Width / 2560.0
    return [pscustomobject]@{
        Sc = $sc; X = 62.0 * $sc; Y = 458.0 * $sc; Cell = 65.0 * $sc
        TileW = 47.0 * $sc; TileH = 54.0 * $sc; Cols = 12; Rows = 8
    }
}

function Test-WaystoneScreen($bmp) {
    $res = @{ Ok = $false; Msg = ''; Geo = $null }
    if (-not $bmp) { $res.Msg = '没有截图'; return $res }
    $st = Get-StashScreenState $bmp -HeadingOnly
    if (!$st.Open) { $res.Msg = '未检测到仓库界面'; return $res }
    if (!(Test-WaystoneTiers $bmp ($bmp.Width/2560.0))) {
        $res.Msg = '请打开界石（換界石）仓库页'; return $res
    }
    $res.Language = $st.Language
    $res.Ok = $true; $res.Geo = (Get-WaystoneShotGeometry $bmp)
    return $res
}

function Set-WaystoneLookup($entry,$q,$pool) {
    if ($script:stashTradePaused) { return }
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $rec=$script:tradePrices[$q.Key]
    if ($rec -and $now-$rec.Ts -lt $script:tradeTtlSec) {return}
    if ($pool.ContainsKey($q.Key) -and $pool[$q.Key].Pending) {return}
    if ($script:wayEstimate) {
        $sample=ConvertFrom-WayPriceKey $q.Key
        $source=Find-WayPriceSample $sample $pool $script:tradePrices $now $script:tradeTtlSec
        if ($source) {
            $entry.Source=$source
            $entry.Query=$q
            return
        }
        if ($sample) { $sample.Pending=$true; $pool[$q.Key]=$sample }
    }
    Request-WaystonePrice $q
}

function Update-WaystoneEstimates {
    if ($script:stashTradePaused) { return }
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($it in $script:wayResults) {
        if (!$it.Source) {continue}
        $exact=$script:tradePrices[$it.Key]
        if ($exact -and $now-$exact.Ts -lt $script:tradeTtlSec) { $it.Source=''; continue }
        $rec=$script:tradePrices[$it.Source]
        if ($rec -and ($rec.NotFound -or $rec.Chaos -le 0 -or $now-$rec.Ts -ge $script:tradeTtlSec)) {
            $it.Source=''
            Request-WaystonePrice $it.Query
        }
    }
}

function Get-WaystonePriceState($item) {
    if (-not $item -or -not $item.Ok -or -not $item.Key) { return @{ State = 'bad' } }
    if ($script:stashTradePaused) { return @{ State = 'paused' } }
    $key=if ($item.Source) { $item.Source } else { $item.Key }
    $rec=$script:tradePrices[$key]
    if (-not $rec) { return @{ State = 'pending' } }
    $ts = 0.0; try { $ts = [double]$rec.Ts } catch { }
    if (([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $ts) -gt $script:tradeTtlSec) { return @{ State = 'stale'; Rec = $rec } }
    if ($rec.NotFound) { return @{ State = 'none'; Rec = $rec } }
    return @{ State = 'ok'; Rec = $rec; Chaos = [double]$rec.Chaos }
}

function Request-WaystonePrice($q) {
    if ($script:stashTradePaused) { return }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $key = [string]$q.Key
    if ($script:tradePrices.ContainsKey($key)) {
        $rec = $script:tradePrices[$key]
        $ts = 0.0; try { $ts = [double]$rec.Ts } catch { }
        if (($now - $ts) -lt $script:tradeTtlSec) { return }
    }
    $found = $false
    foreach ($f in $script:tradeQueue) {
        if ([string]$f.Key -eq $key) { if ([double]$f.MinTs -lt $now) { $f.MinTs = $now }; $found = $true; break }
    }
    if (-not $found) {
        [void]$script:tradeQueue.Add(@{ Key = $key; Kind = 'waystone'; Name = [string]$q.Name; Level = 0; Query = [string]$q.Body; MinTs = $now })
        Save-Trade2Queue
    }
    Start-Trade2Worker
}

function Show-WaystoneOverlay {
    if ($script:stashTradePaused) { return }
    try {
        if (-not $script:wayOverlay) { return }
        $r = $script:wayWinRect
        if (-not $r) { return }
        $script:wayOverlay.SetBounds([int]$r.Left, [int]$r.Top, [int]$r.Width, [int]$r.Height)
        if (-not $script:wayOverlay.Visible) { $script:wayOverlay.Show() }
        try { $script:wayOverlay.BringToFront() } catch { }
        $script:wayOverlay.Invalidate()
    } catch { }
}

function Hide-WaystoneOverlay { try { if ($script:wayOverlay) { $script:wayOverlay.Hide() } } catch { } }

function Clear-Waystone {
    if ($script:wayScanning) { $script:wayCancel = $true }
    Hide-WaystoneOverlay
    $script:wayResults = @()
    Update-WaystoneInfoText
    Set-WayStatus '已清除' $C_DIM
}

function Update-WaystoneInfoText {
    try {
        if (-not $script:wayInfo) { return }
        Update-WaystoneEstimates
        $sb = New-Object System.Text.StringBuilder
        $cdTxt = ''
        try { $cdN = Get-Trade2CooldownRemaining; if ($cdN -gt 0) { $cdTxt = ('（等待 ' + [string]$cdN + 's）') } } catch { }
        foreach ($it in $script:wayResults) {
            if (-not $it) { continue }
            if ($it.Skipped) {
                $rt0 = '非稀有'
                if ([string]$it.Rarity -eq 'magic') { $rt0 = '魔法' } elseif ([string]$it.Rarity -eq 'normal') { $rt0 = '普通' }
                $nm0 = [string]$it.Name; if (-not $nm0) { $nm0 = 'Waystone' }
                [void]$sb.AppendLine(('[{0},{1}] 跳过（{2}）  {3}' -f $it.C, $it.R, $rt0, $nm0))
                continue
            }
            $st = Get-WaystonePriceState $it
            $ptxt = ''
            switch ($st.State) {
                'ok'      { $div = [double]$script:chaosPerDiv; if ($div -le 0) { $div = 21.4 }
                            $ptxt = Format-OverlayPrice ([pscustomobject]@{ Chaos = [double]$st.Chaos; Divine = ([double]$st.Chaos / $div) }) $script:wayPriceMode
                            if ($it.Source) { $ptxt = "≈$ptxt" } }
                'none'    { $ptxt = '无挂单' }
                'paused'  { $ptxt = '已识别' }
                'pending' { $ptxt = '查价中...' + $cdTxt }
                'stale'   { $ptxt = '查价中...' + $cdTxt }
                default   { $ptxt = '未识别' }
            }
            $nm = [string]$it.Name
            if (-not $nm) { $nm = 'Waystone' }
            $sum = if ($it.Summary) { '  ' + [string]$it.Summary } else { '' }
            $err = if ($it.Err) { '  ' + $it.Err } else { '' }
            [void]$sb.AppendLine(('[{0},{1}] {2}  {3}{4}{5}' -f $it.C, $it.R, $ptxt, $nm, $sum, $err))
        }
        $nextText=if ($sb.Length) { $sb.ToString().TrimEnd() } else { '（等待扫描）' }
        if ($script:wayInfo.Text -cne $nextText) {
            $script:wayInfo.Text=$nextText
            if ($script:wayOverlay.Visible) { $script:wayOverlay.Invalidate() }
        }
    } catch { }
}

function Start-StashItemHover($wr,$geo,$ci) {
    $x=[int]($wr.Left+$geo.X+$ci.C*$geo.Cell+24*$geo.Sc)
    $y=[int]($wr.Top+$geo.Y+$ci.R*$geo.Cell+27*$geo.Sc)
    [void][RW.U]::SetCursorPos(($x-3),($y-2))
    [RW.U]::mouse_event(1,3,2,0,[IntPtr]::Zero)
    return [Diagnostics.Stopwatch]::StartNew()
}

function Get-WaystonePageId($bmp,$sc) {
    $tier=0; $page=0; $peak=0
    for ($i=0;$i -lt 16;$i++) {
        $x=[int]((100+94*($i%8))*$sc)
        $y=[int]((206+87*[math]::Floor($i/8))*$sc)
        $v=[TblVision]::MeanGray($bmp,$x,$y,[int](34*$sc),[int](5*$sc))
        if ($v -gt $peak) { $peak=$v; $tier=$i+1 }
    }
    $peak=0
    for ($i=0;$i -lt 6;$i++) {
        $v=[TblVision]::MeanGray($bmp,[int]((222+80*$i)*$sc),[int](419*$sc),[int](13*$sc),[int](19*$sc))
        if ($v -gt $peak) { $peak=$v; $page=$i+1 }
    }
    return "$tier/$page"
}

# A hovered tooltip can cover both rows of tier buttons. The grid edges below
# the pointer remain visible. Use them only to hold an already visible overlay.
function Test-WaystoneGridEdges($bmp,$sc) {
    foreach ($x in 39,850) {
        $hits=0
        foreach ($y in 880,915,950,969) {
            for ($dx=-2;$dx -le 2;$dx++) {
                $c=$bmp.GetPixel(([int]($x*$sc)+$dx),[int]($y*$sc))
                if ($c.G -gt 48 -and $c.G -gt $c.R+8 -and $c.B -lt 24) { $hits++; break }
            }
        }
        if ($hits -ge 3) {return $true}
    }
    return $false
}

function Get-WaystoneVisibility($bmp) {
    $sc=$bmp.Width/2560.0
    if (Test-WaystoneTiers $bmp $sc) {
        if ((Get-WaystonePageId $bmp $sc) -eq $script:wayPageId) {
            $script:wayMisses=0
            return 'show'
        }
        $script:wayMisses+=2
    } elseif (Test-WaystoneGridEdges $bmp $sc) {
        $script:wayMisses=0
        return 'hold'
    } else { $script:wayMisses++ }
    if ($script:wayMisses -ge 3) {return 'hide'}
    return 'hold'
}

function Invoke-WaystoneScan([bool]$silent = $false) {
    if ($script:wayScanning -or $script:tblScanning) { return }
    if (-not (Get-Command Resolve-WaystoneTooltip -ErrorAction SilentlyContinue)) { Set-WayStatus 'waystone 模块未加载（_tools\poe2-waystone.ps1）' $C_DOWN; return }
    $game = Get-GameWindow
    if ($game -eq [IntPtr]::Zero) { Set-WayStatus '找不到 Path of Exile 2 窗口' $C_DOWN; return }
    Import-Trade2Prices
    $script:wayScanning = $true
    $script:wayCancel = $false
    $origCurW = New-Object RW.POINT; $hasOrigCurW = $false
    try { $hasOrigCurW = [RW.U]::GetCursorPos([ref]$origCurW) } catch { }
    try {
        try {
            $wr0 = New-Object RW.RECT
            if ([RW.U]::GetWindowRect($game, [ref]$wr0)) {
                $ww0 = $wr0.Right - $wr0.Left; $wh0 = $wr0.Bottom - $wr0.Top
                if ($ww0 -gt 0 -and $wh0 -gt 0) {
                    [void][RW.U]::SetCursorPos([int]($wr0.Left + 1300 * $ww0 / 2560.0), [int]($wr0.Top + 1250 * $wh0 / 1440.0))
                    Start-Sleep -Milliseconds 420
                }
            }
        } catch { }
        $shot = Get-GameWindowShot $game
        if (-not $shot) { Set-WayStatus '截图失败' $C_DOWN; return }
        $wr = $shot.Rect
        $geo = $null; $occ = @()
        try {
            $chk = Test-WaystoneScreen $shot.Bmp
            if ($chk.Language -eq 'tw' -and !(Get-Command Get-ZhLines -ErrorAction SilentlyContinue)) {
                Set-WayStatus '中文 OCR 不可用' $C_DOWN; return
            }
            if (-not $chk.Ok) {
                Set-WayStatus $chk.Msg $C_WARN
                Hide-WaystoneOverlay
                return
            }
            $geo = $chk.Geo
            $pageId=Get-WaystonePageId $shot.Bmp $geo.Sc
            $occ = @(Get-TabletOccupancy $shot.Bmp $geo)
        } finally { try { $shot.Bmp.Dispose() } catch { } }
        if ($occ.Count -eq 0) {
            Set-WayStatus '当前页没有识别到界石' $C_WARN
            Hide-WaystoneOverlay
            return
        }
        $script:wayWinRect = @{ Left = [int]$wr.Left; Top = [int]$wr.Top; Width = [int]($wr.Right - $wr.Left); Height = [int]($wr.Bottom - $wr.Top) }
        $script:wayOverlayGeo = $geo
        $sameWayPage=$script:wayPageId -eq $pageId
        $script:wayPageId=$pageId
        $script:wayMisses=0
        $hover=$null
        $previousResults=$script:wayResults
        $script:wayResults = @()
        $pool=@{}
        if ($script:wayEstimate) {
            $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            foreach ($key in $script:tradePrices.Keys) {
                if ($key -notlike 'way|*' -or $now-$script:tradePrices[$key].Ts -ge $script:tradeTtlSec) {continue}
                $sample=ConvertFrom-WayPriceKey $key
                if ($sample) { $pool[$key]=$sample }
            }
        }
        $total = $occ.Count; $idx = 0; $okN = 0; $skipN = 0
        Set-WayStatus ("扫描中 0/{0}..." -f $total) $C_WARN
        foreach ($ci in $occ) {
            if ($script:wayCancel) { break }
            $idx++
            $c = [int]$ci.C; $r = [int]$ci.R
            $gx = [int]($geo.X + $c * $geo.Cell + 24 * $geo.Sc)
            $gy = [int]($geo.Y + $r * $geo.Cell + 27 * $geo.Sc)
            $sx = [int]($wr.Left + $gx); $sy = [int]($wr.Top + $gy)
            $entry = [pscustomobject]@{ C = $c; R = $r; Ok = $false; Skipped = $false; Rarity = ''; Key = ''; Name = ''; Base = 'Waystone'; Source = ''; Query = $null; Tier = 0; Summary = ''; Err = '' }
            try {
              for ($attempt = 1; $attempt -le 2 -and -not $entry.Ok; $attempt++) {
                if ($attempt -gt 1) { $entry.Err = '' }
                if ($attempt -gt 1) {
                    [void][RW.U]::SetCursorPos([int]($wr.Left+1300*$geo.Sc),[int]($wr.Top+1250*$geo.Sc))
                    Start-Sleep -Milliseconds 50
                    $hover=$null
                }
                if (!$hover) { $hover=Start-StashItemHover $wr $geo $ci }
                $delay=if ($attempt -eq 1) {190} else {350}
                $remain=$delay-$hover.ElapsedMilliseconds
                if ($remain -gt 0) { Start-Sleep -Milliseconds $remain }
                $hover=$null
                $occluded = $false
                try {
                    $ptO = New-Object RW.POINT
                    if ([RW.U]::GetCursorPos([ref]$ptO)) {
                        if ([math]::Abs($ptO.X-$sx) -gt 23*$geo.Sc -or [math]::Abs($ptO.Y-$sy) -gt 23*$geo.Sc) {
                            $entry.Err='鼠标已移动'; continue
                        }
                        $hwO = [RW.U]::WindowFromPoint($ptO)
                        $rtO = [RW.U]::GetAncestor($hwO, 2)
                        if ($rtO -ne $game -and $hwO -ne $game) { $occluded = $true }
                    }
                } catch { }
                if ($occluded) { $entry.Err = '被其他窗口遮挡（请移开遮挡窗口后重扫）'; break }
                $shot2 = Get-GameWindowShot $game
                if ($shot2) {
                    try {
                        # Start the next tooltip's dwell time while OCR processes this frozen frame.
                        if ($idx -lt $total -and !$script:wayCancel) {
                            $hover=Start-StashItemHover $wr $geo $occ[$idx]
                        }
                        $b2 = $shot2.Bmp
                        $sc2 = [double]$b2.Width / 2560.0
                        # waystone tooltip is ~500px tall and sits above the hovered cell -> OCR that band
                        $y0c = [int][Math]::Max(0, $gy - 620 * $sc2); $y1c = [int][Math]::Min($b2.Height, $gy + 90 * $sc2)
                        $cw2 = [int][Math]::Min($b2.Width, 1100 * $sc2)
                        $rh = $y1c - $y0c
                        if ($rh -ge 20 -and $cw2 -ge 40) {
                            if ($chk.Language -eq 'tw') {
                                $parsed = Read-TwWaystoneTooltip $b2 $gy $sc2 $attempt
                            } else {
                                $crop = [TblVision]::CropGray($b2, 0, $y0c, $cw2, $rh)
                                try { $lines = @(Get-Poe2OcrLines $crop 0 $y0c 2.0) } finally { $crop.Dispose() }
                                $parsed = Resolve-WaystoneTooltip $lines $b2 $sc2
                            }
                            if ($parsed.Ok) {
                                $parRarW = [string]$parsed.Rarity
                                if ($script:wayOnlyRare -and $parRarW -ne 'rare') {
                                    $entry.Skipped = $true; $entry.Rarity = $parRarW; $entry.Name = [string]$parsed.Name; $entry.Tier = [int]$parsed.Tier; $entry.Summary = [string]$parsed.Summary
                                    $entry.Err = $(if ($parRarW -eq 'magic') { '魔法品质，已跳过' } elseif ($parRarW -eq 'normal') { '普通品质，已跳过' } else { '非稀有品质，已跳过' })
                                    break
                                }
                                $q = New-WaystoneQuery $parsed
                                $entry.Ok = $true; $entry.Rarity = $parRarW; $entry.Key = [string]$q.Key; $entry.Name = [string]$q.Name; $entry.Tier = [int]$q.Tier; $entry.Summary = [string]$q.Summary
                                Set-WaystoneLookup $entry $q $pool
                            } else { $entry.Err = [string]$parsed.Error }
                        } else { $entry.Err = 'crop empty' }
                    } catch { $entry.Err = ('ocr error: ' + $_.Exception.Message) }
                    finally { try { $shot2.Bmp.Dispose() } catch { } }
                } else { $entry.Err = 'capture failed' }
              }
            } catch { $entry.Err = ('hover error: ' + $_.Exception.Message) }
            if ($entry.Skipped) { $skipN++ } elseif ($entry.Ok) { $okN++ }
            $script:wayResults = @($script:wayResults) + @($entry)
            if ($idx -eq 1 -or $idx % 3 -eq 0) {
                Import-Trade2Prices
                Update-WaystoneInfoText
                Show-WaystoneOverlay
            }
            Set-WayStatus ("扫描中 {0}/{1} · 已识别 {2}" -f $idx, $total, $okN) $C_WARN
            try { [System.Windows.Forms.Application]::DoEvents() } catch { }

        }
        if ($sameWayPage -and $previousResults.Count -and !$okN -and !$skipN -and !$script:wayCancel) {
            $script:wayResults=$previousResults
            Update-WaystoneInfoText
            Set-WayStatus '扫描失败，已保留上次结果。按 F7 重试或 F9 清除。' $C_WARN
            return
        }
        $pend = 0; $priced = 0
        Import-Trade2Prices
        Update-WaystoneEstimates
        foreach ($it in $script:wayResults) { $ps0 = Get-WaystonePriceState $it; if ($ps0.State -eq 'ok') { $priced++ } elseif ($ps0.State -eq 'pending' -or $ps0.State -eq 'stale') { $pend++ } }
        Update-WaystoneInfoText
        if ($script:wayResults.Count -gt 0 -and $script:tabs.SelectedIndex -eq 7) { Show-WaystoneOverlay } else { Hide-WaystoneOverlay }
        $stopTxt = if ($script:wayCancel) { '（已停止）' } else { '' }
        if ($script:stashTradePaused) {
            Set-WayStatus ("扫描完成{0}：{1}/{2} 已识别，跳过 {3}" -f $stopTxt, $okN, $total, $skipN) $C_UP
        } else { Set-WayStatus ("扫描完成{0}：{1}/{2} 已识别，跳过 {3}，已定价 {4}，等待 {5}" -f $stopTxt, $okN, $total, $skipN, $priced, $pend) $C_UP }
    } catch {
        Set-WayStatus ('扫描出错：' + $_.Exception.Message) $C_DOWN
        Write-KitLog ('Waystone scan error: ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.PositionMessage) 'way-scan' 5
    } finally {
        $script:wayScanning = $false
        if ($hasOrigCurW) { try { [void][RW.U]::SetCursorPos([int]$origCurW.X, [int]$origCurW.Y) } catch { } }
    }
}

function Read-EnglishExpeditionRows($crop) {
    if (!(Initialize-Poe2Ocr)) { return }
    $lines = Get-Poe2OcrLines $crop 0 0 2.0
    $rows = @(Parse-Poe2ListRows $lines $script:nameIndex)
    if ($lines -and (Get-Command ConvertFrom-Poe2GemRow -ErrorAction SilentlyContinue)) {
        $gemRows = New-Object System.Collections.ArrayList
        foreach ($ln in $lines) {
            if (-not $ln.Text) { continue }
            $g = ConvertFrom-Poe2GemRow $ln.Text
            if (-not $g) { continue }
            [void]$gemRows.Add([pscustomobject]@{
                Count = 1; Item = $g.Name; Text = $ln.Text.Trim()
                ScreenX = $ln.X; ScreenY = $ln.Y + $ln.H / 2; H = $ln.H; HasCount = $true
                GemKind = $g.Kind; GemLevel = [int]$g.Level
            })
        }
        if ($gemRows.Count -gt 0) { $rows = @(@($rows) + @($gemRows) | Sort-Object ScreenY) }
    }
    return $rows
}

function Read-ExpeditionRows($crop) {
    # Cache the working reader for auto-refresh only. Do not change global settings.
    $preferZh = if ($script:expReader) { $script:expReader -eq 'zh' } else { $script:Language -ne 'en' }
    $fallback=@()
    foreach ($useZh in @($preferZh,(!$preferZh))) {
        if ($useZh) {
            try {
                $lines=@(Get-ZhLines $crop)
                $rows=@(Get-ZhRows $lines)
            } catch {
                if (!$preferZh) { return $fallback }
                continue
            }
            if ($rows.Count -and (($rows | Where-Object { $_.ZhKey -or $_.IsCategory -or $_.IsGem }) -or ($lines.Text -match '符形[組组]合'))) {
                $script:expReader='zh'
                return $rows
            }
        } else {
            $rows=@(Read-EnglishExpeditionRows $crop)
            foreach ($r in $rows) {
                if ($r.GemKind -or ($script:nameIndex -and (Find-Poe2NameMatch $script:nameIndex $r.Item 0.85))) {
                    $script:expReader='en'
                    return $rows
                }
            }
        }
        if ($rows.Count -and !$fallback.Count) { $fallback=$rows }
    }
    return $fallback
}

# One persistent STA owns Windows OCR and its own RapidOCR process.
# Frames and controls stay on the Forms thread. The worker receives private copies.
$script:ocrQueue = [ordered]@{}
$script:ocrTimer = [Windows.Forms.Timer]::new()
$script:ocrTimer.Interval = 40
$script:ocrTimer.Add_Tick({ Receive-OcrWork })

function Open-OcrRunspace {
    if ($script:ocrSpace) { return }
    $state = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $helpers = @(
        'Initialize-Poe2Ocr','Await-Poe2Ocr','Get-Poe2OcrLines','ConvertTo-Poe2Norm',
        'Find-Poe2NameMatch','ConvertFrom-Poe2ListRow','ConvertFrom-Poe2GemRow',
        'ConvertFrom-Poe2CountText','Parse-Poe2ListRows','Get-ZhLines','Stop-ZhOcr',
        'ConvertTo-ZhKey','New-ZhOmissionIndex','Initialize-ZhNames','Find-ZhItem',
        'Get-ZhDisplay','Initialize-TwGemIndex','ConvertFrom-TwGemRow','Get-ZhRows',
        'Read-EnglishExpeditionRows','Read-ExpeditionRows','Read-ExpeditionFrame',
        'Get-ArmyGeo','Get-ArmyCells','Read-ArmyCardCount','Find-ArmyUnitMap',
        'Find-ArmyPower','Find-ArmyPowerStrip','Read-ArmyTooltip','Read-ArmyFrame','Find-ArmyReserveMatch',
        'Test-TwStashHeading','Test-DeliriumLayout','Get-StashScreenState','Read-StashNumbers',
        'Read-StashFrame','Get-StashAnchoredItems','Get-StashCurrencyItems','Get-StashSig',
        'ConvertTo-WellKey','Initialize-WellIndex','Get-WellMatches','Get-WellTier',
        'Test-WellPanel','Read-WellChoices','Test-WellLargeIcon','Test-WellBowIcon',
        'Get-WellIconEvidence','Resolve-WellEquipment','Read-WellFrame'
    )
    foreach ($name in $helpers) {
        $body = (Get-Item "function:$name" -ErrorAction Stop).Definition
        $state.Commands.Add([Management.Automation.Runspaces.SessionStateFunctionEntry]::new($name,$body))
    }
    $space = [RunspaceFactory]::CreateRunspace($state)
    $space.ApartmentState = 'STA'
    $space.ThreadOptions = 'ReuseThread'
    try {
        $space.Open()
        foreach ($name in 'toolsDirData','wellData','wellKeys','stashAnchors','stashSlots','englishUI') {
            $space.SessionStateProxy.SetVariable($name,(Get-Variable $name -Scope Script -ValueOnly))
        }
        $script:ocrSpace = $space
    } catch { $space.Dispose(); throw }
}

$script:ocrWorker = {
    param($request)
    $ErrorActionPreference='Stop'
    function Write-KitLog($msg) { $request.Warning = $msg }
    $script:Language=$request.Language
    $bmp=$request.Bmp
    switch ($request.Kind) {
        'Interactive' {
            if ($request.Army) {
                Read-ArmyFrame $bmp $request.Army
            } elseif ($request.Header) {
                Read-StashFrame $bmp (Get-StashScreenState $bmp)
            } elseif ($request.Zh) {
                @{Lines=@(Get-ZhLines $bmp $request.X $request.Y -Tooltip)}
            } else {
                @{Lines=@(Get-Poe2OcrLines $bmp $request.X $request.Y $request.Scale)}
            }
        }
        'Expedition' {
            $script:nameIndex=$request.Index
            $script:expReader=$request.Reader
            $rows=@(Read-ExpeditionFrame $bmp)
            @{Rows=$rows; Reader=$script:expReader}
        }
        'Well' { Read-WellFrame $bmp $request.Base }
        'Stash' { Read-StashFrame $bmp (Get-StashScreenState $bmp) }
    }
}

function Cancel-OcrWork($kind) {
    if ($script:ocrActive -and $script:ocrActive.Kind -eq $kind) { $script:ocrActive.Cancelled=$true }
    if ($script:ocrQueue.Contains($kind)) {
        $script:ocrQueue[$kind].Bmp.Dispose()
        $script:ocrQueue.Remove($kind)
    }
}

function Submit-OcrWork($kind,$bitmap,$context) {
    Open-OcrRunspace
    Cancel-OcrWork $kind
    $context.Kind=$kind
    $context.Language=$script:Language
    $context.Bmp=$bitmap.Clone()
    $script:ocrQueue[$kind]=$context
    $script:ocrTimer.Start()
    Start-NextOcr
}

function Start-NextOcr {
    if ($script:ocrActive -or !$script:ocrQueue.Count) {return}
    $kind=if ($script:ocrQueue.Contains('Interactive')) {'Interactive'} else {@($script:ocrQueue.Keys)[0]}
    $req=$script:ocrQueue[$kind]
    $script:ocrQueue.Remove($kind)
    $ps=[PowerShell]::Create()
    try {
        $ps.Runspace=$script:ocrSpace
        [void]$ps.AddScript($script:ocrWorker.ToString(),$false).AddArgument($req)
        $req.Pipeline=$ps
        $req.Clock=[Diagnostics.Stopwatch]::StartNew()
        $req.Handle=$ps.BeginInvoke()
        $script:ocrActive=$req
    } catch { $ps.Dispose(); $req.Bmp.Dispose(); throw }
}

function Receive-OcrWork {
    $req=$script:ocrActive
    if (!$req -or !$req.Handle.IsCompleted) {return}
    try {
        $out=$req.Pipeline.EndInvoke($req.Handle)
        if ($req.Warning) {Write-KitLog $req.Warning 'ocr-warning' 30}
        if ($req.Cancelled -or $req.Language -ne $script:Language) {return}
        if ($req.Game -and !$Demo -and !(Test-AutoCapture $req.Game)) { return }
        if (!$out.Count) {throw 'No OCR result'}
        $result=$out[0]
        switch ($req.Kind) {
            'Interactive' { $req.Result=$result }
            'Well' { Show-WellResult $req $result }
            'Stash' { Show-StashFrame $req $result }
            'Expedition' {
                if ($script:expCancel -or !$script:expEnabled -or $req.Rect -ne $script:expRect) {return}
                $script:expReader=$result.Reader
                Show-ExpeditionRows $result.Rows $req.Silent
            }
        }
    } catch {
        Write-KitLog "OCR $($req.Kind) failed: $_ $($_.ScriptStackTrace)" 'ocr-error' 5
        if (!$req.Cancelled) {
            switch ($req.Kind) {
                'Well' { $script:wellInfo.Text=$_.Exception.Message }
                'Stash' { Set-StashStatus ("仓库扫描失败：" + $_.Exception.Message) $C_DOWN }
                'Expedition' { Hide-ExpeditionOverlay; $script:expLastSig=''; Set-ExpStatus ("扫描失败：" + $_.Exception.Message) $C_DOWN }
            }
        }
    } finally {
        Write-KitLog "OCR $($req.Kind) elapsedMs=$($req.Clock.ElapsedMilliseconds) cancelled=$([bool]$req.Cancelled)" "ocr-$($req.Kind)" 15
        $req.Done=$true
        $req.Pipeline.Dispose()
        $req.Bmp.Dispose()
        $script:ocrActive=$null
        if ($script:ocrQueue.Count) { Start-NextOcr } else { $script:ocrTimer.Stop() }
    }
}

# Cursor-driven workflows must finish reading the current tooltip before moving.
# Service the UI and AutoPot during the wait, without starting a second input action.
function Read-InteractiveOcr($bitmap,[int]$x=0,[int]$y=0,[double]$scale=1.0,[switch]$Zh,[switch]$Header,$Army=$null) {
    if ($script:inTooltipRead -or $script:ocrClosing) {return}
    $req=@{X=$x;Y=$y;Scale=$scale;Zh=[bool]$Zh;Header=[bool]$Header;Army=$Army}
    $script:inTooltipRead=$true
    try {
        Submit-OcrWork Interactive $bitmap $req
        while (!$req.Done -and !$script:ocrClosing) {
            Receive-OcrWork
            if ($req.Done) {break}
            [Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 8
        }
        if ($Header -or $Army) {return $req.Result}
        return $req.Result.Lines
    } finally { $script:inTooltipRead=$false }
}

function Stop-OcrWork {
    $script:ocrClosing=$true
    $script:ocrTimer.Stop()
    foreach ($kind in @($script:ocrQueue.Keys)) {Cancel-OcrWork $kind}
    if ($script:ocrActive) {
        $req=$script:ocrActive
        try { $req.Pipeline.Stop() } finally { $req.Pipeline.Dispose(); $req.Bmp.Dispose(); $script:ocrActive=$null }
    }
    if ($script:ocrSpace) {
        $ps=[PowerShell]::Create()
        try {
            $ps.Runspace=$script:ocrSpace
            [void]$ps.AddCommand('Stop-ZhOcr').Invoke()
        } finally { $ps.Dispose(); $script:ocrSpace.Dispose(); $script:ocrSpace=$null }
    }
}

function Read-ExpeditionFrame($crop) {
    $cw=$crop.Width; $ch=$crop.Height
    $rows = @(Read-ExpeditionRows $crop)
    # OCR sometimes drops the count prefix ("3x"/"1x", typically on the first rows).
    # Recover the count from the small area just left of the item name.
    foreach ($r in $rows) {
        if ($r.PSObject.Properties['GemKind']) { continue }
        if ($r.HasCount -or $r.PSObject.Properties["ZhKey"]) { continue }
        $rx = [int][Math]::Round([double]$r.ScreenX)
        $ry = [int][Math]::Round([double]$r.ScreenY - ([double]$r.H / 2))
        $bx = [Math]::Max(0, $rx - 52); $by = [Math]::Max(0, $ry - 4)
        $bw2 = [Math]::Min(58, $cw - $bx); $bh2 = [Math]::Min([int]$r.H + 8, $ch - $by)
        if ($bw2 -lt 8 -or $bh2 -lt 8) { continue }
        try {
            $sub = $crop.Clone((New-Object System.Drawing.Rectangle $bx, $by, $bw2, $bh2), [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            try {
                $cl = Get-Poe2OcrLines $sub 0 0 3.5
                $ctxt = (@($cl | ForEach-Object { $_.Text }) -join ' ')
                $cc = ConvertFrom-Poe2CountText $ctxt
                if ($cc -ge 1) { $r.Count = $cc }
                $r.HasCount = $true
            } finally { $sub.Dispose() }
        } catch { }
    }
    return $rows
}

function Show-ExpeditionRows($rows,$silent) {
    if ($script:expCancel) { return }
    Import-Trade2Prices
    $priceStates = @{}
    for ($ri = 0; $ri -lt $rows.Count; $ri++) {
        $rr = $rows[$ri]
        if ($rr.PSObject.Properties['GemKind']) {
            $priceStates[$ri] = Get-Trade2GemPrice $rr.GemKind $rr.Item ([int]$rr.GemLevel)
        }
    }
    $sigParts = New-Object System.Collections.ArrayList
    for ($ri = 0; $ri -lt $rows.Count; $ri++) {
        $rr = $rows[$ri]
        if ($priceStates.ContainsKey($ri)) {
            $st = $priceStates[$ri]
            $pv = if ($st.Status -eq 'ok') { [string]$st.Chaos } else { $st.Status }
            [void]$sigParts.Add(("{0}|{1}|{2}" -f $rr.GemKind, $rr.Item, $pv))
        } else {
            [void]$sigParts.Add(("{0}|{1}" -f $rr.Count, $rr.Item))
        }
    }
    $sig = ($sigParts -join ';')
    if ($silent -and $sig -eq $script:expLastSig) { return }
    $script:expLastSig = $sig
    if ($rows.Count -eq 0) {
        $script:expItems = @()
        Hide-ExpeditionOverlay
        if (-not $silent) { Set-ExpStatus "未检测到远征列表（确认面板已打开且标定框住整个列表）" $C_WARN }
        return
    }
    $items = @()
    $matched = 0; $categories = 0
    for ($ri = 0; $ri -lt $rows.Count; $ri++) {
        $r = $rows[$ri]
        $y = [double]$r.ScreenY
        if ($r.IsCategory) {
            $categories++
            $hint=if ($r.CategoryHint) { $r.CategoryHint } else { '未指定物品' }
            $items += [pscustomobject]@{Y=$y; Text=$r.Item; Color=$C_DIM; Sub=$hint}
            continue
        }
        if ($priceStates.ContainsKey($ri)) {
            $display=if ($r.DisplayName) { $r.DisplayName } else { $r.Item }
            $st = $priceStates[$ri]
            if ($st.Status -eq 'ok' -and [double]$st.Chaos -gt 0) {
                $matched++
                $tc = [double]$st.Chaos
                $td = if ($script:chaosPerDiv -gt 0) { $tc / $script:chaosPerDiv } else { 0 }
                $po = [pscustomobject]@{ Chaos = $tc; Divine = $td }
                $txt = Format-OverlayPrice $po $script:expPriceMode
                $col = [System.Drawing.Color]::FromArgb(200, 200, 205)
                if ($td -ge 1.0) { $col = $C_UP }
                elseif ($td -ge 0.1) { $col = $C_WARN }
                $items += [pscustomobject]@{ Y = $y; Text = $txt; Color = $col; Sub = $r.DisplayName }
            } elseif ($st.Status -eq 'pending') {
                $items += [pscustomobject]@{ Y = $y; Text = "…"; Color = $C_WARN; Sub = $display }
            } else {
                $items += [pscustomobject]@{ Y = $y; Text = "无挂单"; Color = $C_DOWN; Sub = $display }
            }
            continue
        }
        $key = $null
        if ($r.PSObject.Properties["ZhKey"]) { $key = $r.ZhKey } elseif ($script:nameIndex) { $key = Find-Poe2NameMatch $script:nameIndex $r.Item 0.85 }
        $pr = $null
        if ($key -and $script:db.ContainsKey($key)) { $pr = $script:db[$key] }
        if ($pr) {
            $matched++
            $totalC = [double]$pr.Chaos * $r.Count
            $totalD = if ($script:chaosPerDiv -gt 0) { $totalC / $script:chaosPerDiv } else { 0 }
            $po = [pscustomobject]@{ Chaos = $totalC; Divine = $totalD }
            $txt = Format-OverlayPrice $po $script:expPriceMode
            $col = $C_DIM
            if ($totalD -ge 1.0) { $col = $C_UP }
            elseif ($totalD -ge 0.1) { $col = $C_WARN }
            else { $col = [System.Drawing.Color]::FromArgb(200, 200, 205) }
            $sub = if ($r.Count -gt 1) { ("{0} x {1}" -f $r.Count, (Format-OverlayPrice $pr $script:expPriceMode)) } else { $null }
            if ($r.PSObject.Properties["ZhKey"]) {
                $sub = ("{0} {1}" -f (Get-ZhDisplay $key $(if ($script:englishUI) {"en"} elseif ($script:Language -eq "en") { "tw" } else { $script:Language })), $sub).Trim()
            }
            $items += [pscustomobject]@{ Y = $y; Text = $txt; Color = $col; Sub = $sub }
        } else {
            $items += [pscustomobject]@{ Y = $y; Text = "?"; Color = $C_DOWN; Sub = $r.Item }
        }
    }
    $script:expItems = $items
    Show-ExpeditionOverlay
    if (!$silent -or $script:expAuto) {
        $summary=if ($categories) { "另有 $categories 项未定价" } else { $rows[0].Text }
        Set-ExpStatus ("扫描完成：{0}/{1} 行有价格 · {2}" -f $matched, ($rows.Count-$categories), $summary) $C_UP
    }
}

function Invoke-ExpeditionScan([bool]$silent = $false) {
    if ($script:expScanning) { return }
    if ($silent -and ($script:ocrQueue.Contains('Expedition') -or ($script:ocrActive.Kind -eq 'Expedition' -and !$script:ocrActive.Cancelled))) {return}
    if (-not $script:expEnabled) {
        if (-not $silent) { Set-ExpStatus "远征价格检查已关闭（勾选『启用价格检查』后使用）" $C_WARN }
        return
    }
    if (-not $script:expRect) {
        if (-not $silent) { Set-ExpStatus "请先按 F8 标定远征列表面板" $C_WARN }
        return
    }
    if ($script:db.Count -eq 0) {
        if (-not $silent) { Set-ExpStatus "价格库为空，按 F10 更新" $C_WARN }
        return
    }
    $game = Get-GameWindow
    if ($silent -and !(Test-AutoCapture $game)) { return }
    if ($game -eq [IntPtr]::Zero) {
        if (-not $silent) { Set-ExpStatus "找不到 Path of Exile 2 窗口" $C_DOWN }
        return
    }
    $script:expCancel = $false
    $script:expScanning = $true
    try {
        $wr = New-Object RW.RECT
        if (-not [RW.U]::GetWindowRect($game, [ref]$wr)) { return }
        $gw = $wr.Right - $wr.Left; $gh = $wr.Bottom - $wr.Top
        if ($gw -le 0 -or $gh -le 0) { return }
        $screen = New-Object System.Drawing.Bitmap ($gw, $gh)
        try {
            $sg = [System.Drawing.Graphics]::FromImage($screen)
            $hdc = $sg.GetHdc()
            $ok = [RW.U]::PrintWindow($game, $hdc, 2)
            $sg.ReleaseHdc($hdc); $sg.Dispose()
            if (-not $ok) {
                # PrintWindow refused (black frame) in some sessions; copy the visible screen area instead
                try {
                    $sg2 = [System.Drawing.Graphics]::FromImage($screen)
                    try { $sg2.CopyFromScreen($wr.Left, $wr.Top, 0, 0, (New-Object System.Drawing.Size $gw, $gh)) } finally { $sg2.Dispose() }
                } catch { return }
            }
            $ox = [Math]::Max(0, $script:expRect.X - $wr.Left); $oy = [Math]::Max(0, $script:expRect.Y - $wr.Top)
            $cw = [Math]::Min($script:expRect.Width, $gw - $ox); $ch = [Math]::Min($script:expRect.Height, $gh - $oy)
            if ($cw -lt 20 -or $ch -lt 20) { return }
            # only read the list when the Runeshape (expedition) parchment panel is actually on screen
            $isExp = $false
            try {
                $ldE = $screen.LockBits((New-Object System.Drawing.Rectangle 0, 0, $gw, $gh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                try {
                    $st = [TK.ArmyVision]::ParchmentStats($ldE.Scan0, $ldE.Stride, $gw, $gh, $ox, $oy, $cw, $ch)
                    $isExp = ([double]$st[0] -ge 70 -and [double]$st[1] -ge 0.30)
                } finally { $screen.UnlockBits($ldE) }
            } catch { $isExp = $false }
            if (-not $isExp) {
                $script:expReader=$null
                $script:expItems = @(); $script:expLastSig = ""
                Hide-ExpeditionOverlay
                if (-not $silent) { Set-ExpStatus "未检测到远征界面（Runeshape 面板）" $C_WARN }
                return
            }
            $crop = $screen.Clone((New-Object System.Drawing.Rectangle $ox, $oy, $cw, $ch), [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            try {
                Submit-OcrWork Expedition $crop @{
                    Game=$game; Rect=$script:expRect; Reader=$script:expReader
                    Index=$script:nameIndex; Silent=$silent
                }
            } finally { $crop.Dispose() }
        } finally { $screen.Dispose() }
    } catch {
        $script:expItems = @(); $script:expLastSig = ""
        Hide-ExpeditionOverlay
        if (!$silent -or $script:Language -ne 'en') { Set-ExpStatus ("扫描失败：" + $_.Exception.Message) $C_DOWN }
    } finally {
        $script:expScanning = $false
    }
}

# ============================ army (WORLD / Island Stronghold) ============================
function Set-ArmyStatus([string]$msg, $color) { Write-KitLog "Army: $msg" "Army-$color" 5;
    try { $script:armyStatus.Text = $msg; $script:armyStatus.ForeColor = $color } catch { }
}

function Get-ArmyGeo {
    return @{
        ResX = @(1046, 1181, 1316, 1451)
        ResY = @(232, 349, 466, 583, 700, 817, 934, 1051, 1168)
        SlotX = @(433, 568, 703, 838)
        SlotY = @(@(235, 352), @(530, 647), @(834, 951), @(1133, 1250))
    }
}

function Get-ArmySlotKey([int]$i) {
    $a = [int][Math]::Floor($i / 8)
    $rem = $i % 8
    $row = [int][Math]::Floor($rem / 4)
    $col = $rem % 4
    return ("A{0}_{1}_{2}" -f $a, $row, $col)
}

# Sample, score and read ambiguous stack badges against one immutable capture.
function Invoke-ArmyVision($game,$context) {
    $shot=Get-GameWindowShot $game
    if (!$shot) {return}
    try {
        $context.Rect=$shot.Rect
        $result=Read-InteractiveOcr $shot.Bmp -Army $context
        if ($script:armyCancel -or $script:ocrClosing -or [RW.U]::GetForegroundWindow() -ne $game) {
            $script:armyCancel=$true
            return
        }
        $current=New-Object RW.RECT
        if (![RW.U]::GetWindowRect($game,[ref]$current) -or !$current.Equals($shot.Rect)) {return}
        return $result
    } finally { $shot.Bmp.Dispose() }
}

function Read-ArmyFrame($bmp,$context) {
    $shot=@{Bmp=$bmp;Rect=$context.Rect}
    if ($context.Mode -eq 'Tooltip') {
        return @{Info=(Read-ArmyTooltip $shot $context.X $context.Y)}
    }
    $rig=Get-ArmyCells $shot $true
    switch ($context.Mode) {
        'Map' {
            $rig.Match=Find-ArmyUnitMap $rig $context.Units $context.Threshold $shot
            $rig.Merges=$script:armyMerges
            $rig.Debug=$script:armyMatchDbg
        }
        'Reserve' {
            $rig.Found=Find-ArmyReserveMatch $rig $context.Unit $context.Threshold $shot
        }
        'Scan' {
            # Include earlier cells from this frame, whose titles will be read in order.
            $known=[Collections.ArrayList]::new()
            foreach ($u in $context.Units) { if ($u.Sig) {[void]$known.Add($u.Sig)} }
            foreach ($cell in $rig.Cells) {
                if (!$cell.Occ -or !$cell.Sig) {continue}
                if ($cell.Kind -eq 'R') {
                    $similar=[Collections.Generic.HashSet[double[]]]::new()
                    $duplicate=$false
                    foreach ($sig in $context.Seen) {
                        if ([TK.ArmyVision]::Corr($cell.Sig,$sig) -ge 0.9999) { $duplicate=$true; break }
                    }
                    foreach ($sig in $known) {
                        if ([TK.ArmyVision]::Corr($cell.Sig,$sig) -ge 0.85) {[void]$similar.Add($sig)}
                    }
                    $cell | Add-Member NoteProperty Similar $similar
                    $cell | Add-Member NoteProperty Duplicate $duplicate
                }
                [void]$known.Add($cell.Sig)
            }
        }
    }
    return $rig
}

function Get-ArmyCells($shot, [bool]$withSig) {
    $bmp = $shot.Bmp; $wr = $shot.Rect
    $ww = $bmp.Width; $wh = $bmp.Height
    $geo = Get-ArmyGeo
    $sx = $ww / 2560.0; $sy = $wh / 1440.0
    $cells = New-Object System.Collections.ArrayList
    $rowYs = @()
    $ld = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $ww, $wh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $rowYs = @([TK.ArmyVision]::ReserveRowCenters($ld.Scan0, $ld.Stride, $ww, $wh))
        for ($r = 0; $r -lt $rowYs.Count; $r++) {
            for ($c = 0; $c -lt 4; $c++) {
                $x = [int][Math]::Round($geo.ResX[$c] * $sx)
                $y = [int]$rowYs[$r]
                $std = [TK.ArmyVision]::RegionStd($ld.Scan0, $ld.Stride, $ww, $wh, $x, $y, 40, 40)
                $occ = ($std -ge 14)
                $sig = $null
                $sigAlt = $null
                if ($occ -and $withSig) {
                    $sig = [TK.ArmyVision]::CellSig($ld.Scan0, $ld.Stride, $ww, $wh, $x, $y)
                    $sigAlt = New-Object System.Collections.ArrayList
                    foreach ($dy in @(-8, -7, -6, -5, -4, -3, -2, 1, 2, 3, 4, 5, 6, 7, 8)) { [void]$sigAlt.Add([TK.ArmyVision]::CellSig($ld.Scan0, $ld.Stride, $ww, $wh, $x, ($y + $dy))) }
                }
                [void]$cells.Add([pscustomobject]@{ Kind = "R"; Army = -1; Row = $r; Col = $c; Key = ("R{0}_{1}" -f $r, $c); X = ($wr.Left + $x); Y = ($wr.Top + $y); Occ = $occ; Sig = $sig; SigAlt = $sigAlt })
            }
        }
        for ($a = 0; $a -lt 4; $a++) {
            for ($row = 0; $row -lt 2; $row++) {
                for ($c = 0; $c -lt 4; $c++) {
                    $x = [int][Math]::Round($geo.SlotX[$c] * $sx)
                    $y = [int][Math]::Round($geo.SlotY[$a][$row] * $sy)
                    $std = [TK.ArmyVision]::RegionStd($ld.Scan0, $ld.Stride, $ww, $wh, $x, $y, 40, 40)
                    $occ = ($std -ge 14)
                    $sig = $null
                    $sigAlt = $null
                    if ($occ -and $withSig) {
                        $sig = [TK.ArmyVision]::CellSig($ld.Scan0, $ld.Stride, $ww, $wh, $x, $y)
                        $sigAlt = New-Object System.Collections.ArrayList
                        foreach ($dy in @(-8, -7, -6, -5, -4, -3, -2, 1, 2, 3, 4, 5, 6, 7, 8)) { [void]$sigAlt.Add([TK.ArmyVision]::CellSig($ld.Scan0, $ld.Stride, $ww, $wh, $x, ($y + $dy))) }
                    }
                    [void]$cells.Add([pscustomobject]@{ Kind = "A"; Army = $a; Row = $row; Col = $c; Key = ("A{0}_{1}_{2}" -f $a, $row, $c); X = ($wr.Left + $x); Y = ($wr.Top + $y); Occ = $occ; Sig = $sig; SigAlt = $sigAlt })
                }
            }
        }
    } finally { $bmp.UnlockBits($ld) }
    return @{ Rect = $wr; W = $ww; H = $wh; Cells = $cells; RowYs = $rowYs }
}

function Send-ArmyWheel([IntPtr]$hwnd, [int]$notches) {
    $wr = New-Object RW.RECT
    if (-not [RW.U]::GetWindowRect($hwnd, [ref]$wr)) { return }
    $sx = ($wr.Right - $wr.Left) / 2560.0; $sy = ($wr.Bottom - $wr.Top) / 1440.0
    [void][RW.U]::SetCursorPos([int]($wr.Left + [Math]::Round(1200 * $sx)), [int]($wr.Top + [Math]::Round(700 * $sy)))
    Start-Sleep -Milliseconds 160
    [RW.U]::Wheel($notches)
}

function Get-ArmySlotCenter([IntPtr]$hwnd, [int]$slot) {
    $wr = New-Object RW.RECT
    if (-not [RW.U]::GetWindowRect($hwnd, [ref]$wr)) { return $null }
    $sx = ($wr.Right - $wr.Left) / 2560.0; $sy = ($wr.Bottom - $wr.Top) / 1440.0
    $geo = Get-ArmyGeo
    $a = [int][Math]::Floor($slot / 8); $rem = $slot % 8
    $row = [int][Math]::Floor($rem / 4); $col = $rem % 4
    return @{ X = [int]($wr.Left + [Math]::Round($geo.SlotX[$col] * $sx)); Y = [int]($wr.Top + [Math]::Round($geo.SlotY[$a][$row] * $sy)) }
}

function Find-ArmyReserveCell([IntPtr]$hwnd, $units, [int]$uid, [double]$thr) {
    $unit = $units[$uid]
    if (-not $unit -or -not $unit.Sig) { return $null }
    Send-ArmyWheel $hwnd 40
    Start-Sleep -Milliseconds 450
    $prevHash = ""
    for ($it = 0; $it -lt 30; $it++) {
        if (Test-ArmyCancel) { return $null }
        [void][RW.U]::SetCursorPos(1275, 12)
        Start-Sleep -Milliseconds 320
        $rig = Invoke-ArmyVision $hwnd @{Mode='Reserve';Unit=$unit;Threshold=$thr}
        if (-not $rig) { return $null }
        $hash = (@($rig.RowYs) -join ",")
        if ($it -gt 0 -and $hash -eq $prevHash) { break }
        $prevHash = $hash
        if ($rig.Found) {return $rig.Found}
        Send-ArmyWheel $hwnd -8
        Start-Sleep -Milliseconds 450
    }
    return $null
}

function Find-ArmyReserveMatch($rig,$unit,$thr,$shot) {
    $near = $null; $nearV = -2.0
    foreach ($cell in $rig.Cells) {
        if ($cell.Kind -ne 'R' -or -not $cell.Occ -or -not $cell.Sig) { continue }
        $v = [TK.ArmyVision]::Corr($cell.Sig, $unit.Sig)
        if ($cell.SigAlt) { foreach ($s in $cell.SigAlt) { $vv = [TK.ArmyVision]::Corr($s, $unit.Sig); if ($vv -gt $v) { $v = $vv } } }
        if ($v -ge $thr) { return $cell }
        if ($v -gt $nearV) { $nearV = $v; $near = $cell }
    }
    if ($near -and $nearV -ge ($thr - 0.09) -and [int]$unit.Per -gt 0) {
        # Partially clipped bottom row: signature dips below the threshold. Match by the
        # stack number printed under the card instead.
        $needCnt = [int][Math]::Round([double]$unit.Total / [double]$unit.Per)
        if ($needCnt -gt 0 -and (Read-ArmyCardCount $shot $near) -eq $needCnt) { return $near }
    }
}

function Find-ArmyPower($lines) {
    $rxVal = '(\d[\d,]*)\s*\(\s*(\d[\d,]*)\s*\)'
    $rxFix = { param($t) [regex]::Replace([string]$t, '([Il|]{1,4})(\s*\()', { param($mm) ((($mm.Groups[1].Value) -replace '[Il|]', '1') + $mm.Groups[2].Value) }) }
    foreach ($ln in $lines) {
        $m = [regex]::Match((& $rxFix ([string]$ln.Text)), $rxVal)
        if ($m.Success) {
            return @{ Per = [int]($m.Groups[1].Value -replace ',', ''); Total = [int]($m.Groups[2].Value -replace ',', ''); Y = [int]$ln.Y; X = [int]$ln.X }
        }
    }
    $sorted = @($lines | Sort-Object { [int]$_.Y }, { [double]$_.X })
    $used = New-Object bool[] $sorted.Count
    for ($li = 0; $li -lt $sorted.Count; $li++) {
        if ($used[$li]) { continue }
        $band = New-Object System.Collections.ArrayList
        [void]$band.Add($sorted[$li]); $used[$li] = $true
        for ($lj = $li + 1; $lj -lt $sorted.Count; $lj++) {
            if ($used[$lj]) { continue }
            if ([Math]::Abs([int]$sorted[$lj].Y - [int]$sorted[$li].Y) -le 13) { [void]$band.Add($sorted[$lj]); $used[$lj] = $true }
        }
        $joined = (@($band | Sort-Object { [double]$_.X } | ForEach-Object { [string]$_.Text }) -join ' ')
        $m = [regex]::Match((& $rxFix $joined), $rxVal)
        if ($m.Success) {
            return @{ Per = [int]($m.Groups[1].Value -replace ',', ''); Total = [int]($m.Groups[2].Value -replace ',', ''); Y = [int]$sorted[$li].Y; X = [int]$sorted[$li].X }
        }
    }
    return $null
}

function Find-ArmyPowerStrip($crop, $lines, [int]$offX, [int]$offY) {
    $powLn = $null
    foreach ($ln in $lines) { if ([string]$ln.Text -match '(?i)POW') { $powLn = $ln; break } }
    if (-not $powLn) { return $null }
    $lx = [int][double]$powLn.X - $offX
    $ly = [int][double]$powLn.Y - $offY
    $cw = $crop.Width; $ch = $crop.Height
    $bx = [Math]::Max(0, $lx + 12); $by = [Math]::Max(0, $ly - 12)
    $bw2 = [Math]::Min($cw - $bx, 220); $bh2 = [Math]::Min($ch - $by, 52)
    if ($bw2 -le 40 -or $bh2 -le 20) { return $null }
    $crop2 = $crop.Clone((New-Object System.Drawing.Rectangle $bx, $by, $bw2, $bh2), [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        foreach ($sc2 in @(1.5, 2.5)) {
            $lines2 = @(Get-Poe2OcrLines $crop2 ($offX + $bx) ($offY + $by) $sc2)
            $hit = Find-ArmyPower $lines2
            if ($hit) { return $hit }
        }
    } finally { $crop2.Dispose() }
    return $null
}

function Read-ArmyTooltip($shot, [int]$x, [int]$y) {
    $wr=$shot.Rect
    $ww = $wr.Right - $wr.Left; $wh = $wr.Bottom - $wr.Top
    $rx = $x - $wr.Left; $ry = $y - $wr.Top
    $x0 = [Math]::Max(0, $rx - 620); $y0 = [Math]::Max(0, $ry - 980)
    $x1 = [Math]::Min($ww, $rx + 800); $y1 = [Math]::Min($wh, $ry + 300)
    $w = $x1 - $x0; $hh = $y1 - $y0
    if ($w -lt 40 -or $hh -lt 40) { return $null }
    $bmp=$shot.Bmp
    $rect = New-Object System.Drawing.Rectangle $x0, $y0, $w, $hh
    $crop = $bmp.Clone($rect, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $per = -1; $total = -1; $pery = -1; $lines = @()
    try {
        foreach ($sc in @(1.0, 1.25, 1.5)) {
            $lines = @(Get-Poe2OcrLines $crop ($wr.Left + $x0) ($wr.Top + $y0) $sc)
            if ($lines.Count -eq 0) { continue }
            $hit = Find-ArmyPower $lines
            if (-not $hit -and $sc -eq 1.0) {
                # Whole-crop OCR sometimes drops the short POWER value line; narrow strip fallback right away.
                $hit = Find-ArmyPowerStrip $crop $lines ($wr.Left + $x0) ($wr.Top + $y0)
            }
            if ($hit) { $per = $hit.Per; $total = $hit.Total; $pery = $hit.Y; break }
        }
        if ($per -lt 0) {
            $hit = Find-ArmyPowerStrip $crop $lines ($wr.Left + $x0) ($wr.Top + $y0)
            if ($hit) { $per = $hit.Per; $total = $hit.Total; $pery = $hit.Y }
        }
        if ($per -lt 0) {
            # Windows OCR sometimes drops the short "N (M)" POWER value completely (e.g. single
            # digit values like "7 (7)"). Fall back to pixel digit recognition right of POWER:.
            $lineP = $null
            foreach ($ln in $lines) { if ([string]$ln.Text -match '(?i)POW') { $lineP = $ln; break } }
            if (-not $lineP) {
                $l0 = @(Get-Poe2OcrLines $crop ($wr.Left + $x0) ($wr.Top + $y0) 1.0)
                foreach ($ln in $l0) { if ([string]$ln.Text -match '(?i)POW') { $lineP = $ln; break } }
            }
            if ($lineP) {
                $pxc = [int]$lineP.X - ($wr.Left + $x0); $pyc = [int]$lineP.Y - ($wr.Top + $y0)
                $pwc = [int]$lineP.W; $phc = [int]$lineP.H
                $rx0 = [Math]::Max(0, $pxc + $pwc + 50); $rx1 = [Math]::Min($w, $pxc + $pwc + 245)
                $ry0 = [Math]::Max(0, $pyc - 9); $ry1 = [Math]::Min($hh, $pyc + $phc + 9)
                if (($rx1 - $rx0) -gt 20 -and ($ry1 - $ry0) -gt 8) {
                    $ldP = $crop.LockBits((New-Object System.Drawing.Rectangle 0, 0, $w, $hh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
                    try { $ds = [TK.StashVision]::DigitSplit($ldP.Scan0, $ldP.Stride, $w, $hh, 1.0, $rx0, $ry0, $rx1, $ry1, 11, 22) }
                    finally { $crop.UnlockBits($ldP) }
                    if ($ds -and $ds.IndexOf('|') -gt 0) {
                        $pp = $ds.Split('|')
                        $per = [int]$pp[0]; $total = [int]$pp[1]; $pery = [int]$lineP.Y
                    }
                }
            }
        }
    } finally { $crop.Dispose() }
    if ($per -lt 0) { return @{ Ok = $false; Per = 0; Total = 0; Title = ""; Type = 0 } }
    $powX = -1
    foreach ($ln in $lines) {
        if ([string]$ln.Text -match '(?i)POW') { $powX = [int]$ln.X; break }
    }
    $title = $null; $bestD = 9999
    foreach ($ln in $lines) {
        $t = [string]$ln.Text
        if ([int]$ln.H -lt 16) { continue }
        if ($t -notmatch '[A-Za-z]') { continue }
        if ($t -cmatch '[a-z]') { continue }
        $yy = [int]$ln.Y
        if ($yy -le ($pery - 230) -or $yy -ge ($pery - 80)) { continue }
        if ($powX -gt 0 -and ([int]$ln.X -lt ($powX - 560) -or [int]$ln.X -gt ($powX + 160))) { continue }
        $d = [Math]::Abs($yy - ($pery - 139))
        if ($d -lt $bestD) { $bestD = $d; $title = $ln }
    }
    if (-not $title) {
        foreach ($ln in $lines) {
            $t = [string]$ln.Text
            if ([int]$ln.H -lt 16) { continue }
            if ($t -notmatch '[A-Za-z]') { continue }
            if ($t -cmatch '[a-z]') { continue }
            $yy = [int]$ln.Y
            if ($yy -le ($pery - 230) -or $yy -ge ($pery - 80)) { continue }
            $d = [Math]::Abs($yy - ($pery - 139))
            if ($d -lt $bestD) { $bestD = $d; $title = $ln }
        }
    }
    if (-not $title -and $powX -gt 0) {
        # Focused OCR around the title row (title may be dropped by whole-crop OCR too).
        $px = $powX - ($wr.Left + $x0); $py = $pery - ($wr.Top + $y0)
        $tx = [Math]::Max(0, $px - 520); $ty = [Math]::Max(0, $py - 245)
        $tw = [Math]::Min($w - $tx, 700); $th = [Math]::Min($hh - $ty, 180)
        if ($tw -gt 80 -and $th -gt 40) {
            $crop3 = $bmp.Clone((New-Object System.Drawing.Rectangle ($x0 + $tx), ($y0 + $ty), $tw, $th), [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            try {
                foreach ($sc3 in @(1.5, 2.0)) {
                    $lines3 = @(Get-Poe2OcrLines $crop3 ($wr.Left + $x0 + $tx) ($wr.Top + $y0 + $ty) $sc3)
                    foreach ($ln in $lines3) {
                        $t = [string]$ln.Text
                        if ([int]$ln.H -lt 16) { continue }
                        if ($t -notmatch '[A-Za-z]') { continue }
                        if ($t -cmatch '[a-z]') { continue }
                        $yy = [int]$ln.Y
                        if ($yy -le ($pery - 230) -or $yy -ge ($pery - 80)) { continue }
                        if ([int]$ln.X -lt ($powX - 560) -or [int]$ln.X -gt ($powX + 160)) { continue }
                        $d = [Math]::Abs($yy - ($pery - 139))
                        if ($d -lt $bestD) { $bestD = $d; $title = $ln }
                    }
                    if ($title) { break }
                }
            } finally { $crop3.Dispose() }
        }
    }
    $titleText = ""
    $type = 0
    if ($title) {
        $titleText = [string]$title.Text
        $bw = $bmp.Width; $bh = $bmp.Height
        $ld2 = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $bw, $bh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $ttx = [int]$title.X - $wr.Left
            $tty = [int]$title.Y - $wr.Top
            $type = [TK.ArmyVision]::ClassifyWeapon($ld2.Scan0, $ld2.Stride, $bw, $bh, $ttx, $tty, [int]$title.H)
        } finally { $bmp.UnlockBits($ld2) }
    }
    return @{ Ok = $true; Per = $per; Total = $total; Title = $titleText; Type = $type }
}

function Read-ArmyCardCount($shot, $cell) {
    $bmp=$shot.Bmp
    $ww = $bmp.Width; $wh = $bmp.Height
    $sx = $ww / 2560.0; $sy = $wh / 1440.0
    $cx = ($cell.X - $shot.Rect.Left) / $sx; $cy = ($cell.Y - $shot.Rect.Top) / $sy
    $ld = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $ww, $wh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $txt = [TK.StashVision]::FindNumbersIn($ld.Scan0, $ld.Stride, $ww, $wh, $sx, ($cx - 60), ($cy + 6), ($cx + 60), ($cy + 56))
    } finally { $bmp.UnlockBits($ld) }
    $best = -1
    foreach ($ln in ([string]$txt -split "`n")) {
        $ln = $ln.Trim()
        if (-not $ln) { continue }
        $parts = $ln -split ','
        if ($parts.Length -lt 3) { continue }
        $v = 0
        if ([int]::TryParse($parts[2], [ref]$v)) { if ($v -gt $best) { $best = $v } }
    }
    return $best
}

function Test-ArmyCancel {
    try {
        if ($script:armyCancel) { return $true }
        $f7 = ((([int][RW.U]::GetAsyncKeyState(0x76) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x76))
        if ($f7 -and -not $script:armyF7Held) { $script:armyCancel = $true; return $true }
        $script:armyF7Held = $f7
        $f9 = ((([int][RW.U]::GetAsyncKeyState(0x78) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x78))
        if ($f9 -and -not $script:armyF9Held) { $script:armyCancel = $true; return $true }
        $script:armyF9Held = $f9
    } catch { }
    return $false
}

function Build-ArmyPlan {
    $units = @($script:armyUnits)
    $plan = New-Object int[] 32
    for ($i = 0; $i -lt 32; $i++) { $plan[$i] = -1 }
    $used = New-Object bool[] $units.Count
    if ($units.Count -eq 0) { $script:armyPlan = $plan; return }
    # "Your Army" (army index 0, slots 0..7) is left exactly as it is. Only Althea / Vandros /
    # Castrian (armies 1..3) get auto-filled, using reserve units and units already placed in
    # those three armies (units currently sitting in Your Army are not moved out).
    $pool = @($units | Where-Object { $_.ok -and -not ($_.Kind -eq 'A' -and [int]$_.Army -eq 0) })
    $melee = @($pool | Where-Object { $_.Type -eq 1 } | Sort-Object @{ Expression = { [int]$_.Total }; Descending = $true }, @{ Expression = { [int]$_.Per }; Descending = $true })
    $ranged = @($pool | Where-Object { $_.Type -eq 2 } | Sort-Object @{ Expression = { [int]$_.Total }; Descending = $true }, @{ Expression = { [int]$_.Per }; Descending = $true })
    $mIdx = 0; $rIdx = 0
    for ($a = 1; $a -lt 4; $a++) {
        for ($c = 0; $c -lt 4; $c++) {
            if ($mIdx -lt $melee.Count) { $plan[$a * 8 + $c] = [int]$melee[$mIdx].Id; $used[$melee[$mIdx].Id] = $true; $mIdx++ }
        }
        for ($c = 0; $c -lt 4; $c++) {
            if ($rIdx -lt $ranged.Count) { $plan[$a * 8 + 4 + $c] = [int]$ranged[$rIdx].Id; $used[$ranged[$rIdx].Id] = $true; $rIdx++ }
        }
    }
    $rest = @($pool | Where-Object { -not $used[$_.Id] } | Sort-Object @{ Expression = { [int]$_.Total }; Descending = $true })
    $ri = 0
    for ($i = 8; $i -lt 32; $i++) {
        if ($plan[$i] -ge 0) { continue }
        if ($ri -lt $rest.Count) { $plan[$i] = [int]$rest[$ri].Id; $used[$rest[$ri].Id] = $true; $ri++ }
    }
    $script:armyPlan = $plan
}

function Show-ArmyPlanSummary {
    if (-not $script:armyInfo) { return }
    $units = @($script:armyUnits)
    if ($units.Count -eq 0) { $script:armyInfo.Text = "尚未扫描。打开军队界面后按 F7。"; return }
    $na = @("我的军队 Your Army", "Althea's Army", "Vandros's Army", "Castrian's Army")
    $sb = New-Object System.Text.StringBuilder
    $bad = @($units | Where-Object { -not $_.ok -and -not $_.Merged }).Count
    if ($script:armyPlan -and $bad -eq 0) {
        [void]$sb.AppendLine("我的军队 Your Army  忽略（保持原样，不参与自动填充）")
        for ($a = 1; $a -lt 4; $a++) {
            $tot = 0; $lineM = @(); $lineR = @()
            for ($c = 0; $c -lt 4; $c++) {
                $uid = [int]$script:armyPlan[$a * 8 + $c]
                if ($uid -ge 0) { $u = $units[$uid]; $tot += [int]$u.Total; $lineM += ("{0} {1:N0}" -f $u.Title, [int]$u.Total) }
                $uid = [int]$script:armyPlan[$a * 8 + 4 + $c]
                if ($uid -ge 0) { $u = $units[$uid]; $tot += [int]$u.Total; $lineR += ("{0} {1:N0}" -f $u.Title, [int]$u.Total) }
            }
            [void]$sb.AppendLine(("{0}  总战力 {1:N0}" -f $na[$a], $tot))
            [void]$sb.AppendLine("  近战: " + ($lineM -join " | "))
            [void]$sb.AppendLine("  远程: " + ($lineR -join " | "))
        }
    } else {
        [void]$sb.AppendLine(("扫描到 {0} 个单位。" -f $units.Count))
        if ($bad -gt 0) {
            [void]$sb.AppendLine(("有 {0} 个单位的提示条未能读取，请重新按 F7 扫描。" -f $bad))
            [void]$sb.AppendLine("未读取: " + ((@($units | Where-Object { -not $_.ok -and -not $_.Merged } | ForEach-Object { $_.Key })) -join ", "))
        }
    }
    $script:armyInfo.Text = $sb.ToString()
}

function Find-ArmyUnitMap($rig, $units, [double]$thr, $shot = $null) {
    $occ = @($rig.Cells | Where-Object { $_.Occ -and $_.Sig -and -not ($_.Kind -eq 'A' -and [int]$_.Army -eq 0) })
    $c2u = @{}; $u2c = @{}
    $script:armyMatchDbg = ""
    $script:armyMerges = @()
    foreach ($cell in $occ) {
        $best = -1; $bestV = -2.0; $second = -2.0
        for ($u = 0; $u -lt $units.Count; $u++) {
            $sigU = $units[$u].Sig
            if (-not $sigU) { continue }
            $v = [TK.ArmyVision]::Corr($cell.Sig, $sigU)
            if ($cell.SigAlt) { foreach ($s in $cell.SigAlt) { $vv = [TK.ArmyVision]::Corr($s, $sigU); if ($vv -gt $v) { $v = $vv } } }
            if ($v -gt $bestV) { $second = $bestV; $bestV = $v; $best = $u }
            elseif ($v -gt $second) { $second = $v }
        }
        if ($best -lt 0) { $script:armyMatchDbg = ("{0}: no unit signature" -f $cell.Key); return $null }
        if ($bestV -lt $thr) {
            # A partially clipped card (e.g. the bottom row of the reserve list) correlates
            # below the normal threshold with the full-card signature recorded by the scan.
            # Rescue it by reading the stack number printed under the card and keeping the
            # candidate unit whose Total/Per equals that number.
            $resc = -1
            if ($shot -and $bestV -ge ($thr - 0.09)) {
                $dcR = Read-ArmyCardCount $shot $cell
                if ($dcR -gt 0) {
                    $rb = -1; $rbv = -1.0
                    for ($u = 0; $u -lt $units.Count; $u++) {
                        $uu = $units[$u]
                        if (-not $uu.Sig -or [int]$uu.Per -le 0) { continue }
                        if ([int][Math]::Round([double]$uu.Total / [double]$uu.Per) -ne $dcR) { continue }
                        $v = [TK.ArmyVision]::Corr($cell.Sig, $uu.Sig)
                        if ($cell.SigAlt) { foreach ($s in $cell.SigAlt) { $vv = [TK.ArmyVision]::Corr($s, $uu.Sig); if ($vv -gt $v) { $v = $vv } } }
                        if ($v -gt $rbv) { $rbv = $v; $rb = $u }
                    }
                    if ($rb -ge 0 -and $rbv -ge ($thr - 0.09)) { $resc = $rb }
                }
            }
            if ($resc -lt 0) {
                # The bottom row of the reserve list is partially clipped by the panel edge:
                # its signature never reaches the normal threshold. Leave that cell unmapped
                # (rather than aborting the fill); units in it are found via the scrolling
                # reserve search (Find-ArmyReserveCell) when actually needed.
                $script:armyMatchDbg = ("{0}: low corr {1:N3} skipped (best id {2}, second {3:N3})" -f $cell.Key, $bestV, $best, $second)
                continue
            }
            $best = $resc
            $c2u[$cell.Key] = $best
            if (-not $u2c.ContainsKey($best)) { $u2c[$best] = $cell }
            continue
        }
        if (($bestV - $second) -lt 0.02 -and $bestV -lt 0.9995) {
            # Signatures of same-art stacks are very close; disambiguate with the card count.
            $fixed = -1; $dispCnt = -1
            if ($shot) {
                $dispCnt = Read-ArmyCardCount $shot $cell
                if ($dispCnt -gt 0) {
                    # Count-first: among all units whose stack count equals the OCR'd card number,
                    # pick the best signature match.
                    $bc = -1; $bcv = -1.0
                    for ($u = 0; $u -lt $units.Count; $u++) {
                        $uu = $units[$u]
                        if (-not $uu.Sig) { continue }
                        if ([int]$uu.Per -le 0) { continue }
                        if ([int][Math]::Round([double]$uu.Total / [double]$uu.Per) -ne $dispCnt) { continue }
                        $v = [TK.ArmyVision]::Corr($cell.Sig, $uu.Sig)
                        if ($cell.SigAlt) { foreach ($s in $cell.SigAlt) { $vv = [TK.ArmyVision]::Corr($s, $uu.Sig); if ($vv -gt $v) { $v = $vv } } }
                        if ($v -gt $bcv) { $bcv = $v; $bc = $u }
                    }
                    if ($bc -ge 0 -and $bcv -ge ($thr - 0.06)) { $fixed = $bc }
                }
                if ($fixed -lt 0) {
                    $cand = @()
                    for ($u = 0; $u -lt $units.Count; $u++) {
                        $sigU = $units[$u].Sig
                        if (-not $sigU) { continue }
                        $v = [TK.ArmyVision]::Corr($cell.Sig, $sigU)
                        if ($cell.SigAlt) { foreach ($s in $cell.SigAlt) { $vv = [TK.ArmyVision]::Corr($s, $sigU); if ($vv -gt $v) { $v = $vv } } }
                        if ($v -ge ($bestV - 0.03)) { $cand += @{ Id = $u; V = $v } }
                    }
                    if ($cand.Count -ge 2 -and $dispCnt -gt 0) {
                        $hits = @($cand | Where-Object { $u = $units[$_.Id]; [int]$u.Per -gt 0 -and ([int][Math]::Round([double]$u.Total / [double]$u.Per) -eq $dispCnt) })
                        if ($hits.Count -eq 1) { $fixed = [int]$hits[0].Id }
                        elseif ($hits.Count -gt 1) {
                            $hs = @($hits | Sort-Object @{ Expression = { $_.V }; Descending = $true })
                            if (($hs[0].V - $hs[1].V) -ge 0.004) { $fixed = [int]$hs[0].Id }
                        }
                    }
                    if ($fixed -lt 0 -and $cand.Count -ge 2 -and $cand.Count -le 12 -and $dispCnt -gt 0) {
                        # The game auto-merges same-type stacks: a merged card's count is the sum of
                        # several scanned records. Find the matching subset and report it as a merge.
                        $ids = @($cand | ForEach-Object { [int]$_.Id })
                        $n = $ids.Count
                        $found = $null
                        for ($mask = 1; $mask -lt (1 -shl $n); $mask++) {
                            $sum = 0; $mem = @()
                            for ($b = 0; $b -lt $n; $b++) {
                                if (($mask -band (1 -shl $b)) -ne 0) {
                                    $uu = $units[$ids[$b]]
                                    if ([int]$uu.Per -le 0) { continue }
                                    $sum += [int][Math]::Round([double]$uu.Total / [double]$uu.Per)
                                    $mem += $ids[$b]
                                }
                            }
                            if ($sum -eq $dispCnt -and $mem.Count -ge 2) { $found = $mem; break }
                        }
                        if ($found) {
                            $rep = $found[0]
                            foreach ($m in $found) { if ([int]$units[$m].Total -gt [int]$units[$rep].Total) { $rep = $m } }
                            $tot = 0
                            foreach ($m in $found) { $tot += [int]$units[$m].Total }
                            $script:armyMerges += @{ Rep = $rep; Members = $found; Sig = $cell.Sig; SigAlt = $cell.SigAlt; Total = $tot; Key = $cell.Key; Count = $dispCnt }
                            $fixed = $rep
                        }
                    }
                }
            }
            if ($fixed -lt 0) {
                $cd = ""
                if ($shot -and $cand) { $cd = (@($cand | ForEach-Object { $uu = $units[$_.Id]; ("{0}:{1}:{2}/{3}" -f $_.Id, $uu.Title, $uu.Total, $uu.Per) }) -join "; ") }
                $script:armyMatchDbg = ("{0}: ambiguous {1:N3} vs {2:N3} cnt {3} cand[{4}]" -f $cell.Key, $bestV, $second, $dispCnt, $cd)
                return $null
            }
            $best = $fixed
        }
        $c2u[$cell.Key] = $best
        if (-not $u2c.ContainsKey($best)) { $u2c[$best] = $cell }
    }
    return @{ C2U = $c2u; U2C = $u2c }
}

function Stop-Army {
    $script:armyCancel = $true
}

function Clear-Army {
    $script:armyCancel = $true
    if (-not $script:armyScanning -and -not $script:armyFilling) {
        $script:armyUnits = @(); $script:armyPlan = $null
        Show-ArmyPlanSummary
        Set-ArmyStatus "已清除军队扫描结果" $C_DIM
    }
}

function Scan-Army {
    if ($script:armyScanning -or $script:armyFilling -or $script:inTooltipRead) { return }
    $game = Get-GameWindow
    if ($game -eq [IntPtr]::Zero) { Set-ArmyStatus "找不到 Path of Exile 2 窗口" $C_DOWN; return }
    $script:armyScanning = $true; $script:armyCancel = $false
    try { $script:armyF7Held = ((([int][RW.U]::GetAsyncKeyState(0x76) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x76)) } catch { $script:armyF7Held = $false }
    try { $script:armyF9Held = ((([int][RW.U]::GetAsyncKeyState(0x78) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x78)) } catch { $script:armyF9Held = $false }
    $oldCur = $null; $wasVisible = $false
    try {
        if (-not (Initialize-Poe2Ocr)) { Set-ArmyStatus "OCR 不可用" $C_DOWN; return }
        if (-not (Test-ArmyScreen $game)) { Set-ArmyStatus "未检测到军队界面（请打开 WORLD / Island Stronghold 军队面板）" $C_WARN; return }
        [void][RW.U]::SetForegroundWindow($game)
        Start-Sleep -Milliseconds 220
        try { $oldCur = [System.Windows.Forms.Cursor]::Position } catch { }
        if ($script:form.Visible -and $script:form.Left -gt -10000 -and $script:form.Top -gt -10000) { $script:formPosLeft = $script:form.Left; $script:formPosTop = $script:form.Top }
        $wasVisible = $script:form.Visible
        try { $script:form.Hide() } catch { }
        Send-ArmyWheel $game 40
        Start-Sleep -Milliseconds 500
        [void][RW.U]::SetCursorPos(1275, 12)
        Start-Sleep -Milliseconds 400
        $units = New-Object System.Collections.ArrayList
        $seenSigs = New-Object System.Collections.ArrayList
        $doneN = 0
        $prevHash = ""
        $anyRig = $false
        for ($scroll = 0; $scroll -lt 40; $scroll++) {
            if (Test-ArmyCancel) { break }
            $rig = Invoke-ArmyVision $game @{Mode='Scan';Units=$units;Seen=$seenSigs}
            if (-not $rig) { break }
            $hash = ("{0}|{1}" -f (@($rig.RowYs) -join ","), (@($rig.Cells | Where-Object { $_.Occ -and $_.Kind -eq 'R' } | ForEach-Object { $_.Key }) -join ";"))
            if ($scroll -gt 0 -and $hash -eq $prevHash) { break }
            $prevHash = $hash
            if (-not $anyRig) {
                $anyRig = $true
                $tot0 = @($rig.Cells | Where-Object { $_.Occ }).Count
                if ($tot0 -lt 4) { Set-ArmyStatus "未检测到军队界面（请打开 WORLD / Island Stronghold 军队面板）" $C_WARN; return }
                Set-ArmyStatus ("正在扫描军队，已发现 {0} 个单位…" -f $tot0) $C_DIM
            }
            foreach ($cell in $rig.Cells) {
                if (Test-ArmyCancel) { break }
                if (-not $cell.Occ) { continue }
                if ($cell.Kind -eq 'A' -and [int]$cell.Army -eq 0) { continue }
                if ($cell.Kind -eq 'A' -and $scroll -gt 0) { continue }
                if ($cell.Duplicate) {continue}
                $doneN++
                Set-ArmyStatus ("正在扫描军队：第 {0} 个单位…" -f ($units.Count + 1)) $C_DIM
                [void][RW.U]::SetCursorPos($cell.X, $cell.Y)
                [void][RW.U]::SetCursorPos(($cell.X + 2), ($cell.Y + 2))
                $info = $null
                for ($try = 0; $try -lt 4; $try++) {
                    if ($try -gt 0) {
                        [void][RW.U]::SetCursorPos(1275, 12)
                        Start-Sleep -Milliseconds 70
                        [void][RW.U]::SetCursorPos($cell.X, $cell.Y)
                        [void][RW.U]::SetCursorPos(($cell.X + 1 + ($try % 2)), ($cell.Y + 2))
                    }
                    Start-Sleep -Milliseconds 55
                    $info = (Invoke-ArmyVision $game @{Mode='Tooltip';X=$cell.X;Y=$cell.Y}).Info
                    if ($script:armyCancel -or ($info -and $info.Ok)) { break }
                }
                if ($script:armyCancel) {break}
                $ok = ($info -and $info.Ok)
                if ($ok -and $cell.Kind -eq 'R') {
                    # A partially clipped bottom row can be re-read after scrolling with a slightly
                    # different signature (same card, less/more of it visible). De-duplicate by
                    # unit identity instead of trusting the pixel signature match.
                    $dupU = $null
                    foreach ($eu in $units) {
                        if (-not $eu.ok) { continue }
                        if ([int]$eu.Per -ne [int]$info.Per -or [int]$eu.Total -ne [int]$info.Total) { continue }
                        if (([string]$eu.Title).Trim() -eq ([string]$info.Title).Trim()) { $dupU = $eu; break }
                        if ($eu.Sig -and $cell.Sig) {
                            if ($cell.Similar.Contains($eu.Sig)) { $dupU = $eu; break }
                        }
                    }
                    if ($dupU) {
                        if ($cell.Sig) { $dupU.Sig = $cell.Sig }
                        continue
                    }
                }
                $u = [pscustomobject]@{
                    Id = $units.Count; Key = $cell.Key; Kind = $cell.Kind; Army = $cell.Army; Row = $cell.Row; Col = $cell.Col
                    Sig = $cell.Sig; ok = [bool]$ok
                    Type = $(if ($ok) { [int]$info.Type } else { 0 })
                    Per = $(if ($ok) { [int]$info.Per } else { 0 })
                    Total = $(if ($ok) { [int]$info.Total } else { 0 })
                    Title = $(if ($ok) { [string]$info.Title } else { "" })
                    Merged = $false
                }
                [void]$units.Add($u)
            }
            foreach ($rc in $rig.Cells) { if ($rc.Kind -eq 'R' -and $rc.Occ -and $rc.Sig) { [void]$seenSigs.Add($rc.Sig) } }
            if (Test-ArmyCancel) { break }
            Send-ArmyWheel $game -8
            Start-Sleep -Milliseconds 450
            [void][RW.U]::SetCursorPos(1275, 12)
            Start-Sleep -Milliseconds 250
        }
        [void][RW.U]::SetCursorPos(1275, 12)
        Send-ArmyWheel $game 40
        Start-Sleep -Milliseconds 450
        [void][RW.U]::SetCursorPos(1275, 12)
        $script:armyUnits = @($units)
        $script:armyPlan = $null
        try {
            $dumpDir = Join-Path $env:LOCALAPPDATA 'poe2-toolkit'
            if (-not (Test-Path $dumpDir)) { [void](New-Item -ItemType Directory -Path $dumpDir -Force) }
            $dump = @($units | ForEach-Object { @{ Id = $_.Id; Key = $_.Key; Kind = $_.Kind; Army = $_.Army; Row = $_.Row; Col = $_.Col; ok = $_.ok; Type = $_.Type; Per = $_.Per; Total = $_.Total; Title = $_.Title } })
            ($dump | ConvertTo-Json -Depth 4 -Compress) | Set-Content -Path (Join-Path $dumpDir 'army-units.json') -Encoding UTF8
        } catch { }
        if ($script:armyCancel) {
            Set-ArmyStatus ("扫描已取消（{0} 个单位）" -f $units.Count) $C_WARN
        } else {
            Build-ArmyPlan
            $badN = @($units | Where-Object { -not $_.ok -and -not $_.Merged }).Count
            if ($units.Count -gt 0 -and $badN -eq 0) { Set-ArmyStatus ("扫描完成：{0} 个单位，计划已生成（按 F8 自动填充）" -f $units.Count) $C_UP }
            else { Set-ArmyStatus ("扫描完成：{0} 个单位，其中 {1} 个未能读取提示条（可重试扫描）" -f $units.Count, $badN) $C_WARN }
        }
        Show-ArmyPlanSummary
    } catch {
        Set-ArmyStatus ("扫描失败：" + $_.Exception.Message) $C_DOWN
    } finally {
        if ($wasVisible) { try { $script:form.Show(); $script:form.BringToFront() } catch { } }
        if ($oldCur) { try { [void][RW.U]::SetCursorPos([int]$oldCur.X, [int]$oldCur.Y) } catch { } }
        $script:armyScanning = $false
    }
}

function Invoke-ArmyFill {
    if ($script:armyScanning -or $script:armyFilling -or $script:inTooltipRead) { return }
    if (-not $script:armyPlan -or $script:armyUnits.Count -eq 0) { Set-ArmyStatus "请先按 F7 扫描军队界面" $C_WARN; return }
    if (@($script:armyUnits | Where-Object { -not $_.ok -and -not $_.Merged }).Count -gt 0) { Set-ArmyStatus "有单位提示条读取失败，请先重新按 F7 扫描" $C_WARN; return }
    $game = Get-GameWindow
    if ($game -eq [IntPtr]::Zero) { Set-ArmyStatus "找不到 Path of Exile 2 窗口" $C_DOWN; return }
    $script:armyFilling = $true; $script:armyCancel = $false
    try { $script:armyF7Held = ((([int][RW.U]::GetAsyncKeyState(0x76) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x76)) } catch { $script:armyF7Held = $false }
    try { $script:armyF9Held = ((([int][RW.U]::GetAsyncKeyState(0x78) -band 0x8000) -ne 0) -or [TK.Kb]::Down(0x78)) } catch { $script:armyF9Held = $false }
    $oldCur = $null; $wasVisible = $false
    $done = $false; $moves = 0; $errMsg = ""; $drops = 0
    try {
        [void][RW.U]::SetForegroundWindow($game)
        Start-Sleep -Milliseconds 220
        try { $oldCur = [System.Windows.Forms.Cursor]::Position } catch { }
        if ($script:form.Visible -and $script:form.Left -gt -10000 -and $script:form.Top -gt -10000) { $script:formPosLeft = $script:form.Left; $script:formPosTop = $script:form.Top }
        $wasVisible = $script:form.Visible
        try { $script:form.Hide() } catch { }
        $units = @($script:armyUnits)
        $plan = @($script:armyPlan)
        for ($iter = 0; $iter -lt 260; $iter++) {
            if (Test-ArmyCancel) { break }
            [void][RW.U]::SetCursorPos(1275, 12)
            Start-Sleep -Milliseconds 550
            $ctx=@{Mode='Map';Units=$units;Threshold=$script:armySigThr}
            $rig=Invoke-ArmyVision $game $ctx
            if ($rig -and !$rig.Match) {
                Start-Sleep -Milliseconds 200
                $rig=Invoke-ArmyVision $game $ctx
            }
            if (-not $rig) { $errMsg = "截图失败"; break }
            $match=$rig.Match
            $script:armyMatchDbg=$rig.Debug
            $script:armyMerges=$rig.Merges
            if ($script:armyMerges -and $script:armyMerges.Count -gt 0) {
                foreach ($mg in $script:armyMerges) {
                    $ru = $script:armyUnits[$mg.Rep]
                    if ($ru) { $ru.Sig = $mg.Sig; $ru.Total = $mg.Total }
                    foreach ($m in $mg.Members) {
                        if ($m -ne $mg.Rep) {
                            $du = $script:armyUnits[$m]
                            if ($du) { $du.ok = $false; $du.Merged = $true; $du.Sig = $null; $du.Per = 0; $du.Total = 0 }
                        }
                    }
                }
                Build-ArmyPlan
                $units = @($script:armyUnits); $plan = @($script:armyPlan)
                Set-ArmyStatus ("检测到同类型合并（{0} 个），已重新规划，继续填充…" -f $script:armyMerges.Count) $C_DIM
                continue
            }
            if (-not $match) { $errMsg = ("布局识别失败 " + $script:armyMatchDbg); break }
            $pending = -1
            for ($i = 0; $i -lt 32; $i++) {
                if ($i -lt 8) { continue }
                if ([int]$plan[$i] -lt 0) { continue }
                $key = Get-ArmySlotKey $i
                $cur = -1
                if ($match.C2U.ContainsKey($key)) { $cur = [int]$match.C2U[$key] }
                if ($cur -ne [int]$plan[$i]) { $pending = $i; break }
            }
            if ($pending -lt 0) { $done = $true; break }
            $want = [int]$plan[$pending]
            $src = $null
            if ($match.U2C.ContainsKey($want)) { $src = $match.U2C[$want] }
            else { $src = Find-ArmyReserveCell $game $units $want $script:armySigThr }
            if (-not $src) {
                $du = $script:armyUnits[$want]
                if ($du -and $drops -lt 16) {
                    # The scanned record no longer matches any card on screen (e.g. a duplicate record
                    # for a card that was already placed, or the unit was merged/sold). Drop it from
                    # the plan and re-plan from the remaining units instead of aborting the fill.
                    $du.ok = $false; $du.Merged = $true; $du.Sig = $null; $du.Per = 0; $du.Total = 0
                    $drops++
                    Build-ArmyPlan
                    $units = @($script:armyUnits); $plan = @($script:armyPlan)
                    Set-ArmyStatus ("目标单位不存在，已移出计划并重新规划，继续填充（已完成 {0} 步）…" -f $moves) $C_WARN
                    continue
                }
                $errMsg = "目标单位不存在"; break
            }
            $dst = Get-ArmySlotCenter $game $pending
            if (-not $dst) { $errMsg = "目标槽位不存在"; break }
            Set-ArmyStatus ("正在填充 · 第 {0} 步" -f ($moves + 1)) $C_DIM
            [void][RW.U]::SetCursorPos($src.X, $src.Y)
            Start-Sleep -Milliseconds 70
            [void][RW.U]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 30
            [void][RW.U]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 280
            [void][RW.U]::SetCursorPos($dst.X, $dst.Y)
            Start-Sleep -Milliseconds 140
            [void][RW.U]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 30
            [void][RW.U]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 430
            $moves++
        }
        if ($errMsg -ne "") { Set-ArmyStatus ("填充中断：" + $errMsg + ("（已完成 {0} 步）" -f $moves)) $C_DOWN }
        elseif ($script:armyCancel) { Set-ArmyStatus ("已停止填充（已完成 {0} 步）" -f $moves) $C_WARN }
        elseif ($done) { Set-ArmyStatus ("填充完成 · 共 {0} 步，已保留我的军队" -f $moves) $C_UP }
        else { Set-ArmyStatus ("填充未完全收敛（{0} 步），请按 F7 重新扫描确认" -f $moves) $C_WARN }
    } catch {
        Set-ArmyStatus ("填充失败：" + $_.Exception.Message) $C_DOWN
    } finally {
        if ($wasVisible) { try { $script:form.Show(); $script:form.BringToFront() } catch { } }
        if ($oldCur) { try { [void][RW.U]::SetCursorPos([int]$oldCur.X, [int]$oldCur.Y) } catch { } }
        $script:armyFilling = $false
    }
}

# ---------- stash value (Currency tab auto scan) ----------
$script:stashSlots = @(
    @(46, 200, 'Orb of Transmutation'), @(128, 200, 'Greater Orb of Transmutation'), @(205, 200, 'Perfect Orb of Transmutation'),
    @(317, 200, 'Orb of Alchemy'), @(407, 200, 'Vaal Orb'), @(487, 204, 'Orb of Annulment'),
    @(605, 200, "Lesser Jeweller's Orb"), @(686, 200, "Greater Jeweller's Orb"), @(763, 196, "Perfect Jeweller's Orb"),
    @(47, 290, 'Orb of Augmentation'), @(122, 290, 'Greater Orb of Augmentation'), @(205, 289, 'Perfect Orb of Augmentation'),
    @(314, 291, 'Orb of Chance'), @(404, 291, 'Fracturing Orb'), @(495, 291, 'Divine Orb'), @(767, 290, "Artificer's Orb"),
    @(47, 380, 'Regal Orb'), @(125, 380, 'Greater Regal Orb'), @(205, 379, 'Perfect Regal Orb'),
    @(368, 379, 'Mirror of Kalandra'), @(458, 379, "Hinekora's Lock"), @(587, 407, "Arcanist's Etcher"),
    @(677, 407, "Armourer's Scrap"), @(767, 407, "Blacksmith's Whetstone"),
    @(47, 470, 'Exalted Orb'), @(127, 470, 'Greater Exalted Orb'), @(211, 469, 'Perfect Exalted Orb'),
    @(674, 497, "Glassblower's Bauble"), @(765, 497, "Gemcutter's Prism"),
    @(48, 563, 'Chaos Orb'), @(127, 560, 'Greater Chaos Orb'), @(215, 559, 'Perfect Chaos Orb'), @(767, 614, 'Scroll of Wisdom'),
    @(271, 731, 'Transmutation Shard'), @(362, 731, 'Regal Shard'), @(451, 731, 'Chance Shard'), @(542, 731, "Artificer's Shard")
)
# other special tabs: digit anchor (x,y at 2560x1440 screenshot) -> item name
# Fixed Delirium storage slots, in stack-count coordinates at 2560x1440.
# The three vertical crafting inputs are deliberately excluded.
$deliriumSlots = @(
    @(366,257,'Simulacrum Splinter'), @(474,257,'Simulacrum'), @(418,347,"Raven's Reflection"),
    @(123,446,'Diluted Liquid Ire'), @(213,446,'Diluted Liquid Guilt'), @(303,446,'Diluted Liquid Greed'),
    @(168,536,'Liquid Paranoia'), @(258,536,'Liquid Envy'),
    @(535,446,'Liquid Disgust'), @(625,446,'Liquid Despair'), @(715,446,'Concentrated Liquid Fear'),
    @(580,536,'Concentrated Liquid Suffering'), @(670,536,'Concentrated Liquid Isolation'),
    @(139,855,'Potent Liquid Melancholy'), @(231,855,'Potent Liquid Ferocity'), @(323,855,'Potent Liquid Contempt')
)
foreach ($slot in $deliriumSlots[3..15]) {
    $ancient = if ($slot[1] -eq 855) { @(($slot[0]+369),855) } else { @($slot[0],($slot[1]+202)) }
    $deliriumSlots += ,@($ancient[0],$ancient[1],('Ancient '+$slot[2]))
}
$script:stashAnchors = @{
    'DELIRIUM' = $deliriumSlots
    'RITUAL' = @(
        @(477, 345, 'Omen of Gambling'), @(558, 347, 'Omen of Bartering'),
        @(157, 464, 'Omen of Sinistral Exaltation'), @(238, 464, 'Omen of Dextral Exaltation'),
        @(319, 464, 'Omen of Greater Exaltation'), @(278, 545, 'Omen of Catalysing Exaltation'),
        @(458, 662, 'Omen of the Ancients'), @(260, 779, 'Omen of Sinistral Crystallisation'),
        @(157, 914, 'Omen of Resurgence'), @(238, 914, 'Omen of Amelioration'), @(319, 914, 'Omen of Refreshment')
    )
    'BREACH' = @(
        @(148, 887, "Refined Esh's Catalyst"), @(193, 797, 'Refined Flesh Catalyst'),
        @(328, 680, 'Carapace Catalyst'), @(328, 887, 'Refined Carapace Catalyst'), @(373, 797, 'Refined Adaptive Catalyst'),
        @(463, 590, "Uul-Netol's Catalyst"), @(598, 887, 'Refined Skittering Catalyst')
    )
    'ABYSS' = @(
        @(109, 871, 'Omen of Abyssal Echoes'), @(197, 871, 'Omen of the Sovereign'),
        @(374, 561, 'Preserved Collarbone'), @(374, 871, 'Omen of the Blackblooded'),
        @(417, 475, 'Preserved Jawbone'), @(417, 651, 'Preserved Rib'),
        @(462, 871, 'Omen of Putrefaction'), @(504, 651, 'Ancient Rib'),
        @(638, 871, 'Omen of Sinistral Necromancy'), @(726, 871, 'Omen of Dextral Necromancy')
    )
}

function Set-StashStatus([string]$msg, $color) { Write-KitLog "Stash: $msg" "Stash-$color" 5;
    try { if ($script:stashStatus) { $script:stashStatus.ForeColor = $color; $script:stashStatus.Text = $msg } } catch { }
}

# The gilded 倉庫 heading is fixed even when the player renames tabs in English.
function Test-TwStashHeading($bmp, [double]$sc) {
    $pattern = "0000000000000000000000000000000000001000000000000001000000000001101000000001111111111110000110001100000010000010000000110111100110000111111111111010111111110000001000001000000001000000000000010111111111000011111111000000101000100010000100000000000000011111111100001111111100000100100010001000111111111100001001111111110001010000001000010000001000000110100000010000101111111111111001111111100011000000100000"
    $wrong = 0
    for ($i=0; $i -lt $pattern.Length; $i++) {
        $x = [int]((414 + 2*($i % 29))*$sc)
        $y = [int]((82 + 2*[math]::Floor($i / 29))*$sc)
        $c = $bmp.GetPixel($x,$y)
        if ((($c.R+$c.G+$c.B) -lt 315) -ne ($pattern[$i] -eq '1')) { $wrong++ }
        if ($wrong -gt 54) { return $false }
    }
    return $true
}

function Test-DeliriumLayout($bmp,[double]$sc) {
    # Compare the raised rim to the shadow below it across both banks.
    # Check the three distinctive top sockets first to reject other pages cheaply.
    if ($bmp.Height -lt 920*$sc) {return $false}
    $hits=0; $checked=0
    foreach ($slot in $script:stashAnchors['DELIRIUM']) {
        $x=[int](($slot[0]+6)*$sc)
        $width=[int](42*$sc); $height=[math]::Max(1,[int](4*$sc))
        $rim=[TblVision]::MeanGray($bmp,$x,[int](($slot[1]-15)*$sc),$width,$height)
        $shadow=[TblVision]::MeanGray($bmp,$x,[int](($slot[1]-9)*$sc),$width,$height)
        if ($rim -gt $shadow+15 -and $rim -gt 38) { $hits++ }
        $checked++
        if ($checked -eq 3 -and $hits -lt 2) {return $false}
    }
    return $hits -ge 21
}

function Get-StashScreenState($bmp, [switch]$HeadingOnly) {
    $res = @{ Open = $false; Tab = '' }
    if (-not $bmp) { return $res }
    $w = [int]$bmp.Width; $h = [int]$bmp.Height
    if ($w -lt 640 -or $h -lt 480) { return $res }
    $sc = $h / 1440.0
    $tx = [int](330 * $sc); $ty = [int](62 * $sc); $tw = [int](300 * $sc); $th = [int](62 * $sc)
    if ($tx + $tw -gt $w) { $tw = $w - $tx }
    if ($ty + $th -gt $h) { $th = $h - $ty }
    if ($tw -lt 40 -or $th -lt 20) { return $res }
    $open = Test-TwStashHeading $bmp $sc
    $res.Language = if ($open) { 'tw' } else { 'en' }
    if (!$open) {
        try {
            $crop = $bmp.Clone((New-Object System.Drawing.Rectangle $tx, $ty, $tw, $th), [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            try { $lines = Get-Poe2OcrLines $crop $tx $ty 2.0 } finally { $crop.Dispose() }
        } catch { return $res }
        $open = $false
        foreach ($ln in @($lines)) {
            $t = ([string]$ln.Text).ToUpperInvariant() -replace '[^A-Z]', ''
            if ($t -like '*STASH*') { $open = $true; break }
        }
    }
    # The fixed TW title template can miss downscaled text. The socket pattern
    # is independent of the editable tab strip and distinct from other stashes.
    if (!$HeadingOnly -and (Test-DeliriumLayout $bmp $sc)) {
        if (!$open) {
            try {
                $title=$bmp.Clone([Drawing.Rectangle]::new($tx,$ty,$tw,$th),$bmp.PixelFormat)
                try { $heading=(Get-ZhLines $title).Text -join '' } finally { $title.Dispose() }
                if ($heading -notmatch '[倉仓][庫库]') {return $res}
                $res.Language='tw'
            } catch { return $res }
        }
        $res.Open=$true
        $res.Tab='Delirium'
        return $res
    }
    if (-not $open) { return $res }
    $res.Open = $true
    if ($HeadingOnly) { return $res }
    # active tab = brightest run on the tab strip (y 154..165)
    $yA = [int](154 * $sc); $yB = [int](165 * $sc)
    $xStart = [int](20 * $sc); $xEnd = [int](890 * $sc)
    if ($xEnd -gt $w - 1) { $xEnd = $w - 1 }
    $runS = -1; $bestS = -1; $bestLen = 0
    for ($x = $xStart; $x -le $xEnd; $x += 2) {
        $sum = 0.0; $n = 0
        for ($y = $yA; $y -le $yB; $y += 2) { $c0 = $bmp.GetPixel($x, $y); $sum += ($c0.R + $c0.G + $c0.B); $n++ }
        $mean = if ($n -gt 0) { $sum / ($n * 3.0) } else { 0.0 }
        if ($mean -gt 48) { if ($runS -lt 0) { $runS = $x } }
        else {
            if ($runS -ge 0) { $len = $x - $runS; if ($len -gt $bestLen) { $bestLen = $len; $bestS = $runS }; $runS = -1 }
        }
    }
    if ($runS -ge 0) { $len = $xEnd - $runS; if ($len -gt $bestLen) { $bestLen = $len; $bestS = $runS } }
    if ($bestLen -lt [int](40 * $sc)) { return $res }
    $cx = [Math]::Max(0, $bestS - [int](18 * $sc)); $cw = $bestLen + [int](36 * $sc)
    if ($cx + $cw -gt $w) { $cw = $w - $cx }
    $cy = [int](118 * $sc); $chh = [int](60 * $sc)
    if ($cy + $chh -gt $h) { $chh = $h - $cy }
    try {
        $crop2 = $bmp.Clone((New-Object System.Drawing.Rectangle $cx, $cy, $cw, $chh), [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try { $lines2 = Get-Poe2OcrLines $crop2 $cx $cy 2.0 } finally { $crop2.Dispose() }
        $tab = ''
        foreach ($ln in @($lines2)) {
            $t = ([string]$ln.Text) -replace '[^A-Za-z]', ''
            if ($t.Length -gt $tab.Length) { $tab = $t }
        }
        if ($res.Language -ne 'en' -and $tab -notmatch '^(Currency|Ritual|Abyss|Breach|Map|frag)$') {
            $tabCrop = $bmp.Clone([Drawing.Rectangle]::new($cx,$cy,$cw,$chh),[Drawing.Imaging.PixelFormat]::Format24bppRgb)
            try {
                foreach ($line in @(Get-ZhLines $tabCrop)) {
                    $key = ConvertTo-ZhKey $line.Text
                    if ($key -match '^(通货|货币|Currency)$') { $tab='Currency'; break }
                    if ($key -match '^(祭祀|祭坛|Ritual)$') { $tab='Ritual'; break }
                    if ($key -match '^(深渊|Abyss)$') { $tab='Abyss'; break }
                    if ($key -match '^(裂痕|裂隙|Breach)$') { $tab='Breach'; break }
                }
            } finally { $tabCrop.Dispose() }
        }
        # A custom tab named Delirium alone is insufficient evidence.
        if ($tab -ne 'Delirium') { $res.Tab = $tab }
    } catch { }
    return $res
}

function Read-StashNumbers($bmp,[double]$sc,[string]$tabNorm,[string]$fontLanguage=$script:Language,[switch]$Incremental) {
    $w = $bmp.Width; $h = $bmp.Height
    $bottom = if ($tabNorm -eq 'CURRENCY') { 820 } else { 1012 }
    $ld = $bmp.LockBits([Drawing.Rectangle]::new(0,0,$w,$h),[Drawing.Imaging.ImageLockMode]::ReadOnly,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $scaledSlots=$tabNorm -eq 'DELIRIUM' -and $fontLanguage -eq 'tw' -and $sc -ne 1.0
        return [TK.StashVision]::FindNumbersIn($ld.Scan0,$ld.Stride,$w,$h,$sc,30,186,900,$bottom,($fontLanguage -eq 'tw'),$scaledSlots,$(if ($Incremental) {$tabNorm}))
    } finally { $bmp.UnlockBits($ld) }
}

function Get-StashCurrencyItems([string]$numText, [double]$scale, [switch]$Unpriced) {
    $groups = New-Object System.Collections.ArrayList
    if (-not $numText) { return $groups }
    $ds = $scale
    foreach ($ln in ($numText -split "`n")) {
        $p = $ln.Trim() -split ','
        if ($p.Count -lt 3) { continue }
        $gx = [int]$p[0]; $gy = [int]$p[1]; $dig = [string]$p[2]
        if (-not $dig) { continue }
        $bestI = -1; $bestD = 9999.0
        for ($i = 0; $i -lt $script:stashSlots.Count; $i++) {
            $s0 = $script:stashSlots[$i]
            $dx = $gx - ($s0[0] * $ds); $dy = $gy - ($s0[1] * $ds)
            if ($dx -ge 4 * $ds -and $dx -le 32 * $ds -and $dy -ge 4 * $ds -and $dy -le 30 * $ds) {
                $d = $dx + $dy
                if ($d -lt $bestD) { $bestD = $d; $bestI = $i }
            }
        }
        # Currency has two customizable rows below the shards. Never price those slots.
        if ($bestI -lt 0) { continue }
        $name = [string]$script:stashSlots[$bestI][2]
        $cnt = 0
        if (-not [int]::TryParse($dig, [ref]$cnt)) { continue }
        $pr = if (!$Unpriced) { Get-Price $name }
        $tot = if ($pr) { [double]$pr.Chaos * $cnt } else { 0.0 }
        [void]$groups.Add([pscustomobject]@{ Name = $name; Count = $cnt; Generic = $false; Price = $pr; Total = $tot })
    }
    return $groups
}

function Get-StashAnchoredItems([string]$numText, [double]$scale, $anchors, [switch]$FixedOnly, [switch]$Unpriced) {
    $groups = New-Object System.Collections.ArrayList
    if (-not $numText) { return $groups }
    $ds = $scale
    $seen=@{}
    foreach ($ln in ($numText -split "`n")) {
        $p = $ln.Trim() -split ','
        if ($p.Count -lt 3) { continue }
        $gx = [int]$p[0]; $gy = [int]$p[1]; $dig = [string]$p[2]
        if (-not $dig) { continue }
        $hit = $null
        foreach ($a in $anchors) {
            if ([Math]::Abs($gx - $a[0] * $ds) -le 9 * $ds -and [Math]::Abs($gy - $a[1] * $ds) -le 7 * $ds) { $hit = $a; break }
        }
        $cnt = 0
        if (-not [int]::TryParse($dig, [ref]$cnt)) { continue }
        if (-not $hit) {
            if ($FixedOnly) { continue }
            [void]$groups.Add([pscustomobject]@{ Name = ''; Count = $cnt; Generic = $true; Price = $null; Total = 0.0; Gx = $gx; Gy = $gy })
            continue
        }
        $name = [string]$hit[2]
        if ($FixedOnly) {
            if ($seen[$name] -or $cnt -le 0 -or [math]::Abs($gx-$hit[0]*$ds) -gt 5*$ds -or [math]::Abs($gy-$hit[1]*$ds) -gt 4*$ds) {continue}
            $seen[$name]=$true
        }
        $pr = if (!$Unpriced) { Get-Price $name }
        $tot = if ($pr) { [double]$pr.Chaos * $cnt } else { 0.0 }
        [void]$groups.Add([pscustomobject]@{ Name = $name; Count = $cnt; Generic = $false; Price = $pr; Total = $tot })
    }
    return $groups
}

function Get-StashSig($bmp, [double]$sc, [int]$gx, [int]$gy) {
    $cols = 8; $rows = 6
    $x0 = [int]($gx - 10 * $sc); $y0 = [int]($gy + 18 * $sc)
    $gw = [int](78 * $sc); $gh = [int](50 * $sc)
    if ($x0 -lt 0 -or $y0 -lt 0 -or ($x0 + $gw) -ge $bmp.Width -or ($y0 + $gh) -ge $bmp.Height) { return '' }
    $sb = New-Object System.Text.StringBuilder
    for ($r = 0; $r -lt $rows; $r++) {
        $sy0 = $y0 + [int]($r * $gh / $rows); $sy1 = $y0 + [int](($r + 1) * $gh / $rows)
        for ($c = 0; $c -lt $cols; $c++) {
            $sx0 = $x0 + [int]($c * $gw / $cols); $sx1 = $x0 + [int](($c + 1) * $gw / $cols)
            $sum = 0.0; $n = 0
            for ($yy = $sy0; $yy -lt $sy1; $yy += 2) {
                for ($xx = $sx0; $xx -lt $sx1; $xx += 2) {
                    $cc = $bmp.GetPixel($xx, $yy); $sum += ($cc.R + $cc.G + $cc.B) / 3.0; $n++
                }
            }
            $v = if ($n -gt 0) { [int]($sum / $n) } else { 0 }
            [void]$sb.Append($v.ToString('X2'))
        }
    }
    return $sb.ToString()
}

# Runs on the reusable OCR thread. Never cache live prices or mutable UI rows.
function Read-StashFrame($bmp,$st) {
    $tab=([string]$st.Tab).ToUpperInvariant()
    $prev=$script:stashRecognition
    $script:stashRecognition=$null
    if (!$st.Open -or ($tab -ne 'CURRENCY' -and !$script:stashAnchors.ContainsKey($tab))) {
        [TK.StashVision]::ClearCounts()
        return @{State=$st}
    }
    $sc=$bmp.Height/1440.0
    $key="$tab|$($st.Language)|$($bmp.Width)|$($bmp.Height)"
    if (!$prev -or $prev.Key -ne $key) {
        [TK.StashVision]::ClearCounts()
        $prev=@{Icons=@{}}
    }
    $numbers=Read-StashNumbers $bmp $sc $tab $st.Language -Incremental
    $items=if ($prev.Key -eq $key -and $numbers -ceq $prev.Numbers) {
        $prev.Items
    } elseif ($tab -eq 'CURRENCY') {
        Get-StashCurrencyItems $numbers $sc -Unpriced
    } else {
        Get-StashAnchoredItems $numbers $sc $script:stashAnchors[$tab] -FixedOnly:($tab -eq 'DELIRIUM') -Unpriced
    }
    $icons=@{}
    $matched=0
    foreach ($it in $items) {
        if (!$it.Generic) {continue}
        $pos="$($it.Gx),$($it.Gy)"
        if ($prev.Icons.ContainsKey($pos) -and [TK.StashVision]::SameIcon(
            [int]($it.Gx-10*$sc),[int]($it.Gy+18*$sc),[int](78*$sc),[int](50*$sc))) {
            $icons[$pos]=$prev.Icons[$pos]
        } else {
            $icons[$pos]=Get-StashSig $bmp $sc $it.Gx $it.Gy
            $matched++
        }
    }
    # Reuse a UI revision only when the entire recognized item set is unchanged.
    $revision=if ($prev.Key -eq $key -and $numbers -ceq $prev.Numbers -and !$matched) {
        $prev.Revision
    } else { [guid]::NewGuid() }
    $script:stashRecognition=@{Key=$key;Numbers=$numbers;Items=$items;Icons=$icons;Revision=$revision}
    @{State=$st;Numbers=$numbers;Items=$items;Icons=$icons;Revision=$revision;Matched=$matched
      Components=[TK.StashVision]::ChangedComponents;Reused=[TK.StashVision]::ReusedDigits}
}

function Resolve-StashLearned($result,[string]$tabNorm) {
    foreach ($row in $result.Items) {
        $it=$row.PSObject.Copy()
        if ($it.Generic) {
            $sig=$result.Icons["$($it.Gx),$($it.Gy)"]
            $key=$tabNorm+'|'+$sig
            if ($sig -and $script:stashLearned.ContainsKey($key)) {
                $it.Name=$script:stashLearned[$key]
                $it.Generic=$false
            }
        }
        if (!$it.Generic) {
            $it.Price=Get-Price $it.Name
            $it.Total=if ($it.Price) {[double]$it.Price.Chaos*$it.Count} else {0.0}
        }
        $it
    }
}

function Save-StashLearned {
    try {
        $o = [ordered]@{}
        foreach ($k in @($script:stashLearned.Keys)) { $o[$k] = [string]$script:stashLearned[$k] }
        $o | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $script:stashLearnPath -Encoding UTF8
    } catch { }
}

function Read-StashHoverName([IntPtr]$hwnd, [int]$sx, [int]$sy) {
    $lines = Get-TooltipOcrLines $hwnd $sx $sy
    if (-not $lines -or @($lines).Count -eq 0) { return '' }
    $arr = @($lines)
    for ($i = 0; $i -lt $arr.Count; $i++) {
        $t = [string]$arr[$i].Text
        if ($t -match '(?i)STACK\s*SIZE') {
            $nm = ''
            $cut = ($t -replace '(?i)STACK\s*SIZE.*$', '').Trim()
            if (($cut -replace '[^A-Za-z]', '').Length -ge 3) { $nm = $cut }
            elseif ($i -gt 0) { $nm = [string]$arr[$i - 1].Text }
            $nm = ($nm -replace "[^A-Za-z' -]", '').Trim()
            if ($nm.Length -ge 3) { return $nm.ToUpperInvariant() }
            break
        }
    }
    return ''
}

function Invoke-StashIdentify {
    if ($script:stashScanning -or $script:inTooltipRead -or $Demo) { return }
    $g = Get-GameWindow
    if ($g -eq [IntPtr]::Zero) { Set-StashStatus "未找到游戏窗口" $C_DOWN; return }
    Cancel-OcrWork Stash
    $script:stashScanning = $true
    try {
        $shot = Get-GameWindowShot $g
        if (-not $shot) { Set-StashStatus "截图失败" $C_DOWN; return }
        try {
            $bmp = $shot.Bmp; $wr = $shot.Rect
            $w = [int]$bmp.Width; $h = [int]$bmp.Height; $sc = $h / 1440.0
            $result = Read-InteractiveOcr $bmp -Header
            $st = $result.State
            Write-KitLog "Stash frame=$w x $h scale=$sc tab=$($st.Tab) language=$($st.Language)" "layout-$w-$h-$($st.Tab)" 60
            if (-not $st.Open) { Set-StashStatus "仓库未打开" $C_DIM; return }
            $tabNorm = (([string]$st.Tab).ToUpperInvariant())
            $items = $null
            if ($tabNorm -eq 'CURRENCY') {
                Set-StashStatus "Currency 只计固定槽位，底部 2×7 自定义区域已忽略" $C_DIM
                return
            } elseif (!$script:stashAnchors.ContainsKey($tabNorm)) { Set-StashStatus "当前页签不支持识别" $C_DIM; return }
            $items = @(Resolve-StashLearned $result $tabNorm)
            $pend = @($items | Where-Object { $_.Generic -and $null -ne $_.Gx })
            if ($pend.Count -eq 0) { Set-StashStatus "没有未识别的物品（可先按 F7 扫描）" $C_DIM; return }
            $oldPos = [System.Windows.Forms.Cursor]::Position
            $found = 0
            foreach ($it in $pend) {
                $sx = [int]($wr.Left + ([int]$it.Gx + 27 * $sc))
                $sy = [int]($wr.Top + ([int]$it.Gy + 28 * $sc))
                [void][RW.U]::SetCursorPos($sx, $sy); Start-Sleep -Milliseconds 60
                [void][RW.U]::SetCursorPos($sx + 2, $sy + 2); Start-Sleep -Milliseconds 500
                $nm = Read-StashHoverName $g ([int]($it.Gx + 27 * $sc)) ([int]($it.Gy + 28 * $sc))
                if ($nm) {
                    $sig = $result.Icons["$($it.Gx),$($it.Gy)"]
                    if ($sig) { $script:stashLearned[$tabNorm + '|' + $sig] = $nm; $found++ }
                }
            }
            try { [void][RW.U]::SetCursorPos($oldPos.X, $oldPos.Y) } catch { }
            if ($found -gt 0) { $script:stashDisplayed=$null; Save-StashLearned }
            Set-StashStatus ("已识别 " + $found + " / " + $pend.Count + " 个未识别物品") $C_UP
            Start-Sleep -Milliseconds 350
        } finally { try { $shot.Bmp.Dispose() } catch { } }
    } catch {
        Set-StashStatus ("识别失败：" + $_.Exception.Message) $C_DOWN
    } finally { $script:stashScanning = $false }
    try { Update-StashScan $true } catch { }
}

function Show-StashResult($items, [string]$tabLabel = 'Currency') {
    $total = 0.0; $known = 0; $unknown = 0; $missing = 0
    $lines = New-Object System.Collections.ArrayList
    foreach ($it in @($items | Sort-Object Total -Descending)) {
        if ($it.Generic) {
            $unknown++
            [void]$lines.Add(("未识别: x{0} (未计价)" -f $it.Count))
            continue
        }
        $known++
        $total += [double]$it.Total
        $unit = if ($it.Price) { [double]$it.Price.Chaos } else { 0.0 }
        if (-not $it.Price) { $missing++ }
        [void]$lines.Add(("x{0,-4} {1,-30} {2,10:N2}c = {3,10:N2}c" -f $it.Count, (Get-ZhDisplay $it.Name $(if ($script:englishUI) {"en"} else {$script:stashLanguage})), $unit, $it.Total))
    }
    $cpd = [double]$script:chaosPerDiv
    $div = if ($cpd -gt 0) { $total / $cpd } else { 0.0 }
    $script:stashOvText = ("{0:N2} 混沌  ≈  {1:N2} 神圣" -f $total, $div)
    if ($script:stashLanguage -eq 'tw') { $script:stashOvText = ("{0:N2} 混沌石  ≈  {1:N2} 神聖石" -f $total, $div) }
    if ($script:stashTotal) { $script:stashTotal.Text = $script:stashOvText }
    $hdr = ("{0} 页签 · {1} 种物品 · 共 {2} 堆" -f $tabLabel, $known, @($items).Count)
    if ($unknown -gt 0) { $hdr += (" · {0} 堆未识别" -f $unknown) }
    if ($missing -gt 0) { $hdr += (" · {0} 种无价格" -f $missing) }
    if ($lines.Count -eq 0) { [void]$lines.Add("（没有识别到物品）") }
    if ($script:stashLanguage -eq 'tw') { $hdr = $hdr.Replace('页签','頁籤').Replace('种','種').Replace('识别','識別').Replace('无价格','無價格') }
    if ($script:stashInfo) { $script:stashInfo.Text = ($hdr + "`r`n`r`n" + ($lines -join "`r`n")) }
}

function Hide-StashValueOverlay {
    try { if ($script:stashOverlay -and $script:stashOverlay.Visible) { $script:stashOverlay.Hide() } } catch { }
}

function Show-StashValueOverlay($bmp, $wr, [double]$sc) {
    if (-not $script:stashOverlay -or -not $script:stashOvText -or -not $wr) { return }
    try {
        $menuOpen = $false
        if ($bmp) {
            $gN = 0; $n = 0
            for ($mx = 920; $mx -lt 1070; $mx += 15) {
                for ($my = 175; $my -lt 600; $my += 25) {
                    $px = [int]($mx * $sc); $py = [int]($my * $sc)
                    if ($px -ge $bmp.Width -or $py -ge $bmp.Height) { continue }
                    $c = $bmp.GetPixel($px, $py)
                    $n++
                    if (($c.G - $c.R) -ge 10 -and $c.G -ge 55 -and $c.B -le 60) { $gN++ }
                }
            }
            if ($n -gt 0 -and ($gN / [double]$n) -ge 0.35) { $menuOpen = $true }
        }
        $fs = [Math]::Max(0.6, [double]$sc)
        if (-not $script:stashOvFont -or [Math]::Abs($script:stashOvFontSc - $fs) -gt 0.001) {
            if ($script:stashOvFont) { $script:stashOvFont.Dispose() }
            $script:stashOvFont = New-Object System.Drawing.Font("Microsoft YaHei UI", [float](10.5 * $fs), [System.Drawing.FontStyle]::Bold)
            $script:stashOvFontSc = $fs
        }
        $txt = if ($script:stashLanguage -eq 'tw') { '總價值  ' + $script:stashOvText } else { '总价值  ' + $script:stashOvText }
        $sz = [System.Windows.Forms.TextRenderer]::MeasureText($txt, $script:stashOvFont)
        $ow = [int]($sz.Width + 24 * $fs)
        $oh = [int]($sz.Height + 14 * $fs)
        $x = [int]$wr.Left + [int]((890) * $sc)
        if ($menuOpen) { $x = [int]$wr.Left + [int]((1096) * $sc) }
        $y = [int]$wr.Top + [int](116 * $sc)
        $bounds=[Drawing.Rectangle]::new($x,$y,$ow,$oh)
        if ($script:stashOverlay.Visible -and $script:stashOverlay.Bounds.Equals($bounds) -and
            $script:stashPainted -ceq $txt) {return}
        $script:stashPainted=$txt
        $script:stashOverlay.Bounds=$bounds
        if (-not $script:stashOverlay.Visible) { $script:stashOverlay.Show() }
        $script:stashOverlay.BringToFront()
        $script:stashOverlay.Invalidate()
    } catch { }
}

function Update-StashTotals($result,$tabNorm,$label) {
    if ($result.Revision -and $script:stashDisplayed -eq $result.Revision) {return}
    $items=@(Resolve-StashLearned $result $tabNorm)
    Show-StashResult $items $label
    $script:stashDisplayed=$result.Revision
}

function Show-StashFrame($shot,$result) {
    $bmp = $shot.Bmp
    $w = [int]$bmp.Width; $h = [int]$bmp.Height
    $sc = $h / 1440.0
    $st = $result.State
    Write-KitLog "Stash frame=$w x $h scale=$sc tab=$($st.Tab) language=$($st.Language)" "layout-$w-$h-$($st.Tab)" 60
    if (-not $st.Open) { Hide-StashValueOverlay; Set-StashStatus "等待打开仓库" $C_DIM; return }
    $tabNorm = (([string]$st.Tab).ToUpperInvariant())
    Write-KitLog "Stash $tabNorm changedComponents=$($result.Components) reusedDigits=$($result.Reused) matchedIcons=$($result.Matched)" "stash-reuse-$tabNorm" 15
    $script:stashLanguage = $st.Language
    $script:stashLastTab = [string]$st.Tab
    if ($tabNorm -eq 'DELIRIUM' -and $sc -lt 0.75) {
        Hide-StashValueOverlay
        $script:stashTotal.Text='—'
        $script:stashInfo.Text=''
        Set-StashStatus 'Delirium 数量可能不准确，请使用 1920×1080 或更高分辨率。' $C_WARN
        return
    }
    if ($tabNorm -eq 'CURRENCY') {
        Update-StashTotals $result $tabNorm 'Currency'
        Show-StashValueOverlay $bmp $shot.Rect $sc
        $script:stashLastOk = (Get-Date).ToString('HH:mm:ss')
        if ($script:stashLanguage -eq 'tw') { Set-StashStatus ("通貨頁已更新 · " + $script:stashLastOk) $C_UP }
        else { Set-StashStatus ("已自动扫描 Currency 页签 · " + $script:stashLastOk) $C_UP }
    } elseif ($script:stashAnchors.ContainsKey($tabNorm)) {
        $isWomb = $false
        if ($tabNorm -eq 'BREACH') {
            # Breach tab has two sub-views; the active sub-tab button is much brighter.
            $catSum = 0.0; $womSum = 0.0; $sampN = 0
            for ($si = 0; $si -lt 24; $si++) {
                for ($sj = 0; $sj -lt 8; $sj++) {
                    $sy = [int]((202 + $sj * 4.6) * $sc)
                    $c1 = $bmp.GetPixel([int]((240 + $si * 8.2) * $sc), $sy)
                    $c2 = $bmp.GetPixel([int]((470 + $si * 8.2) * $sc), $sy)
                    $catSum += ($c1.R + $c1.G + $c1.B); $womSum += ($c2.R + $c2.G + $c2.B); $sampN++
                }
            }
            $catLum = $catSum / ($sampN * 3.0); $womLum = $womSum / ($sampN * 3.0)
            if ($womLum -gt $catLum + 8.0) { $isWomb = $true }
        }
        if ($tabNorm -eq 'BREACH' -and $isWomb) {
            Hide-StashValueOverlay
            Set-StashStatus "Breach 页签 · 当前为 Wombgifts 子页（暂不计价，请切到 Catalysts）" $C_DIM
        } else {
            $label = switch ($tabNorm) { 'DELIRIUM' { 'Delirium' } 'RITUAL' { 'Ritual' } 'BREACH' { 'Breach Catalysts' } 'ABYSS' { 'Abyss' } default { $tabNorm } }
            Update-StashTotals $result $tabNorm $label
            Show-StashValueOverlay $bmp $shot.Rect $sc
            $script:stashLastOk = (Get-Date).ToString('HH:mm:ss')
            Set-StashStatus ("已自动扫描 " + $label + " 页签 · " + $script:stashLastOk) $C_UP
        }
    } else {
        Hide-StashValueOverlay
        Set-StashStatus ("当前页签：" + $(if ($st.Tab) { $st.Tab } else { "?" }) + "（暂不支持）") $C_DIM
    }
}

function Update-StashScan([bool]$silent = $false, $Frame = $null, $GameHandle = $null) {
    $g=$GameHandle
    if ($script:stashScanning) { return }
    if ($Demo) { return }
    if ($silent -and ($script:ocrQueue.Contains('Stash') -or ($script:ocrActive.Kind -eq 'Stash' -and !$script:ocrActive.Cancelled))) {return}
    $script:stashScanning = $true
    try {
        $shot = $Frame
        if (!$shot) {
            $g = Get-GameWindow
            if ($g -eq [IntPtr]::Zero) { if (-not $silent) { Set-StashStatus "未找到游戏窗口" $C_DOWN }; return }
            $shot = Get-GameWindowShot $g
        }
        if (-not $shot) { if (-not $silent) { Set-StashStatus "截图失败" $C_DOWN }; return }
        try {
            Submit-OcrWork Stash $shot.Bmp @{Rect=$shot.Rect;Game=$g}
        } finally { if (!$Frame) { $shot.Bmp.Dispose() } }
    } catch {
        Set-StashStatus ("仓库扫描失败：" + $_.Exception.Message) $C_DOWN
    } finally { $script:stashScanning = $false }
}

# ============================ UI ============================
$script:form = New-Object System.Windows.Forms.Form
$script:form.Text = "PoE2 Toolkit"
function Fit-ToolkitWindow($area) {
    $f=$script:form
    $height=[Math]::Min(742,[Math]::Max(100,$area.Height-($f.Height-$f.ClientSize.Height)))
    $width=640
    if ($height -lt 742) {$width+=[Windows.Forms.SystemInformation]::VerticalScrollBarWidth}
    $f.AutoScroll=$true
    $f.AutoScrollMinSize=[Drawing.Size]::new(640,742)
    $f.ClientSize=[Drawing.Size]::new($width,$height)
    $f.Left=[Math]::Max($area.Left,[Math]::Min($f.Left,$area.Right-$f.Width))
    $f.Top=[Math]::Max($area.Top,[Math]::Min($f.Top,$area.Bottom-$f.Height))
}
$script:form.ClientSize = New-Object System.Drawing.Size(640, 742)
$script:form.BackColor = $C_BG
$script:form.ForeColor = $C_FG
$script:form.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$script:form.TopMost = $true
$script:form.StartPosition = "Manual"
$script:form.FormBorderStyle = "FixedSingle"
$script:form.MaximizeBox = $false
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($s, $e)
        try {
            $ex = $e.Exception
            Write-KitLog ('UI exception: ' + $ex.GetType().Name + ': ' + $ex.Message + ' @ ' + $ex.StackTrace) 'ui-exc' 0
        } catch { }
    })
} catch { }

# ---------- header (brand strip) ----------
$script:hdr = New-Object System.Windows.Forms.Panel
$script:hdr.SetBounds(0, 0, 640, 56)
$script:hdr.BackColor = $C_PANEL
$script:form.Controls.Add($script:hdr)
$script:hdrTitle = New-Object System.Windows.Forms.Label
$script:hdrTitle.Text = "POE2 TOOLKIT"
$script:hdrTitle.SetBounds(16, 7, 300, 26)
$script:hdrTitle.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$script:hdrTitle.ForeColor = $C_ACCENT
$script:hdrTitle.BackColor = [System.Drawing.Color]::Transparent
$script:hdr.Controls.Add($script:hdrTitle)
$script:hdrSub = New-Object System.Windows.Forms.Label
$script:hdrSub.Text = $League
$script:hdrSub.SetBounds(16, 33, 540, 18)
$script:hdrSub.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5)
$script:hdrSub.ForeColor = $C_DIM
$script:hdrSub.BackColor = [System.Drawing.Color]::Transparent
$script:hdr.Controls.Add($script:hdrSub)
$script:hdrVer = New-Object System.Windows.Forms.Label
$script:hdrVer.Text = "v" + $script:toolkitVersion
$script:hdrVer.SetBounds(524, 10, 100, 18)
$script:hdrVer.TextAlign = "MiddleRight"
$script:hdrVer.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$script:hdrVer.ForeColor = $C_DIM
$script:hdrVer.BackColor = [System.Drawing.Color]::Transparent
$script:hdr.Controls.Add($script:hdrVer)
$script:hdrLine = New-Object System.Windows.Forms.Panel
$script:hdrLine.SetBounds(0, 55, 640, 1)
$script:hdrLine.BackColor = $C_ACCENT
$script:form.Controls.Add($script:hdrLine)

$script:tabs = New-Object System.Windows.Forms.TabControl
$script:tabs.SetBounds(8, 96, 624, 642)
$script:tabs.DrawMode = "OwnerDrawFixed"
$script:tabs.SizeMode = "Fixed"
$script:tabs.ItemSize = New-Object System.Drawing.Size(1, 1)
$script:tabs.Appearance = "Normal"
$script:tabs.BackColor = $C_BG
$script:tabs.Add_DrawItem({ param($sender, $e) })
$script:form.Controls.Add($script:tabs)
$script:tabHdrMask = New-Object System.Windows.Forms.Panel
$script:tabHdrMask.SetBounds(8, 96, 624, 6)
$script:tabHdrMask.BackColor = $C_BG
$script:tabHdrMask.TabStop = $false
$script:form.Controls.Add($script:tabHdrMask)
$script:tabHdrMask.BringToFront()
$script:tabMasks = @()
foreach ($mb in @(@(8, 96, 4, 642), @(628, 96, 4, 642), @(8, 734, 624, 8))) {
    $mp = New-Object System.Windows.Forms.Panel
    $mp.SetBounds($mb[0], $mb[1], $mb[2], $mb[3])
    $mp.BackColor = $C_BG
    $mp.TabStop = $false
    $mp.Enabled = $false
    $script:form.Controls.Add($mp)
    $mp.BringToFront()
    $script:tabMasks += $mp
}

# ---------- custom feature navigation bar (owner-drawn; replaces the native tab header) ----------
$script:navColors = @(
    [System.Drawing.Color]::FromArgb(224, 96, 96),
    [System.Drawing.Color]::FromArgb(232, 190, 104),
    [System.Drawing.Color]::FromArgb(180, 124, 255),
    [System.Drawing.Color]::FromArgb(79, 163, 255),
    [System.Drawing.Color]::FromArgb(255, 159, 67),
    [System.Drawing.Color]::FromArgb(66, 200, 200),
    [System.Drawing.Color]::FromArgb(90, 210, 122),
    [System.Drawing.Color]::FromArgb(53, 199, 154),
    [System.Drawing.Color]::FromArgb(166, 201, 114),
    [System.Drawing.Color]::FromArgb(154, 164, 178)
)
$script:navGroups = @(0, 6, 8)
if ($script:stashTradePaused) {
    $script:navColors = $script:navColors[0,1,2,3,4,5,8,9]
    $script:navGroups = @(0,7)
}
$script:nav = New-Object System.Windows.Forms.Panel
$script:nav.SetBounds(8, 60, 624, 38)
$script:nav.BackColor = $C_BG
$script:nav.Cursor = [System.Windows.Forms.Cursors]::Hand
$script:form.Controls.Add($script:nav)
$script:navHover = -1
$script:navFont = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$script:navFontBold = New-Object System.Drawing.Font("Microsoft YaHei UI", 9, [System.Drawing.FontStyle]::Bold)

function Get-NavIndexAt([int]$px) {
    $n = $script:tabs.TabPages.Count
    if ($n -le 0 -or $px -lt 0 -or $px -ge $script:nav.Width) { return -1 }
    $gap = 2; $sep = 8
    $seps = 0
    foreach ($sg in $script:navGroups) { if ($sg -gt 0 -and $sg -lt $n) { $seps++ } }
    $iw = [double]($script:nav.Width - ($n + 1) * $gap - $seps * $sep) / $n
    $x = [double]$gap
    for ($i = 0; $i -lt $n; $i++) {
        if (($script:navGroups -contains $i) -and $i -gt 0) { $x += $sep }
        if ($px -ge $x -and $px -lt ($x + $iw)) { return $i }
        $x += $iw + $gap
    }
    return -1
}

$script:nav.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $n = $script:tabs.TabPages.Count
    if ($n -le 0) { return }
    $W = $sender.Width; $H = $sender.Height
    $gap = 2; $sep = 8
    $seps = 0
    foreach ($sg in $script:navGroups) { if ($sg -gt 0 -and $sg -lt $n) { $seps++ } }
    $iw = [double]($W - ($n + 1) * $gap - $seps * $sep) / $n
    $sel = $script:tabs.SelectedIndex
    $x = [double]$gap
    for ($i = 0; $i -lt $n; $i++) {
        if (($script:navGroups -contains $i) -and $i -gt 0) {
            $penS = New-Object System.Drawing.Pen $C_BORDER, 1
            $g.DrawLine($penS, [single]($x - $gap - 4), 11, [single]($x - $gap - 4), $H - 11)
            $penS.Dispose()
            $x += $sep
        }
        $r = New-Object System.Drawing.RectangleF ([single]$x), 4, ([single]$iw), ([single]($H - 8))
        $isSel = ($i -eq $sel)
        $isHov = ($i -eq $script:navHover)
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $rad = 6
        $path.AddArc($r.X, $r.Y, $rad * 2, $rad * 2, 180, 90)
        $path.AddArc($r.Right - $rad * 2, $r.Y, $rad * 2, $rad * 2, 270, 90)
        $path.AddArc($r.Right - $rad * 2, $r.Bottom - $rad * 2, $rad * 2, $rad * 2, 0, 90)
        $path.AddArc($r.X, $r.Bottom - $rad * 2, $rad * 2, $rad * 2, 90, 90)
        $path.CloseFigure()
        if ($isSel) {
            $br = New-Object System.Drawing.SolidBrush $C_FIELD; $g.FillPath($br, $path); $br.Dispose()
            $pen = New-Object System.Drawing.Pen $script:navColors[$i], 1.4; $g.DrawPath($pen, $path); $pen.Dispose()
            $br = New-Object System.Drawing.SolidBrush $script:navColors[$i]
            $g.FillRectangle($br, [single]($r.X + 10), [single]($r.Bottom - 3), [single]($r.Width - 20), 2.2)
            $br.Dispose()
        } elseif ($isHov) {
            $br = New-Object System.Drawing.SolidBrush $C_PANEL; $g.FillPath($br, $path); $br.Dispose()
        }
        $path.Dispose()
        $col = if ($isSel) { $C_FG } elseif ($isHov) { $script:navColors[$i] } else { $C_DIM }
        $f = if ($isSel) { $script:navFontBold } else { $script:navFont }
        $sf = New-Object System.Drawing.StringFormat
        $sf.Alignment = [System.Drawing.StringAlignment]::Center
        $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
        $sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
        $br = New-Object System.Drawing.SolidBrush $col
        $g.DrawString([string]$script:tabs.TabPages[$i].Text, $f, $br, $r, $sf)
        $br.Dispose(); $sf.Dispose()
        $x += $iw + $gap
    }
})
$script:nav.Add_MouseMove({
    param($sender, $e)
    $idx = Get-NavIndexAt ([int]$e.X)
    if ($idx -ne $script:navHover) { $script:navHover = $idx; $sender.Invalidate() }
})
$script:nav.Add_MouseLeave({ if ($script:navHover -ne -1) { $script:navHover = -1; $script:nav.Invalidate() } })
$script:nav.Add_MouseClick({
    param($sender, $e)
    $idx = Get-NavIndexAt ([int]$e.X)
    if ($idx -ge 0 -and $idx -lt $script:tabs.TabPages.Count) {
        $script:tabs.SelectedIndex = $idx
        $sender.Invalidate()
    }
})

$script:tabs.Add_SelectedIndexChanged({
    try {
        $ci = $script:tabs.SelectedIndex
        if ($ci -ge 0 -and $ci -lt $script:navColors.Count -and $script:hdrLine) { $script:hdrLine.BackColor = $script:navColors[$ci] }
    } catch { }
    try { if ($script:nav) { $script:nav.Invalidate() } } catch { }
})

# ---------- page: auto pot ----------
$pageAp = New-Object System.Windows.Forms.TabPage
$pageAp.Text = "自动药剂"
$pageAp.BackColor = $C_BG
$script:tabs.TabPages.Add($pageAp)

$null = New-UiLabel $pageAp "生命" 14 14 46 22 $C_FG
$script:apBarLife = New-UiBar $pageAp 64 12 300 24 ([System.Drawing.Color]::FromArgb(60, 180, 75))
$script:apTxtLife = New-UiLabel $pageAp "—" 380 14 210 22 $C_FG

$null = New-UiLabel $pageAp "法力" 14 46 46 22 $C_FG
$script:apBarMana = New-UiBar $pageAp 64 44 300 24 ([System.Drawing.Color]::FromArgb(50, 130, 235))
$script:apTxtMana = New-UiLabel $pageAp "—" 380 46 210 22 $C_FG

$null = New-UiLabel $pageAp "护盾" 14 78 46 22 $C_FG
$script:apBarShield = New-UiBar $pageAp 64 76 300 24 ([System.Drawing.Color]::FromArgb(70, 190, 200))
$script:apTxtShield = New-UiLabel $pageAp "—" 380 78 210 22 $C_FG

$script:apStatus = New-UiLabel $pageAp "正在连接游戏…" 14 108 600 22 $C_DIM

$script:btnArm = New-UiButton $pageAp $(if ($script:apArmed) { "停止 (F8)" } else { "开始 (F8)" }) 14 140 150 34
$script:btnApSave = New-UiButton $pageAp "保存配置" 176 140 110 34
$script:btnApDebug = New-UiButton $pageAp "调试 (F7)" 298 140 100 34
$script:btnAdmin = New-UiButton $pageAp "管理员重启" 410 140 120 34
$null = New-UiLabel $pageAp "若游戏以管理员身份运行，请点击「管理员重启」。" 14 368 600 44 $C_DIM

# ---------- page: economy ----------
$pageEco = New-Object System.Windows.Forms.TabPage
$pageEco.Text = "价格行情"
$pageEco.BackColor = $C_BG
$script:tabs.TabPages.Add($pageEco)

$null = New-UiLabel $pageEco "搜索" 6 10 40 20 $C_DIM
$script:ecoFilterBox = New-Object System.Windows.Forms.TextBox
$script:ecoFilterBox.SetBounds(48, 6, 176, 26)
$script:ecoFilterBox.BackColor = $C_FIELD; $script:ecoFilterBox.ForeColor = $C_FG; $script:ecoFilterBox.BorderStyle = "FixedSingle"
$script:ecoFilterBox.Text = [string]$script:ecoFilter
$pageEco.Controls.Add($script:ecoFilterBox)

$script:ecoCatBtn = New-UiButton $pageEco ($script:ecoCategory + "  ▾") 232 6 112 26
$script:ecoCatBtn.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5)

$script:ecoPriceBox = New-Object System.Windows.Forms.ComboBox
$script:ecoPriceBox.SetBounds(352, 6, 84, 26)
$script:ecoPriceBox.DropDownStyle = "DropDownList"
$script:ecoPriceBox.FlatStyle = "Flat"
$script:ecoPriceBox.BackColor = $C_FIELD
$script:ecoPriceBox.ForeColor = $C_FG
$script:ecoPriceBox.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5)
[void]$script:ecoPriceBox.Items.Add("混沌")
[void]$script:ecoPriceBox.Items.Add("崇高")
[void]$script:ecoPriceBox.Items.Add("神圣")
$script:ecoPriceBox.DrawMode = "OwnerDrawFixed"
$script:ecoPriceBox.ItemHeight = 18
$script:ecoPriceBox.Add_DrawItem({
    param($sender, $e)
    $g = $e.Graphics
    $g.FillRectangle((New-Object System.Drawing.SolidBrush $C_FIELD), $e.Bounds)
    $txt = $script:ecoPriceBox.Items[$e.Index].ToString()
    $g.DrawString($txt, $script:ecoPriceBox.Font, (New-Object System.Drawing.SolidBrush $C_FG), ($e.Bounds.Left + 7), ($e.Bounds.Top + 3))
})
$script:ecoPriceBox.SelectedIndex = switch ($script:ecoPriceMode) { "Chaos" { 0 } "Exalted" { 1 } default { 2 } }
$pageEco.Controls.Add($script:ecoPriceBox)

$script:ecoRefreshBtn = New-UiButton $pageEco "刷新" 444 6 60 26
$script:ecoRefreshBtn.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5)

$script:ecoCatMenu = New-Object System.Windows.Forms.ContextMenuStrip
$script:ecoCatMenu.BackColor = $C_BG
$script:ecoCatMenu.ForeColor = $C_FG
$script:ecoCatMenu.ShowImageMargin = $false
$script:ecoCatMenu.ShowCheckMargin = $false
$script:ecoCatMenu.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
foreach ($cat in $script:ecoCatList) {
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem
    $mi.Text = $cat
    $mi.BackColor = $C_BG
    $mi.ForeColor = $C_FG
    $mi.Tag = $cat
    $mi.Add_Click({ param($senderItem, $evt) Set-EcoCategory ([string]$senderItem.Tag) })
    [void]$script:ecoCatMenu.Items.Add($mi)
}

$script:ecoGrid = New-Object System.Windows.Forms.DataGridView
$script:ecoGrid.SetBounds(6, 40, 604, 528)
$script:ecoGrid.BackgroundColor = $C_BG
$script:ecoGrid.BorderStyle = "None"
$script:ecoGrid.GridColor = [System.Drawing.Color]::FromArgb(40, 40, 46)
$script:ecoGrid.EnableHeadersVisualStyles = $false
$script:ecoGrid.ColumnHeadersBorderStyle = "None"
$script:ecoGrid.ColumnHeadersHeight = 24
$script:ecoGrid.ColumnHeadersDefaultCellStyle.BackColor = $C_PANEL
$script:ecoGrid.ColumnHeadersDefaultCellStyle.ForeColor = $C_DIM
$script:ecoGrid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5, [System.Drawing.FontStyle]::Bold)
$script:ecoGrid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $C_PANEL
$script:ecoGrid.DefaultCellStyle.BackColor = $C_BG
$script:ecoGrid.DefaultCellStyle.ForeColor = $C_FG
$script:ecoGrid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(48, 48, 58)
$script:ecoGrid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
$script:ecoGrid.DefaultCellStyle.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5)
$script:ecoGrid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(27, 27, 32)
$script:ecoGrid.RowHeadersVisible = $false
$script:ecoGrid.AllowUserToAddRows = $false
$script:ecoGrid.AllowUserToResizeRows = $false
$script:ecoGrid.ReadOnly = $true
$script:ecoGrid.MultiSelect = $false
$script:ecoGrid.SelectionMode = "FullRowSelect"
$script:ecoGrid.AutoSizeColumnsMode = "None"
$script:ecoGrid.RowTemplate.Height = 24
$script:ecoGrid.ShowCellToolTips = $true

$iconCol = New-Object System.Windows.Forms.DataGridViewImageColumn
$iconCol.Name = "icon"; $iconCol.HeaderText = ""; $iconCol.Width = 26
$iconCol.ImageLayout = "Zoom"; $iconCol.Resizable = "False"; $iconCol.SortMode = "NotSortable"
[void]$script:ecoGrid.Columns.Add($iconCol)
[void]$script:ecoGrid.Columns.Add("name", "名称")
[void]$script:ecoGrid.Columns.Add("price", "混沌")
[void]$script:ecoGrid.Columns.Add("chg", "24h")
$script:ecoGrid.Columns["name"].AutoSizeMode = "Fill"
$script:ecoGrid.Columns["price"].Width = 86
$script:ecoGrid.Columns["chg"].Width = 64
$script:ecoGrid.Columns["price"].DefaultCellStyle.Alignment = "MiddleRight"
$script:ecoGrid.Columns["chg"].DefaultCellStyle.Alignment = "MiddleRight"
foreach ($col in @("name", "price", "chg")) { $script:ecoGrid.Columns[$col].SortMode = "Programmatic" }
$script:ecoGrid.Columns["price"].HeaderCell.SortGlyphDirection = [System.Windows.Forms.SortOrder]::Descending
$iconCol.DefaultCellStyle.NullValue = $null
$pageEco.Controls.Add($script:ecoGrid)

$script:ecoStatus = New-UiLabel $pageEco "加载中…" 6 574 604 22 $C_DIM

# ---------- page: ritual ----------
$pageRit = New-Object System.Windows.Forms.TabPage
$pageRit.Text = "祭坛浮窗"
$pageRit.BackColor = $C_BG
$script:tabs.TabPages.Add($pageRit)

$script:ritStatus = New-UiLabel $pageRit "加载价格库…" 14 14 600 22 $C_DIM
$null = New-UiLabel $pageRit "打开祭坛或重选奖励后自动查价。移开鼠标后补扫。`nF7 手动扫描    F8 标定    F9 清除    F10 更新价格" 14 42 600 50 $C_FG
$script:ritPosInfo = New-UiLabel $pageRit "自动识别祭坛区域" 14 96 600 20 $C_DIM
$null = New-UiLabel $pageRit "计价" 14 128 40 22 $C_FG
$script:ritMode = New-Object System.Windows.Forms.ComboBox
$script:ritMode.SetBounds(56, 124, 90, 24)
$script:ritMode.DropDownStyle = "DropDownList"; $script:ritMode.FlatStyle = "Flat"
$script:ritMode.BackColor = $C_FIELD; $script:ritMode.ForeColor = $C_FG
[void]$script:ritMode.Items.Add("混沌"); [void]$script:ritMode.Items.Add("神圣")
$script:ritMode.SelectedIndex = if ($script:ritPriceMode -eq "Divine") { 1 } else { 0 }
$pageRit.Controls.Add($script:ritMode)
$script:btnRitCal = New-UiButton $pageRit "标定 (F8)" 14 160 96 30
$script:btnRitScan = New-UiButton $pageRit "扫描 (F7)" 118 160 96 30
$script:btnRitClear = New-UiButton $pageRit "清除 (F9)" 222 160 96 30
$script:btnRitReload = New-UiButton $pageRit "更新价格 (F10)" 326 160 130 30
$script:chkRitEnabled = New-Object System.Windows.Forms.CheckBox
$script:chkRitEnabled.Text = "启用价格检查"; $script:chkRitEnabled.SetBounds(470, 165, 140, 22)
$script:chkRitEnabled.Checked = [bool]$script:ritEnabled
$script:chkRitEnabled.ForeColor = $C_FG; $script:chkRitEnabled.BackColor = [System.Drawing.Color]::Transparent
$pageRit.Controls.Add($script:chkRitEnabled)

if ($script:ritRect) {
    $script:ritPosInfo.Text = "祭坛区域已识别"
}

# ---------- page: expedition ----------
$pageExp = New-Object System.Windows.Forms.TabPage
$pageExp.Text = "远征浮窗"
$pageExp.BackColor = $C_BG
$script:tabs.TabPages.Add($pageExp)

$script:expStatus = New-UiLabel $pageExp "加载价格库…" 14 14 600 22 $C_DIM
$null = New-UiLabel $pageExp "首次使用按 F8 框选整个符形组合面板。`nF7 开关自动刷新    F9 清除    F10 更新价格" 14 42 600 50 $C_FG
$script:expPosInfo = New-UiLabel $pageExp "尚未标定远征面板" 14 96 600 20 $C_DIM
$null = New-UiLabel $pageExp "计价" 14 128 40 22 $C_FG
$script:expMode = New-Object System.Windows.Forms.ComboBox
$script:expMode.SetBounds(56, 124, 90, 24)
$script:expMode.DropDownStyle = "DropDownList"; $script:expMode.FlatStyle = "Flat"
$script:expMode.BackColor = $C_FIELD; $script:expMode.ForeColor = $C_FG
[void]$script:expMode.Items.Add("混沌"); [void]$script:expMode.Items.Add("神圣")
$script:expMode.SelectedIndex = if ($script:expPriceMode -eq "Divine") { 1 } else { 0 }
$pageExp.Controls.Add($script:expMode)
$script:chkExpAuto = New-Object System.Windows.Forms.CheckBox
$script:chkExpAuto.Text = "自动刷新（1.2 秒）"; $script:chkExpAuto.SetBounds(170, 126, 150, 22)
$script:chkExpAuto.Checked = [bool]$script:expAuto
$script:chkExpAuto.ForeColor = $C_FG; $script:chkExpAuto.BackColor = [System.Drawing.Color]::Transparent
$pageExp.Controls.Add($script:chkExpAuto)
$script:btnExpCal = New-UiButton $pageExp "标定 (F8)" 14 160 96 30
$script:btnExpScan = New-UiButton $pageExp "扫描 (F7)" 118 160 96 30
$script:btnExpClear = New-UiButton $pageExp "清除 (F9)" 222 160 96 30
$script:btnExpReload = New-UiButton $pageExp "更新价格 (F10)" 326 160 130 30
$script:chkExpEnabled = New-Object System.Windows.Forms.CheckBox
$script:chkExpEnabled.Text = "启用价格检查"; $script:chkExpEnabled.SetBounds(470, 165, 140, 22)
$script:chkExpEnabled.Checked = [bool]$script:expEnabled
$script:chkExpEnabled.ForeColor = $C_FG; $script:chkExpEnabled.BackColor = [System.Drawing.Color]::Transparent
$pageExp.Controls.Add($script:chkExpEnabled)

if ($script:expRect) {
    $script:expPosInfo.Text = "远征区域已标定"
}

# ---------- page: army ----------
$pageArmy = New-Object System.Windows.Forms.TabPage
$pageArmy.Text = "军队"
$pageArmy.BackColor = $C_BG
$script:tabs.TabPages.Add($pageArmy)

$script:armyStatus = New-UiLabel $pageArmy "打开 WORLD / Island Stronghold 军队界面后按 F7 扫描" 14 14 600 22 $C_DIM
$null = New-UiLabel $pageArmy "F7 扫描    F8 填充其他三支军队    F9 清除`n保留我的军队（Your Army）。操作时请勿移动鼠标，按 F7 或 F9 停止填充。" 14 42 600 64 $C_FG
$script:btnArmyScan = New-UiButton $pageArmy "扫描 (F7)" 14 114 110 30
$script:btnArmyFill = New-UiButton $pageArmy "自动填充 (F8)" 132 114 130 30
$script:btnArmyClear = New-UiButton $pageArmy "清除 (F9)" 270 114 96 30
$script:armyInfo = New-Object System.Windows.Forms.TextBox
$script:armyInfo.SetBounds(14, 156, 596, 440)
$script:armyInfo.Multiline = $true
$script:armyInfo.ReadOnly = $true
$script:armyInfo.ScrollBars = "Vertical"
$script:armyInfo.BackColor = $C_PANEL
$script:armyInfo.ForeColor = $C_FG
$script:armyInfo.BorderStyle = "None"
$script:armyInfo.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 8.5)
$pageArmy.Controls.Add($script:armyInfo)
Show-ArmyPlanSummary

# ---------- page: stash value ----------
$pageStash = New-Object System.Windows.Forms.TabPage
$pageStash.Text = "仓库价值"
$pageStash.BackColor = $C_BG
$script:tabs.TabPages.Add($pageStash)

$script:stashStatus = New-UiLabel $pageStash "打开仓库后自动估价" 14 14 600 22 $C_DIM
$script:stashTotal = New-UiLabel $pageStash "—" 14 40 600 34 $C_FG
$script:stashTotal.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 15, [System.Drawing.FontStyle]::Bold)

$script:chkStashAuto = New-Object System.Windows.Forms.CheckBox
$script:chkStashAuto.Text = "自动扫描（仓库打开时）"
$script:chkStashAuto.SetBounds(14, 84, 220, 22)
$script:chkStashAuto.Checked = [bool]$script:stashAuto
$script:chkStashAuto.ForeColor = $C_FG; $script:chkStashAuto.BackColor = [System.Drawing.Color]::Transparent
$pageStash.Controls.Add($script:chkStashAuto)

$script:btnStashScan = New-UiButton $pageStash "立即扫描 (F7)" 14 114 118 30
$script:btnStashReload = New-UiButton $pageStash "更新价格 (F10)" 140 114 126 30
$script:btnStashIdentify = New-UiButton $pageStash "识别未识别 (F8)" 274 114 140 30

$null = New-UiLabel $pageStash "支持 Currency、Delirium、Ritual、Abyss 和 Breach 的 Catalysts 页。`n不计入通货页底部两排自定义格和 Wombgifts。" 14 152 604 46 $C_DIM

$script:stashInfo = New-Object System.Windows.Forms.TextBox
$script:stashInfo.SetBounds(14, 202, 596, 392)
$script:stashInfo.Multiline = $true
$script:stashInfo.ReadOnly = $true
$script:stashInfo.ScrollBars = "Vertical"
$script:stashInfo.BackColor = $C_PANEL
$script:stashInfo.ForeColor = $C_FG
$script:stashInfo.BorderStyle = "None"
$script:stashInfo.Font = New-Object System.Drawing.Font("Consolas", 9)
$pageStash.Controls.Add($script:stashInfo)
$script:stashInfo.Text = "（等待扫描）"

# ---------- page: tablet price checker (stash -> Tablets) ----------
$pageTablet = New-Object System.Windows.Forms.TabPage
$pageTablet.Text = "石板查价"
$pageTablet.BackColor = $C_BG
if (!$script:stashTradePaused) { $script:tabs.TabPages.Add($pageTablet) }

$script:tblStatus = New-UiLabel $pageTablet "打开仓库 Tablets（碑牌）后按 F7 扫描" 14 14 600 22 $C_DIM
$null = New-UiLabel $pageTablet $(if ($script:stashTradePaused) { "仅识别，查价已暂停。F7 停止，F9 清除。" } else { "扫描时请勿移动鼠标。按 F7 停止，F9 清除价格。" }) 14 36 604 58 $C_FG

$script:btnTblScan = New-UiButton $pageTablet "扫描 (F7)" 14 100 104 30
$script:btnTblClear = New-UiButton $pageTablet "清除 (F9)" 126 100 104 30
$null = New-UiLabel $pageTablet "计价" 242 106 36 22 $C_FG
$script:tblMode = New-Object System.Windows.Forms.ComboBox
$script:tblMode.SetBounds(280, 102, 84, 24)
$script:tblMode.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$script:tblMode.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$script:tblMode.BackColor = $C_PANEL; $script:tblMode.ForeColor = $C_FG
[void]$script:tblMode.Items.Add("混沌"); [void]$script:tblMode.Items.Add("神圣")
$script:tblMode.SelectedIndex = if ($script:tblPriceMode -eq "Divine") { 1 } else { 0 }
$pageTablet.Controls.Add($script:tblMode)
$null = New-UiLabel $pageTablet "范围" 372 106 36 22 $C_FG
$script:tblRange = New-Object System.Windows.Forms.ComboBox
$script:tblRange.SetBounds(412, 102, 100, 24)
$script:tblRange.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$script:tblRange.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$script:tblRange.BackColor = $C_PANEL; $script:tblRange.ForeColor = $C_FG
[void]$script:tblRange.Items.Add("仅稀有"); [void]$script:tblRange.Items.Add("全部")
$script:tblRange.SelectedIndex = if ($script:tblOnlyRare) { 0 } else { 1 }
$pageTablet.Controls.Add($script:tblRange)
$null = New-UiLabel $pageTablet "最低挂单价" 520 106 84 22 $C_DIM

$script:tblInfo = New-Object System.Windows.Forms.TextBox
$script:tblInfo.SetBounds(14, 146, 596, 470)
$script:tblInfo.Multiline = $true
$script:tblInfo.ReadOnly = $true
$script:tblInfo.ScrollBars = "Vertical"
$script:tblInfo.BackColor = $C_PANEL
$script:tblInfo.ForeColor = $C_FG
$script:tblInfo.BorderStyle = "None"
$script:tblInfo.Font = New-Object System.Drawing.Font("Consolas", 9)
$pageTablet.Controls.Add($script:tblInfo)
$script:tblInfo.Text = "（等待扫描）"

# ---------- page: waystone price checker (stash -> Map tab) ----------
$pageWay = New-Object System.Windows.Forms.TabPage
$pageWay.Text = "界石查价"
$pageWay.BackColor = $C_BG
if (!$script:stashTradePaused) { $script:tabs.TabPages.Add($pageWay) }

$script:wayStatus = New-UiLabel $pageWay "打开仓库界石页（換界石）后按 F7 扫描" 14 14 600 22 $C_DIM
$null = New-UiLabel $pageWay $(if ($script:stashTradePaused) { "仅识别，查价已暂停。F7 停止，F9 清除。" } else { "扫描时请勿移动鼠标。按 F7 停止，F9 清除价格。`n≈ 表示估价。关闭相似估价后重扫，可逐项查价。" }) 14 36 604 58 $C_FG

$script:btnWayScan = New-UiButton $pageWay "扫描 (F7)" 14 100 104 30
$script:btnWayClear = New-UiButton $pageWay "清除 (F9)" 126 100 104 30
$null = New-UiLabel $pageWay "计价" 242 106 36 22 $C_FG
$script:wayMode = New-Object System.Windows.Forms.ComboBox
$script:wayMode.SetBounds(280, 102, 84, 24)
$script:wayMode.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$script:wayMode.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$script:wayMode.BackColor = $C_PANEL; $script:wayMode.ForeColor = $C_FG
[void]$script:wayMode.Items.Add("混沌"); [void]$script:wayMode.Items.Add("神圣")
$script:wayMode.SelectedIndex = if ($script:wayPriceMode -eq "Divine") { 1 } else { 0 }
$pageWay.Controls.Add($script:wayMode)
$null = New-UiLabel $pageWay "范围" 372 106 36 22 $C_FG
$script:wayRange = New-Object System.Windows.Forms.ComboBox
$script:wayRange.SetBounds(412, 102, 100, 24)
$script:wayRange.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$script:wayRange.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$script:wayRange.BackColor = $C_PANEL; $script:wayRange.ForeColor = $C_FG
[void]$script:wayRange.Items.Add("仅稀有"); [void]$script:wayRange.Items.Add("全部")
$script:wayRange.SelectedIndex = if ($script:wayOnlyRare) { 0 } else { 1 }
$pageWay.Controls.Add($script:wayRange)
$script:wayEstimateBox=New-Object System.Windows.Forms.CheckBox
$script:wayEstimateBox.SetBounds(518,101,94,26)
$script:wayEstimateBox.Text="≈ 相似估价"
$script:wayEstimateBox.ForeColor=$C_FG
$script:wayEstimateBox.Checked=$script:wayEstimate
$pageWay.Controls.Add($script:wayEstimateBox)
if ($script:stashTradePaused) {
    $script:wayEstimateBox.Visible=$false
    $script:tblMode.Enabled=$false
    $script:wayMode.Enabled=$false
}
$script:wayEstimateBox.Add_CheckedChanged({
    $script:wayEstimate=$script:wayEstimateBox.Checked
    Save-ToolkitSettings
})

$script:wayInfo = New-Object System.Windows.Forms.TextBox
$script:wayInfo.SetBounds(14, 146, 596, 470)
$script:wayInfo.Multiline = $true
$script:wayInfo.ReadOnly = $true
$script:wayInfo.ScrollBars = "Vertical"
$script:wayInfo.BackColor = $C_PANEL
$script:wayInfo.ForeColor = $C_FG
$script:wayInfo.BorderStyle = "None"
$script:wayInfo.Font = New-Object System.Drawing.Font("Consolas", 9)
$pageWay.Controls.Add($script:wayInfo)
$script:wayInfo.Text = "（等待扫描）"

# ---------- page: settings (preferences + debug log export) ----------
. (Join-Path $script:toolsDirData 'poe2-well-ui.ps1')
$pageSettings = New-Object System.Windows.Forms.TabPage
$pageSettings.Text = "设置"
$pageSettings.BackColor = $C_BG
$script:tabs.TabPages.Add($pageSettings)

$grp = New-Object System.Windows.Forms.GroupBox
$grp.Text = "阈值与行为（自动药剂）"
$grp.SetBounds(10, 186, 598, 172)
$grp.ForeColor = $C_FG
$pageAp.Controls.Add($grp)

$null = New-UiLabel $grp "生命阈值 %" 16 32 90 22 $C_FG
$script:numLifeTh = New-Object System.Windows.Forms.NumericUpDown
$script:numLifeTh.SetBounds(108, 28, 64, 24); $script:numLifeTh.Minimum = 1; $script:numLifeTh.Maximum = 100; $script:numLifeTh.Value = [decimal](Clamp-Int $script:apLifeTh 1 100 65)
$script:numLifeTh.BackColor = $C_FIELD; $script:numLifeTh.ForeColor = $C_FG
$grp.Controls.Add($script:numLifeTh)
$script:chkLife = New-Object System.Windows.Forms.CheckBox
$script:chkLife.Text = "启用生命药剂"; $script:chkLife.SetBounds(188, 30, 130, 22); $script:chkLife.Checked = [bool]$script:apUseLife
$script:chkLife.ForeColor = $C_FG; $script:chkLife.BackColor = [System.Drawing.Color]::Transparent
$grp.Controls.Add($script:chkLife)
$null = New-UiLabel $grp "生命键" 340 32 60 22 $C_FG
$script:txtLifeKey = New-Object System.Windows.Forms.TextBox
$script:txtLifeKey.SetBounds(398, 28, 48, 24); $script:txtLifeKey.Text = [string]$script:apLifeKey; $script:txtLifeKey.TextAlign = "Center"
$script:txtLifeKey.BackColor = $C_FIELD; $script:txtLifeKey.ForeColor = $C_FG; $script:txtLifeKey.BorderStyle = "FixedSingle"
$grp.Controls.Add($script:txtLifeKey)

$null = New-UiLabel $grp "法力阈值 %" 16 64 90 22 $C_FG
$script:numManaTh = New-Object System.Windows.Forms.NumericUpDown
$script:numManaTh.SetBounds(108, 60, 64, 24); $script:numManaTh.Minimum = 1; $script:numManaTh.Maximum = 100; $script:numManaTh.Value = [decimal](Clamp-Int $script:apManaTh 1 100 50)
$script:numManaTh.BackColor = $C_FIELD; $script:numManaTh.ForeColor = $C_FG
$grp.Controls.Add($script:numManaTh)
$script:chkMana = New-Object System.Windows.Forms.CheckBox
$script:chkMana.Text = "启用魔力药剂"; $script:chkMana.SetBounds(188, 62, 130, 22); $script:chkMana.Checked = [bool]$script:apUseMana
$script:chkMana.ForeColor = $C_FG; $script:chkMana.BackColor = [System.Drawing.Color]::Transparent
$grp.Controls.Add($script:chkMana)
$null = New-UiLabel $grp "法力键" 340 64 60 22 $C_FG
$script:txtManaKey = New-Object System.Windows.Forms.TextBox
$script:txtManaKey.SetBounds(398, 60, 48, 24); $script:txtManaKey.Text = [string]$script:apManaKey; $script:txtManaKey.TextAlign = "Center"
$script:txtManaKey.BackColor = $C_FIELD; $script:txtManaKey.ForeColor = $C_FG; $script:txtManaKey.BorderStyle = "FixedSingle"
$grp.Controls.Add($script:txtManaKey)

$null = New-UiLabel $grp "检测间隔 ms" 16 96 90 22 $C_FG
$script:numInterval = New-Object System.Windows.Forms.NumericUpDown
$script:numInterval.SetBounds(108, 92, 64, 24); $script:numInterval.Minimum = 50; $script:numInterval.Maximum = 1000; $script:numInterval.Value = [decimal](Clamp-Int $script:apInterval 50 1000 100)
$script:numInterval.BackColor = $C_FIELD; $script:numInterval.ForeColor = $C_FG
$grp.Controls.Add($script:numInterval)
$null = New-UiLabel $grp "喝药冷却 ms" 190 96 100 22 $C_FG
$script:numPress = New-Object System.Windows.Forms.NumericUpDown
$script:numPress.SetBounds(296, 92, 64, 24); $script:numPress.Minimum = 200; $script:numPress.Maximum = 5000; $script:numPress.Value = [decimal](Clamp-Int $script:apPressMs 200 5000 1200)
$script:numPress.BackColor = $C_FIELD; $script:numPress.ForeColor = $C_FG
$grp.Controls.Add($script:numPress)
$null = New-UiLabel $grp "仅在游戏窗口处于前台时自动喝药。" 16 132 560 20 $C_DIM

$grpDbg = New-Object System.Windows.Forms.GroupBox
$grpDbg.Text = "调试与日志"
$grpDbg.SetBounds(10, 328, 598, 122)
$grpDbg.ForeColor = $C_FG
$pageSettings.Controls.Add($grpDbg)

$script:btnTblExport = New-UiButton $grpDbg "导出调试日志" 16 32 140 32
$null = New-UiLabel $grpDbg "包含系统信息、设置和日志。登录凭据会隐藏。" 172 40 412 38 $C_DIM
$script:setExportStatus = New-UiLabel $grpDbg "尚未导出" 16 84 564 22 $C_DIM

$script:btnSetSave = New-UiButton $pageSettings "保存设置" 14 86 120 32
$script:setSaveStatus = New-UiLabel $pageSettings "切换页签时自动保存。" 146 93 450 22 $C_DIM


$grpLogin = New-Object System.Windows.Forms.GroupBox
$grpLogin.Text = "PoE 站点登录（可选）"
$grpLogin.SetBounds(10, 134, 598, 176)
$grpLogin.ForeColor = $C_FG
$pageSettings.Controls.Add($grpLogin)
$null = New-UiLabel $grpLogin "登录后可提高查价限额。登录信息会保存在本机。" 16 27 566 24 $C_DIM
$script:btnTblOpenLogin = New-UiButton $grpLogin "浏览器登录" 16 59 120 30
$script:btnTblLoginClear = New-UiButton $grpLogin "清除登录" 144 59 100 30
$script:tblLoginStatus = New-UiLabel $grpLogin "" 260 65 320 24 $C_DIM
$script:loginFeedback = New-UiLabel $grpLogin "" 16 104 566 54 $C_DIM
Update-TabletLoginUi


$script:miniCheck = [Windows.Forms.CheckBox]::new()
$script:miniCheck.Text = '最小化时显示悬浮工具栏'
$script:miniCheck.SetBounds(16,468,580,28)
$script:miniCheck.Checked = $script:showMiniBar
$pageSettings.Controls.Add($script:miniCheck)

# Show independently without taking focus from the game.
Add-Type -WarningAction SilentlyContinue -ReferencedAssemblies System.Windows.Forms -TypeDefinition @"
public sealed class ToolkitMiniBar : System.Windows.Forms.Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override System.Windows.Forms.CreateParams CreateParams {
        get {
            var cp = base.CreateParams;
            cp.ExStyle |= 0x08000080; // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
            return cp;
        }
    }
}
"@
$script:miniBar = [ToolkitMiniBar]::new()
$script:miniBar.FormBorderStyle = 'None'
$script:miniBar.ShowInTaskbar = $false
$script:miniBar.StartPosition = 'Manual'
$script:miniBar.TopMost = $true
$script:miniBar.BackColor = $C_HEADER
$script:miniBar.ClientSize = [Drawing.Size]::new(264,32)
$script:miniTips = [Windows.Forms.ToolTip]::new()
$script:miniIconFont = [Drawing.Font]::new('Segoe MDL2 Assets',11)
function New-MiniButton($x,$glyph,$tip) {
    $button = [Windows.Forms.Button]::new()
    $button.SetBounds($x,0,32,32)
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderSize = 0
    $button.FlatAppearance.MouseOverBackColor = $C_HOVER
    $button.Font = $script:miniIconFont
    $button.ForeColor = $C_FG
    $button.Text = [char]$glyph
    $button.AccessibleName = $tip
    $script:miniTips.SetToolTip($button,$tip)
    $script:miniBar.Controls.Add($button)
    return $button
}
$script:miniRestore = New-MiniButton 0 0xE70E '还原主窗口'
$script:miniSettings = New-MiniButton 200 0xE713 '打开工具设置'
$script:miniHide = New-MiniButton 232 0xE711 '暂时隐藏悬浮工具栏'
$script:miniTitle = [Windows.Forms.Label]::new()
$script:miniTitle.SetBounds(32,0,168,32)
$script:miniTitle.TextAlign = 'MiddleCenter'
$script:miniTitle.Text = 'PoE2 Toolkit'
$script:miniTitle.ForeColor = $C_ACCENT
$script:miniTitle.Font = [Drawing.Font]::new('Segoe UI',10)
$script:miniTitle.Cursor = [Windows.Forms.Cursors]::SizeAll
$script:miniTips.SetToolTip($script:miniTitle,'拖动以移动，单击还原窗口')
$script:miniBar.Controls.Add($script:miniTitle)

function Set-MiniPosition([int]$x,[int]$y) {
    $bar = $script:miniBar
    $area = [Windows.Forms.Screen]::FromRectangle([Drawing.Rectangle]::new($x,$y,$bar.Width,$bar.Height)).WorkingArea
    $bar.Location = [Drawing.Point]::new([Math]::Max($area.Left,[Math]::Min($x,$area.Right-$bar.Width)),
                                         [Math]::Max($area.Top,[Math]::Min($y,$area.Bottom-$bar.Height)))
}
function Restore-Toolkit {
    $script:form.WindowState = 'Normal'
    $script:form.Activate()
}
$script:miniRestore.Add_Click({ Restore-Toolkit })
$script:miniSettings.Add_Click({
    Restore-Toolkit
    $script:tabs.SelectedTab = $pageSettings
})
$script:miniHide.Add_Click({ $script:miniBar.Hide() })
$script:miniTitle.Add_MouseDown({
    param($sender,$e)
    if ($e.Button -ne 'Left') { return }
    $script:miniStart = [Windows.Forms.Cursor]::Position
    $script:miniOrigin = $script:miniBar.Location
    $script:miniMoved = $false
    $sender.Capture = $true
})
$script:miniTitle.Add_MouseMove({
    param($sender,$e)
    if (!$script:miniStart -or $e.Button -ne 'Left') { return }
    $pt = [Windows.Forms.Cursor]::Position
    $dx = $pt.X - $script:miniStart.X
    $dy = $pt.Y - $script:miniStart.Y
    if (!$script:miniMoved -and [Math]::Abs($dx)+[Math]::Abs($dy) -lt 4) { return }
    $script:miniMoved = $true
    Set-MiniPosition ($script:miniOrigin.X+$dx) ($script:miniOrigin.Y+$dy)
})
$script:miniTitle.Add_MouseUp({
    param($sender,$e)
    if (!$script:miniStart -or $e.Button -ne 'Left') { return }
    $script:miniStart = $null
    $sender.Capture = $false
    if (!$script:miniMoved) { Restore-Toolkit; return }
    $script:miniLeft = $script:miniBar.Left
    $script:miniTop = $script:miniBar.Top
    Save-ToolkitSettings
})
function Update-MiniBar {
    if ($script:miniBar.IsDisposed) { return }
    if (!$script:showMiniBar -or $script:form.WindowState -ne 'Minimized') {
        $script:miniBar.Hide()
        return
    }
    if ($null -ne $script:miniLeft -and $null -ne $script:miniTop) {
        Set-MiniPosition $script:miniLeft $script:miniTop
    } else {
        $area = [Windows.Forms.Screen]::FromRectangle($script:form.RestoreBounds).WorkingArea
        Set-MiniPosition ($area.Right-$script:miniBar.Width-16) ($area.Top+12)
    }
    $script:miniBar.Show()
}
$script:miniCheck.Add_CheckedChanged({
    $script:showMiniBar = $script:miniCheck.Checked
    Update-MiniBar
    Save-ToolkitSettings
})
$script:form.Add_Resize({ Update-MiniBar })
$script:form.Add_FormClosed({
    $script:miniTips.Dispose()
    $script:miniTitle.Font.Dispose()
    $script:miniBar.Dispose()
    $script:miniIconFont.Dispose()
})

# subtle feature-color strip at the top of each page
$null = New-UiLabel $pageSettings "游戏语言" 14 20 92 26 $C_FG
$script:languageBox = New-Object System.Windows.Forms.ComboBox
$script:languageBox.SetBounds(110,16,210,28)
$script:languageBox.DropDownStyle = 'DropDownList'
$script:languageBox.Items.AddRange([object[]]@('English','简体中文','繁體中文'))
$script:languageBox.SelectedIndex = [array]::IndexOf(@('en','zh','tw'),$script:Language)
$pageSettings.Controls.Add($script:languageBox)
$null = New-UiLabel $pageSettings "中文识别需要 Python 和 RapidOCR。" 14 54 590 26 $C_DIM
$script:languageBox.Add_SelectedIndexChanged({
    foreach ($kind in 'Well','Expedition','Stash') { Cancel-OcrWork $kind }
    $script:Language = @('en','zh','tw')[$script:languageBox.SelectedIndex]
    Stop-ZhOcr
    $script:expReader=$null
    Clear-Ritual
    $script:expItems = @(); $script:expLastSig = ""
    Hide-ExpeditionOverlay
    Save-ToolkitSettings
})
$script:pageList = @($script:tabs.TabPages)
for ($pi = 0; $pi -lt $script:pageList.Count; $pi++) {
    try {
        $strip = New-Object System.Windows.Forms.Panel
        $strip.SetBounds(0, 0, 616, 3)
        $strip.BackColor = $script:navColors[$pi]
        $strip.TabStop = $false
        $strip.Enabled = $false
        $script:pageList[$pi].Controls.Add($strip)
    } catch { }
}

# ---------- stash value overlay (total value beside the stash tab bar) ----------
$script:stashOverlay = New-Object System.Windows.Forms.Form
$script:stashOverlay.Text = "StashValueOverlay"
$script:stashOverlay.FormBorderStyle = "None"
$script:stashOverlay.StartPosition = "Manual"
$script:stashOverlay.ShowInTaskbar = $false
$script:stashOverlay.TopMost = $true
$script:stashOverlay.BackColor = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:stashOverlay.TransparencyKey = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:stashOverlay.Visible = $false
$script:stashOverlay.Add_Load({
    $ex = [RW.U]::GetWindowLong($script:stashOverlay.Handle, -20)
    [void][RW.U]::SetWindowLong($script:stashOverlay.Handle, -20, ($ex -bor 0x20 -bor 0x08000000 -bor 0x80))
})
$script:stashOverlay.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = "AntiAlias"
    $w = $script:stashOverlay.ClientSize.Width; $h = $script:stashOverlay.ClientSize.Height
    if ($w -le 2 -or $h -le 2) { return }
    $plate = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(215, 14, 13, 11))
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(200, 196, 160, 90)), 1
    $g.FillRectangle($plate, 0, 0, $w - 1, $h - 1)
    $g.DrawRectangle($pen, 0, 0, $w - 1, $h - 1)
    $font = $script:stashOvFont
    if (-not $font) { $font = New-Object System.Drawing.Font("Microsoft YaHei UI", 10.5, [System.Drawing.FontStyle]::Bold) }
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
    $txt = if ($script:stashLanguage -eq 'tw') { '總價值  ' + $script:stashOvText } else { '总价值  ' + $script:stashOvText }
    $shadow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(235, 0, 0, 0))
    $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 236, 214, 150))
    $rf = New-Object System.Drawing.RectangleF 1.5, 1.5, $w, $h
    $rf2 = New-Object System.Drawing.RectangleF 0, 0, $w, $h
    $g.DrawString($txt, $font, $shadow, $rf, $sf)
    $g.DrawString($txt, $font, $brush, $rf2, $sf)
})

# ---------- tablet price overlay (prices on each tablet cell) ----------
$script:tblOverlay = New-Object System.Windows.Forms.Form
$script:tblOverlay.Text = "TabletPriceOverlay"
$script:tblOverlay.FormBorderStyle = "None"
$script:tblOverlay.StartPosition = "Manual"
$script:tblOverlay.ShowInTaskbar = $false
$script:tblOverlay.TopMost = $true
$script:tblOverlay.BackColor = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:tblOverlay.TransparencyKey = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:tblOverlay.Visible = $false
$script:tblOverlay.Add_Load({
    $ex = [RW.U]::GetWindowLong($script:tblOverlay.Handle, -20)
    [void][RW.U]::SetWindowLong($script:tblOverlay.Handle, -20, ($ex -bor 0x20 -bor 0x08000000 -bor 0x80))
})
$script:tblOverlay.Add_Paint({
    param($sender, $e)
    $font = $compact = $plate = $penSel = $brGreen = $brGold = $brDim = $brAmber = $sf = $null
    try {
        $g = $e.Graphics
        $g.SmoothingMode = "AntiAlias"
        $geo = $script:tblOverlayGeo
        if (-not $geo) { return }
        $cell = [double]$geo.Cell
        $tw = [double]$geo.TileW
        $fh = [Math]::Max(10.0, $cell * 0.24)
        $font = New-Object System.Drawing.Font("Segoe UI", [single]$fh, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $compact = [Drawing.Font]::new('Segoe UI', [single]($fh * 0.72), [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
        $plate = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(215, 8, 10, 14))
        $penSel = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(210, 214, 176, 96)), 1
        $brGreen = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 140, 235, 130))
        $brGold = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 255, 212, 96))
        $brDim = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(235, 196, 200, 208))
        $brAmber = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 255, 190, 110))
        $sf = New-Object System.Drawing.StringFormat
        $sf.Alignment = [System.Drawing.StringAlignment]::Center
        $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
        $sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
        $div = [double]$script:chaosPerDiv
        if ($div -le 0) { $div = 21.4 }
        $mode = [string]$script:tblPriceMode
        foreach ($it in $script:tblResults) {
            if (-not $it) { continue }
            if ($it.Skipped) { continue }
            $x = [single]($geo.X + [int]$it.C * $cell)
            $y = [single]($geo.Y + [int]$it.R * $cell)
            $txt = '?'; $br = $brDim; $isPriced = $false
            if ($it.Ok) {
                $rec = $null
                if ($it.Key -and $script:tradePrices.ContainsKey([string]$it.Key)) { $rec = $script:tradePrices[[string]$it.Key] }
                if ($rec) {
                    if ($rec.NotFound) {
                        $est = Get-TabletEstimate $it
                        if ($est -and $est.State -eq 'ok') {
                            try {
                                $ch = [double]$est.Chaos
                                $td = if ($div -gt 0) { $ch / $div } else { 0 }
                                $txt = '≈' + (Format-OverlayPrice ([pscustomobject]@{ Chaos = $ch; Divine = $td }) $mode)
                                $br = $brAmber; $isPriced = $true
                            } catch { $txt = '—'; $br = $brDim }
                        } else { $txt = '—'; $br = $brDim }
                    }
                    else {
                        try {
                            $ch = [double]$rec.Chaos
                            $td = if ($div -gt 0) { $ch / $div } else { 0 }
                            $txt = Format-OverlayPrice ([pscustomobject]@{ Chaos = $ch; Divine = $td }) $mode
                            if ($td -ge 1) { $br = $brGold } else { $br = $brGreen }
                            $isPriced = $true
                        } catch { $txt = '?' }
                    }
                } else { $txt = '…' }
            }
            $h = [single]($cell * 0.36)
            $w = [single]$tw
            $px = [single]($x + ($cell - $w) / 2.0)
            $py = [single]($y + ($cell - $h) / 2.0)
            $g.FillRectangle($plate, $px, $py, $w, $h)
            if ($isPriced) { $g.DrawRectangle($penSel, $px, $py, $w - 1, $h - 1) }
            $df = if ($txt.Length -ge 6) { $compact } else { $font }
            $g.DrawString($txt, $df, $br, ([Drawing.RectangleF]::new($px, $py, $w, $h)), $sf)
        }
    } catch { Write-KitLog ("tbl overlay: " + $_.Exception.Message) "paint-tbl" 60 } finally {
        foreach ($resource in @($font, $compact, $plate, $penSel, $brGreen, $brGold, $brDim, $brAmber, $sf)) {
            if ($null -ne $resource) { $resource.Dispose() }
        }
    }
})

# ---------- waystone price overlay (prices on each waystone cell) ----------
$script:wayOverlay = New-Object System.Windows.Forms.Form
$script:wayOverlay.Text = "WaystonePriceOverlay"
$script:wayOverlay.FormBorderStyle = "None"
$script:wayOverlay.StartPosition = "Manual"
$script:wayOverlay.ShowInTaskbar = $false
$script:wayOverlay.TopMost = $true
$script:wayOverlay.BackColor = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:wayOverlay.TransparencyKey = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:wayOverlay.Visible = $false
$script:wayOverlay.Add_Load({
    $ex = [RW.U]::GetWindowLong($script:wayOverlay.Handle, -20)
    [void][RW.U]::SetWindowLong($script:wayOverlay.Handle, -20, ($ex -bor 0x20 -bor 0x08000000 -bor 0x80))
})
$script:wayOverlay.Add_Paint({
    param($sender, $e)
    $font = $compact = $plate = $penSel = $brGreen = $brGold = $brDim = $sf = $null
    try {
        $g = $e.Graphics
        $g.SmoothingMode = "AntiAlias"
        $geo = $script:wayOverlayGeo
        if (-not $geo) { return }
        $cell = [double]$geo.Cell
        $tw = [double]$geo.TileW
        $fh = [Math]::Max(10.0, $cell * 0.24)
        $font = New-Object System.Drawing.Font("Segoe UI", [single]$fh, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $compact = [Drawing.Font]::new('Segoe UI', [single]($fh * 0.72), [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
        $plate = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(215, 8, 10, 14))
        $penSel = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(210, 214, 176, 96)), 1
        $brGreen = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 140, 235, 130))
        $brGold = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 255, 212, 96))
        $brDim = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(235, 196, 200, 208))
        $sf = New-Object System.Drawing.StringFormat
        $sf.Alignment = [System.Drawing.StringAlignment]::Center
        $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
        $sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
        $div = [double]$script:chaosPerDiv
        if ($div -le 0) { $div = 21.4 }
        $mode = [string]$script:wayPriceMode
        foreach ($it in $script:wayResults) {
            if (-not $it) { continue }
            if ($it.Skipped) { continue }
            $x = [single]($geo.X + [int]$it.C * $cell)
            $y = [single]($geo.Y + [int]$it.R * $cell)
            $txt = '?'; $br = $brDim; $isPriced = $false
            if ($it.Ok) {
                $state=Get-WaystonePriceState $it
                $rec=if ($state.State -in 'ok','none') { $state.Rec } else { $null }
                if ($rec) {
                    if ($rec.NotFound) { $txt = '—'; $br = $brDim }
                    else {
                        try {
                            $ch = [double]$rec.Chaos
                            $td = if ($div -gt 0) { $ch / $div } else { 0 }
                            $txt = Format-OverlayPrice ([pscustomobject]@{ Chaos = $ch; Divine = $td }) $mode
                            if ($it.Source) { $txt="≈$txt" }
                            if ($td -ge 1) { $br = $brGold } else { $br = $brGreen }
                            $isPriced = $true
                        } catch { $txt = '?' }
                    }
                } else { $txt = '…' }
            }
            $h = [single]($cell * 0.36)
            $w = [single]$tw
            $px = [single]($x + ($cell - $w) / 2.0)
            $py = [single]($y + ($cell - $h) / 2.0)
            $g.FillRectangle($plate, $px, $py, $w, $h)
            if ($isPriced) { $g.DrawRectangle($penSel, $px, $py, $w - 1, $h - 1) }
            $df = if ($txt.Length -ge 6) { $compact } else { $font }
            $g.DrawString($txt, $df, $br, ([Drawing.RectangleF]::new($px, $py, $w, $h)), $sf)
        }
    } catch { Write-KitLog ("way overlay: " + $_.Exception.Message) "paint-way" 60 } finally {
        foreach ($resource in @($font, $compact, $plate, $penSel, $brGreen, $brGold, $brDim, $sf)) {
            if ($null -ne $resource) { $resource.Dispose() }
        }
    }
})

# ---------- ritual overlay ----------
$script:ritOverlay = New-Object System.Windows.Forms.Form
[System.Windows.Forms.Control].GetProperty('DoubleBuffered',[Reflection.BindingFlags]'NonPublic,Instance').SetValue($script:ritOverlay,$true,$null)
$script:ritOverlay.Text = "RitualOverlay"
$script:ritOverlay.FormBorderStyle = "None"
$script:ritOverlay.StartPosition = "Manual"
$script:ritOverlay.ShowInTaskbar = $false
$script:ritOverlay.TopMost = $true
$script:ritOverlay.BackColor = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:ritOverlay.TransparencyKey = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:ritOverlay.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$script:ritOverlay.Visible = $false
$script:ritOverlay.Add_Load({
    $ex = [RW.U]::GetWindowLong($script:ritOverlay.Handle, -20)
    [void][RW.U]::SetWindowLong($script:ritOverlay.Handle, -20, ($ex -bor 0x20 -bor 0x08000000 -bor 0x80))
})
$script:ritOverlay.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = "AntiAlias"
    $rect = $script:ritRect
    if (-not $rect -or $rect.Width -le 0) { return }
    $cw = $rect.Width / [double]$script:ritCols
    $ch = $rect.Height / [double]$script:ritRows
    $dimBrush = $shadow = $plateBrush = $sizeBrush = $outlinePen = $sizeFont = $goldPen = $cyanPen = $goldBrush = $cyanBrush = $priceBrush = $priceFont = $unknownFont = $nf = $warnBrush = $null
    try {
        $dimBrush = [Drawing.SolidBrush]::new($C_DIM)
        $shadow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(230, 0, 0, 0))
        $plateBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(150, 0, 0, 0))
        $sizeBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(235, 205, 225, 255))
        $outlinePen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(95, 110, 200, 255)), 1
        $sizeFont = New-Object System.Drawing.Font("Segoe UI", 7, [System.Drawing.FontStyle]::Bold)
        # price highlights: #1 most valuable = gold, ranks 2-5 = cyan
        $goldCol = [System.Drawing.Color]::FromArgb(255, 212, 68)
        $cyanCol = [System.Drawing.Color]::FromArgb(96, 212, 255)
        $goldPen = New-Object System.Drawing.Pen $goldCol, 3
        $cyanPen = New-Object System.Drawing.Pen $cyanCol, 2
        $goldBrush = New-Object System.Drawing.SolidBrush $goldCol
        $cyanBrush = New-Object System.Drawing.SolidBrush $cyanCol
        $priceBrush = New-Object System.Drawing.SolidBrush $C_UP
        $priceFont = [Drawing.Font]::new("Consolas", 15, [Drawing.FontStyle]::Bold)
        $unknownFont = [Drawing.Font]::new("Segoe UI", 11, [Drawing.FontStyle]::Bold)
        $nf = [Drawing.Font]::new("Segoe UI", 7.5)
        $warnBrush = [Drawing.SolidBrush]::new($C_WARN)
        $rankOf = @{}
        $priced = New-Object System.Collections.ArrayList
        for ($gi = 0; $gi -lt $script:ritGroups.Count; $gi++) {
            $gp = $script:ritGroups[$gi].Price
            if ($gp) { [void]$priced.Add([pscustomobject]@{ I = $gi; V = [double]$gp.Chaos }) }
        }
        $order = @($priced | Sort-Object V -Descending)
        for ($ri = 0; $ri -lt $order.Count; $ri++) {
            $rankOf[[int]$order[$ri].I] = [int]($ri + 1)
        }
        $gi = -1
        foreach ($grp in $script:ritGroups) {
            $gi++
            $x = [int]($grp.C0 * $cw); $y = [int]($grp.R0 * $ch)
            $w = [int](($grp.C1 - $grp.C0 + 1) * $cw); $h = [int](($grp.R1 - $grp.R0 + 1) * $ch)
            $rk = 0
            if ($rankOf.ContainsKey($gi)) { $rk = [int]$rankOf[$gi] }
            $borderPen = $outlinePen; $txtBrush = $priceBrush; $pad = 0
            if ($rk -eq 1) { $borderPen = $goldPen; $txtBrush = $goldBrush; $pad = 1 }
            elseif ($rk -ge 2 -and $rk -le 5) { $borderPen = $cyanPen; $txtBrush = $cyanBrush }
            $g.DrawRectangle($borderPen, ($x - $pad), ($y - $pad), ($w - 1 + 2 * $pad), ($h - 1 + 2 * $pad))
            $szTxt = ("{0}x{1}" -f ($grp.C1 - $grp.C0 + 1), ($grp.R1 - $grp.R0 + 1))
            $g.FillRectangle($plateBrush, $x + 1, $y + 1, 26, 12)
            $g.DrawString($szTxt, $sizeFont, $sizeBrush, ($x + 2), ($y - 1))
            $nm = Get-ZhDisplay ([string]$grp.Name)
            if ($script:Language -ne "en" -and $nm.Length -gt [math]::Floor($w/10)) { $nm = $nm.Substring(0,[math]::Max(1,[int][math]::Floor($w/10)-1)) + "…" }
            if ($nm.Length -gt 26) { $nm = $nm.Substring(0, 26) }
            if ($grp.Price) {
                $priceTxt = Format-OverlayPrice $grp.Price $script:ritPriceMode
                $f = $priceFont
                $size = $g.MeasureString($priceTxt, $f)
                $tx = $x + ($w - $size.Width) / 2; $ty = $y + $h / 2 - $size.Height
                $g.FillRectangle($plateBrush, [int]($tx - 4), [int]($ty - 2), [int]($size.Width + 8), [int]($size.Height + 4))
                $g.DrawString($priceTxt, $f, $shadow, ($tx + 1.5), ($ty + 1.5))
                $g.DrawString($priceTxt, $f, $txtBrush, $tx, $ty)
            } else {
                $f = $unknownFont
                $tw = $g.MeasureString("价格未知", $f)
                $tx = $x + ($w - $tw.Width) / 2; $ty = $y + $h / 2 - $tw.Height
                $g.DrawString("价格未知", $f, $shadow, ($tx + 1.5), ($ty + 1.5))
                $g.DrawString("价格未知", $f, $warnBrush, $tx, $ty)
            }
            $nw = $g.MeasureString($nm, $nf)
            $nx = $x + ($w - $nw.Width) / 2; $ny = $y + $h - 19
            $g.DrawString($nm, $nf, $shadow, ($nx + 1), ($ny + 1))
            $g.DrawString($nm, $nf, $dimBrush, $nx, $ny)
        }
    } finally {
        foreach ($resource in @($dimBrush, $shadow, $plateBrush, $sizeBrush, $outlinePen, $sizeFont, $goldPen, $cyanPen, $goldBrush, $cyanBrush, $priceBrush, $priceFont, $unknownFont, $nf, $warnBrush)) {
            if ($null -ne $resource) { $resource.Dispose() }
        }
    }
})

# ---------- ritual calibration ----------
$script:ritCalib = New-Object System.Windows.Forms.Form
$script:ritCalib.FormBorderStyle = "None"
$script:ritCalib.StartPosition = "Manual"
$script:ritCalib.WindowState = "Maximized"
$script:ritCalib.TopMost = $true
$script:ritCalib.Opacity = 0.35
$script:ritCalib.BackColor = [System.Drawing.Color]::Black
$script:ritCalib.ShowInTaskbar = $false
$script:ritCalib.Cursor = [System.Windows.Forms.Cursors]::Cross
$ritCalTitle = New-Object System.Windows.Forms.Label
$ritCalTitle.Text = "拖拽框选祭坛奖励格子区域（框住全部行列），松开鼠标保存"
$ritCalTitle.AutoSize = $true
$ritCalTitle.BackColor = [System.Drawing.Color]::FromArgb(20, 20, 20)
$ritCalTitle.ForeColor = [System.Drawing.Color]::FromArgb(240, 240, 240)
$ritCalTitle.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 12, [System.Drawing.FontStyle]::Bold)
$ritCalTitle.Location = New-Object System.Drawing.Point 30, 20
$script:ritCalib.Controls.Add($ritCalTitle)
$script:ritCalStart = $null; $script:ritCalRect = $null
$script:ritCalib.Add_MouseDown({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:ritCalStart = New-Object System.Drawing.Point ($e.X + $script:ritCalib.Left), ($e.Y + $script:ritCalib.Top)
        $script:ritCalRect = New-Object System.Drawing.Rectangle $script:ritCalStart.X, $script:ritCalStart.Y, 1, 1
    }
})
$script:ritCalib.Add_MouseMove({
    param($sender, $e)
    if (-not $script:ritCalStart) { return }
    $px = $e.X + $script:ritCalib.Left; $py = $e.Y + $script:ritCalib.Top
    $x = [Math]::Min($script:ritCalStart.X, $px); $y = [Math]::Min($script:ritCalStart.Y, $py)
    $w = [Math]::Abs($px - $script:ritCalStart.X); $h = [Math]::Abs($py - $script:ritCalStart.Y)
    $script:ritCalRect = New-Object System.Drawing.Rectangle $x, $y, $w, $h
    $script:ritCalib.Invalidate()
})
$script:ritCalib.Add_Paint({
    param($sender, $e)
    if ($script:ritCalRect) {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 90, 200, 255)), 2
        $e.Graphics.DrawRectangle($pen, ($script:ritCalRect.X - $script:ritCalib.Left), ($script:ritCalRect.Y - $script:ritCalib.Top), $script:ritCalRect.Width, $script:ritCalRect.Height)
    }
})
$script:ritCalib.Add_MouseUp({
    param($sender, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left -or -not $script:ritCalRect) { return }
    if ($script:ritCalRect.Width -lt 40 -or $script:ritCalRect.Height -lt 40) { $script:ritCalStart = $null; return }
    $script:ritCalib.Hide()
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "祭坛格子"
    $dlg.ClientSize = New-Object System.Drawing.Size(250, 140)
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.TopMost = $true; $dlg.StartPosition = "CenterScreen"
    $lbl1 = New-Object System.Windows.Forms.Label; $lbl1.Text = "列数"; $lbl1.SetBounds(16, 20, 60, 20); $dlg.Controls.Add($lbl1)
    $numC = New-Object System.Windows.Forms.NumericUpDown; $numC.SetBounds(90, 18, 60, 24); $numC.Minimum = 1; $numC.Maximum = 12; $numC.Value = [decimal]$script:ritCols; $dlg.Controls.Add($numC)
    $lbl2 = New-Object System.Windows.Forms.Label; $lbl2.Text = "行数"; $lbl2.SetBounds(16, 54, 60, 20); $dlg.Controls.Add($lbl2)
    $numR = New-Object System.Windows.Forms.NumericUpDown; $numR.SetBounds(90, 52, 60, 24); $numR.Minimum = 1; $numR.Maximum = 12; $numR.Value = [decimal]$script:ritRows; $dlg.Controls.Add($numR)
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "确定"; $ok.SetBounds(70, 96, 80, 26); $ok.DialogResult = "OK"; $dlg.Controls.Add($ok)
    $dlg.AcceptButton = $ok
    if ($dlg.ShowDialog() -eq "OK") {
        $script:ritRect = $script:ritCalRect
        $script:ritCols = [int]$numC.Value
        $script:ritRows = [int]$numR.Value
        $script:ritResults = @(); $script:ritGroups = @()
        Hide-RitualOverlay
        Save-ToolkitSettings
        $script:ritPosInfo.Text = "祭坛区域已识别"
        Set-RitStatus "已标定。打开祭坛奖励窗口，按 F7 扫描。" $C_UP
    }
    $script:ritCalStart = $null
    $script:ritCalRect = $null
    $script:ritCalib.Invalidate()
})

# ---------- expedition overlay ----------
$script:expOverlay = New-Object System.Windows.Forms.Form
$script:expOverlay.Text = "ExpOverlay"
$script:expOverlay.FormBorderStyle = "None"
$script:expOverlay.StartPosition = "Manual"
$script:expOverlay.ShowInTaskbar = $false
$script:expOverlay.TopMost = $true
$script:expOverlay.BackColor = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:expOverlay.TransparencyKey = [System.Drawing.Color]::FromArgb(1, 1, 2)
$script:expOverlay.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$script:expOverlay.Visible = $false
$script:expOverlay.Add_Load({
    $ex = [RW.U]::GetWindowLong($script:expOverlay.Handle, -20)
    [void][RW.U]::SetWindowLong($script:expOverlay.Handle, -20, ($ex -bor 0x20 -bor 0x08000000 -bor 0x80))
})
$script:expOverlay.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = "AntiAlias"
    $g.TextRenderingHint = "AntiAliasGridFit"
    $rect = $script:expRect
    if (-not $rect -or $rect.Width -le 0) { return }
    $panelW = [int]$rect.Width
    $dimBrush = $shadow = $plateBrush = $f = $sf = $brush = $null
    try {
        $dimBrush = [Drawing.SolidBrush]::new($C_DIM)
        $shadow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(230, 0, 0, 0))
        $plateBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(165, 0, 0, 0))
        $f = New-Object System.Drawing.Font("Consolas", 15, [System.Drawing.FontStyle]::Bold)
        $sf = [Drawing.Font]::new("Consolas", 8.5)
        $brush = [Drawing.SolidBrush]::new($C_FG)
        foreach ($it in $script:expItems) {
            $txt = [string]$it.Text
            $size = $g.MeasureString($txt, $f)
            $ty = [int]($it.Y - $size.Height / 2.0)
            if ($ty -lt 0) { $ty = 0 }
            $tx = $panelW + 10
            $g.FillRectangle($plateBrush, [int]($tx - 4), [int]($ty - 2), [int]($size.Width + 8), [int]($size.Height + 4))
            $g.DrawString($txt, $f, $shadow, ($tx + 1.5), ($ty + 1.5))
            $brush.Color = $it.Color
            $g.DrawString($txt, $f, $brush, $tx, $ty)
            if ($it.Sub) {
                $sy = [int]($ty + $size.Height - 4)
                $g.DrawString($it.Sub, $sf, $shadow, ($tx + 1), ($sy + 1))
                $g.DrawString($it.Sub, $sf, $dimBrush, $tx, $sy)
            }
        }
    } finally {
        foreach ($resource in @($dimBrush, $shadow, $plateBrush, $f, $sf, $brush)) {
            if ($null -ne $resource) { $resource.Dispose() }
        }
    }
})

# ---------- expedition calibration ----------
$script:expCalib = New-Object System.Windows.Forms.Form
$script:expCalib.FormBorderStyle = "None"
$script:expCalib.StartPosition = "Manual"
$script:expCalib.WindowState = "Maximized"
$script:expCalib.TopMost = $true
$script:expCalib.Opacity = 0.35
$script:expCalib.BackColor = [System.Drawing.Color]::Black
$script:expCalib.ShowInTaskbar = $false
$script:expCalib.Cursor = [System.Windows.Forms.Cursors]::Cross
$expCalTitle = New-Object System.Windows.Forms.Label
$expCalTitle.Text = "拖拽框选整个 Runeshape / Expedition 列表面板（包含左侧图标和右侧文字），松开鼠标保存"
$expCalTitle.AutoSize = $true
$expCalTitle.BackColor = [System.Drawing.Color]::FromArgb(20, 20, 20)
$expCalTitle.ForeColor = [System.Drawing.Color]::FromArgb(240, 240, 240)
$expCalTitle.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 12, [System.Drawing.FontStyle]::Bold)
$expCalTitle.Location = New-Object System.Drawing.Point 30, 20
$script:expCalib.Controls.Add($expCalTitle)
$script:expCalStart = $null; $script:expCalRect = $null
$script:expCalib.Add_MouseDown({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:expCalStart = New-Object System.Drawing.Point ($e.X + $script:expCalib.Left), ($e.Y + $script:expCalib.Top)
        $script:expCalRect = New-Object System.Drawing.Rectangle $script:expCalStart.X, $script:expCalStart.Y, 1, 1
    }
})
$script:expCalib.Add_MouseMove({
    param($sender, $e)
    if (-not $script:expCalStart) { return }
    $px = $e.X + $script:expCalib.Left; $py = $e.Y + $script:expCalib.Top
    $x = [Math]::Min($script:expCalStart.X, $px); $y = [Math]::Min($script:expCalStart.Y, $py)
    $w = [Math]::Abs($px - $script:expCalStart.X); $h = [Math]::Abs($py - $script:expCalStart.Y)
    $script:expCalRect = New-Object System.Drawing.Rectangle $x, $y, $w, $h
    $script:expCalib.Invalidate()
})
$script:expCalib.Add_Paint({
    param($sender, $e)
    if ($script:expCalRect) {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 90, 200, 255)), 2
        $e.Graphics.DrawRectangle($pen, ($script:expCalRect.X - $script:expCalib.Left), ($script:expCalRect.Y - $script:expCalib.Top), $script:expCalRect.Width, $script:expCalRect.Height)
    }
})
$script:expCalib.Add_MouseUp({
    param($sender, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left -or -not $script:expCalRect) { return }
    if ($script:expCalRect.Width -lt 60 -or $script:expCalRect.Height -lt 60) { $script:expCalStart = $null; $script:expCalRect = $null; $script:expCalib.Invalidate(); return }
    Cancel-OcrWork Expedition
    $script:expRect = $script:expCalRect
    $script:expItems = @(); $script:expLastSig = ""
    $script:expCalib.Hide()
    Hide-ExpeditionOverlay
    Save-ToolkitSettings
    $script:expPosInfo.Text = "远征区域已标定"
    Set-ExpStatus "已标定。打开远征列表面板，按 F7 开始扫描（会自动刷新）。" $C_UP
    $script:expCalStart = $null
    $script:expCalRect = $null
    $script:expCalib.Invalidate()
})

# apply the unified dark theme to every control built above
try { Set-PoeUiTheme $script:form } catch { }

# ---------- events ----------
$script:btnArm.Add_Click({ Toggle-AutoPotArm })
$script:btnApSave.Add_Click({ Apply-AutoPotUi; Set-ApStatus "配置已保存。" $C_DIM })
$script:btnApDebug.Add_Click({ Show-ApDebug })
$script:numLifeTh.Add_ValueChanged({ Apply-AutoPotUi })
$script:numManaTh.Add_ValueChanged({ Apply-AutoPotUi })
$script:numInterval.Add_ValueChanged({ Apply-AutoPotUi })
$script:numPress.Add_ValueChanged({ Apply-AutoPotUi })
$script:chkLife.Add_CheckedChanged({ Apply-AutoPotUi })
$script:chkMana.Add_CheckedChanged({ Apply-AutoPotUi })
$script:txtLifeKey.Add_TextChanged({ Apply-AutoPotUi })
$script:txtManaKey.Add_TextChanged({ Apply-AutoPotUi })
$script:tabs.Add_SelectedIndexChanged({
    if ($script:uiReady) {
        try { Save-ToolkitSettings } catch { }
        try {
            $selTxt = ''
            if ($script:tabs.SelectedTab) { $selTxt = [string]$script:tabs.SelectedTab.Text }
            if ($selTxt -ne '石板查价' -and ($script:tblScanning -or @($script:tblResults).Count -gt 0 -or ($script:tblOverlay -and $script:tblOverlay.Visible))) {
                Clear-Tablet
            }
            if ($selTxt -ne '界石查价' -and ($script:wayScanning -or @($script:wayResults).Count -gt 0 -or ($script:wayOverlay -and $script:wayOverlay.Visible))) {
                if ($script:wayScanning) { $script:wayCancel=$true }
                Hide-WaystoneOverlay
            }
        } catch { Write-KitLog ('tab switch clear error: ' + $_.Exception.Message) 'tabclear' 10 }
    }
})
$script:btnAdmin.Add_Click({
    try {
        if ($script:tkitPath -match '\.exe$') {
            Start-Process -FilePath $script:tkitPath -Verb RunAs | Out-Null
        } else {
            Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -File `"$($script:tkitPath)`"" | Out-Null
        }
        $script:form.Close()
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show("无法以管理员身份重启：" + $_.Exception.Message, "PoE2 Toolkit")
    }
})

$script:ecoRefreshBtn.Add_Click({ Refresh-EcoData })
$script:ecoFilterBox.Add_TextChanged({ $script:ecoFilter = $script:ecoFilterBox.Text; Save-ToolkitSettings; Fill-EcoList })
$script:ecoPriceBox.Add_SelectedIndexChanged({
    $script:ecoPriceMode = switch ($script:ecoPriceBox.SelectedIndex) { 0 { "Chaos" } 1 { "Exalted" } default { "Divine" } }
    Save-ToolkitSettings
    Fill-EcoList
})
$script:ecoCatBtn.Add_Click({ $script:ecoCatMenu.Show($script:ecoCatBtn, 0, $script:ecoCatBtn.Height) })
$script:ecoGrid.Add_ColumnHeaderMouseClick({
    param($sender, $e)
    $colName = $script:ecoGrid.Columns[$e.ColumnIndex].Name
    $field = switch ($colName) { "name" { "Name" } "chg" { "Change" } "price" { "Price" } default { return } }
    if ($script:ecoSortField -eq $field) { $script:ecoSortAsc = -not $script:ecoSortAsc }
    else { $script:ecoSortField = $field; $script:ecoSortAsc = ($field -eq "Name") }
    Save-ToolkitSettings
    Fill-EcoList
})

$script:ritMode.Add_SelectedIndexChanged({
    $script:ritPriceMode = if ($script:ritMode.SelectedIndex -eq 1) { "Divine" } else { "Chaos" }
    Save-ToolkitSettings
    if ($script:ritOverlay.Visible) { $script:ritOverlay.Invalidate() }
})
$script:expMode.Add_SelectedIndexChanged({
    $script:expPriceMode = if ($script:expMode.SelectedIndex -eq 1) { "Divine" } else { "Chaos" }
    Save-ToolkitSettings
    if ($script:expOverlay.Visible) { $script:expOverlay.Invalidate() }
})

$script:btnRitCal.Add_Click({ Start-RitualCalibration })
$script:btnRitScan.Add_Click({ Scan-Ritual })
$script:btnRitClear.Add_Click({ Clear-Ritual })
$script:btnRitReload.Add_Click({ Load-OverlayPrices $true })

$script:btnExpCal.Add_Click({ Start-ExpeditionCalibration })
$script:btnExpScan.Add_Click({ Start-ExpeditionAuto })
$script:btnExpClear.Add_Click({ Clear-Expedition })
$script:btnExpReload.Add_Click({ Load-OverlayPrices $true })
$script:chkExpAuto.Add_CheckedChanged({
    $script:expAuto = [bool]$script:chkExpAuto.Checked
    if (!$script:expAuto) { Cancel-OcrWork Expedition }
    Save-ToolkitSettings
    if ($script:expAuto) { Invoke-ExpeditionScan $false }
})
$script:chkRitEnabled.Add_CheckedChanged({
    $script:ritEnabled = [bool]$script:chkRitEnabled.Checked
    Save-ToolkitSettings
    if (-not $script:ritEnabled) {
        $script:ritCancel = $true
        if ($script:ritJob) { $script:ritJob.Cancelled=$true }
        $script:ritAltarOpen = $false; $script:ritEmptyRetries = 0; $script:ritHoverScan = $false; $script:ritClosedStreak = 0
        Hide-RitualOverlay
        $script:ritResults = @(); $script:ritGroups = @(); $script:ritSig = $null; $script:ritLastSig = $null
        if (-not $script:ritScanning) { Set-RitStatus "祭坛价格检查已关闭" $C_DIM }
    } else {
        Set-RitStatus "已启用祭坛价格检查：打开或重随后自动扫描" $C_DIM
    }
})
$script:chkExpEnabled.Add_CheckedChanged({
    $script:expEnabled = [bool]$script:chkExpEnabled.Checked
    Save-ToolkitSettings
    if (-not $script:expEnabled) {
        $script:expCancel = $true
        Cancel-OcrWork Expedition
        $script:expItems = @(); $script:expLastSig = ""
        Hide-ExpeditionOverlay
        if (-not $script:expScanning) { Set-ExpStatus "远征价格检查已关闭（自动刷新不会运行）" $C_DIM }
    } else {
        Set-ExpStatus "已启用远征价格检查" $C_DIM
    }
})

$script:btnArmyScan.Add_Click({ if ($script:armyScanning -or $script:armyFilling) { $script:armyCancel = $true } else { Scan-Army } })
$script:btnArmyFill.Add_Click({ Invoke-ArmyFill })
$script:btnArmyClear.Add_Click({ Clear-Army })

$script:chkStashAuto.Add_CheckedChanged({
    $script:stashAuto = [bool]$script:chkStashAuto.Checked
    if (!$script:stashAuto) { Cancel-OcrWork Stash }
    Save-ToolkitSettings
    if ($script:stashAuto) { Set-StashStatus "自动扫描已开启：打开仓库即自动扫描当前页签" $C_DIM }
    else { Set-StashStatus "自动扫描已关闭（可按 F7 手动扫描）" $C_DIM }
})
$script:btnStashScan.Add_Click({ Update-StashScan $false })
$script:btnStashReload.Add_Click({
    Load-OverlayPrices $true
})
$script:btnStashIdentify.Add_Click({ Invoke-StashIdentify })

$script:btnTblScan.Add_Click({ if ($script:tblScanning) { $script:tblCancel = $true } elseif ($script:wayScanning) { $script:wayCancel = $true } else { Invoke-TabletScan $false } })
$script:btnTblClear.Add_Click({ Clear-Tablet })
$script:btnWayScan.Add_Click({ if ($script:wayScanning) { $script:wayCancel = $true } elseif ($script:tblScanning) { $script:tblCancel = $true } else { Invoke-WaystoneScan $false } })
$script:btnWayClear.Add_Click({ Clear-Waystone })
$script:btnTblLoginClear.Add_Click({
    try {
        Clear-TradeLoginSession
        Update-TabletLoginUi
        Set-LoginFeedback '已清除登录。' $C_DIM
    } catch { }
})
$script:btnTblOpenLogin.Add_Click({ Start-TradeLogin })
$script:btnSetSave.Add_Click({
    try {
        Save-ToolkitSettings
        try { $script:setSaveStatus.Text = ('设置已保存：' + (Get-Date -Format 'HH:mm:ss')); $script:setSaveStatus.ForeColor = $C_UP } catch { }
    } catch {
        try { $script:setSaveStatus.Text = ('保存失败：' + $_.Exception.Message); $script:setSaveStatus.ForeColor = $C_DOWN } catch { }
    }
})
$script:btnTblExport.Add_Click({
    try {
        $sf = New-Object System.Windows.Forms.SaveFileDialog
        $sf.Title = '导出调试日志'
        $sf.Filter = '文本日志 (*.txt)|*.txt|所有文件 (*.*)|*.*'
        $sf.FileName = 'poe2-toolkit-debug-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt'
        try { $sf.InitialDirectory = [Environment]::GetFolderPath('MyDocuments') } catch { }
        if ($sf.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            Export-ToolkitDebugLog $sf.FileName
            try { $script:setExportStatus.Text = ('已导出：' + $sf.FileName); $script:setExportStatus.ForeColor = $C_UP } catch { }
            [void][System.Windows.Forms.MessageBox]::Show('调试日志已导出：' + "`r`n" + $sf.FileName, 'PoE2 Toolkit', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        }
    } catch {
        try { $script:setExportStatus.Text = ('导出失败：' + $_.Exception.Message); $script:setExportStatus.ForeColor = $C_DOWN } catch { }
        [void][System.Windows.Forms.MessageBox]::Show('导出调试日志失败：' + "`r`n" + $_.Exception.Message, 'PoE2 Toolkit', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
})
$script:tblMode.Add_SelectedIndexChanged({
    $script:tblPriceMode = if ($script:tblMode.SelectedIndex -eq 1) { "Divine" } else { "Chaos" }
    Save-ToolkitSettings
    Update-TabletInfoText
    try { if ($script:tblOverlay -and $script:tblOverlay.Visible) { $script:tblOverlay.Invalidate() } } catch { }
})
$script:wayMode.Add_SelectedIndexChanged({
    $script:wayPriceMode = if ($script:wayMode.SelectedIndex -eq 1) { "Divine" } else { "Chaos" }
    Save-ToolkitSettings
    Update-WaystoneInfoText
    try { if ($script:wayOverlay -and $script:wayOverlay.Visible) { $script:wayOverlay.Invalidate() } } catch { }
})
$script:tblRange.Add_SelectedIndexChanged({
    $script:tblOnlyRare = ($script:tblRange.SelectedIndex -eq 0)
    Save-ToolkitSettings
})
$script:wayRange.Add_SelectedIndexChanged({
    $script:wayOnlyRare = ($script:wayRange.SelectedIndex -eq 0)
    Save-ToolkitSettings
})

# ---------- timers ----------
$script:hkTimer = New-Object System.Windows.Forms.Timer
$script:hkTimer.Interval = 70
$script:hkTimer.Add_Tick({
    if ($script:inTooltipRead) {return}
    try {
        $tabIdx = $script:tabs.SelectedIndex
        foreach ($kv in @(
            @{ Name = "F5"; Vk = 0x74 },
            @{ Name = "F7"; Vk = 0x76 },
            @{ Name = "F8"; Vk = 0x77 },
            @{ Name = "F9"; Vk = 0x78 },
            @{ Name = "F10"; Vk = 0x79 }
        )) {
            $raw = [RW.U]::GetAsyncKeyState($kv.Vk)
            $kbd = [TK.Kb]::Down($kv.Vk)
            $down = (($raw -band 0x8000) -ne 0) -or $kbd
            $was = $script:prevKeys[$kv.Name]
            if ($down -and -not $was) {
                switch ($kv.Name) {
                    "F5" { Refresh-EcoData }
                    "F7" {
                        if (Invoke-WellHotkey) { break }
                        elseif ($script:tabs.SelectedTab -eq $pageTablet) {
                            if ($script:tblScanning) { $script:tblCancel = $true }
                            elseif ($script:wayScanning) { $script:wayCancel = $true }
                            else { Invoke-TabletScan $false }
                        }
                        elseif ($script:tabs.SelectedTab -eq $pageWay) {
                            if ($script:wayScanning) { $script:wayCancel = $true }
                            elseif ($script:tblScanning) { $script:tblCancel = $true }
                            else { Invoke-WaystoneScan $false }
                        }
                        elseif ($tabIdx -eq 5) { Update-StashScan $false }
                        else {
                        # smart dispatch: detect the panel on screen first (FAVOURS altar / Runeshape expedition), then fall back to the current tab
                        $sk = "other"
                        try { $g7 = Get-GameWindow; if ($g7 -ne [IntPtr]::Zero) { $sk = Get-Poe2ScreenKind $g7 } } catch { $sk = "other" }
                        if ($sk -eq "ritual") {
                            if ($tabIdx -ne 2) { try { $script:tabs.SelectedIndex = 2 } catch { } }
                            if ($script:ritScanning) { $script:ritCancel = $true }
                            else { Scan-Ritual }
                        }
                        elseif ($sk -eq "expedition") {
                            if ($tabIdx -ne 3) { try { $script:tabs.SelectedIndex = 3 } catch { } }
                            if ($script:expAuto -or $script:expScanning) { Stop-ExpeditionAuto }
                            else { Start-ExpeditionAuto }
                        }
                        elseif ($tabIdx -eq 0) { Show-ApDebug }
                        elseif ($tabIdx -eq 2) {
                            if ($script:ritScanning) { $script:ritCancel = $true }
                            else { Scan-Ritual }
                        }
                        elseif ($tabIdx -eq 3) {
                            if ($script:expAuto -or $script:expScanning) { Stop-ExpeditionAuto }
                            else { Start-ExpeditionAuto }
                        }
                        elseif ($tabIdx -eq 4) {
                            if ($script:armyScanning -or $script:armyFilling) { $script:armyCancel = $true }
                            else { Scan-Army }
                        }
                        }
                    }
                    "F8" {
                        if ($tabIdx -eq 0) { Toggle-AutoPotArm }
                        elseif ($tabIdx -eq 2) { Start-RitualCalibration }
                        elseif ($tabIdx -eq 3) { Start-ExpeditionCalibration }
                        elseif ($tabIdx -eq 4) { Invoke-ArmyFill }
                        elseif ($tabIdx -eq 5) { Invoke-StashIdentify }
                    }
                    "F9" {
                        if ($script:wellOverlay.Visible) { Clear-Well }
                        elseif ($tabIdx -eq 2) { Clear-Ritual }
                        elseif ($tabIdx -eq 3) { Clear-Expedition }
                        elseif ($tabIdx -eq 4) { Clear-Army }
                        elseif ($script:tabs.SelectedTab -eq $pageWell) { Clear-Well }
                        elseif ($script:tabs.SelectedTab -eq $pageTablet) { Clear-Tablet }
                        elseif ($script:tabs.SelectedTab -eq $pageWay) { Clear-Waystone }
                    }
                    "F10" {
                        if ($tabIdx -eq 1) { Refresh-EcoData }
                        elseif ($tabIdx -eq 2 -or $tabIdx -eq 3) { Load-OverlayPrices $true }
                        elseif ($tabIdx -eq 5) { Load-OverlayPrices $true }
                        elseif ($script:tabs.SelectedTab -eq $pageTablet) { Load-OverlayPrices $true }
                        elseif ($script:tabs.SelectedTab -eq $pageWay) { Load-OverlayPrices $true }
                    }
                }
            }
            $script:prevKeys[$kv.Name] = $down
        }
    } catch { }
})

$script:apTimer = New-Object System.Windows.Forms.Timer
$script:apTimer.Interval = 100
$script:apTimer.Add_Tick({ try { Update-AutoPotTick } catch { Write-KitLog ("Update-AutoPotTick: " + $_.Exception.Message + " line " + $_.InvocationInfo.ScriptLineNumber) "Update-AutoPotTick" 30 } })

$script:watchTimer = New-Object System.Windows.Forms.Timer
$script:nextHealthLog = [datetime]::UtcNow
$script:watchTimer.Interval = 800
$script:watchTimer.Add_Tick({
    try {
        if ([datetime]::UtcNow -ge $script:nextHealthLog) {
            $script:nextHealthLog = [datetime]::UtcNow.AddMinutes(10)
            $proc=[Diagnostics.Process]::GetCurrentProcess()
            try { Write-KitLog "Health: privateMB=$([int]($proc.PrivateMemorySize64/1MB)) managedMB=$([int]([GC]::GetTotalMemory($false)/1MB)) handles=$($proc.HandleCount) uptimeMin=$([int]((Get-Date)-$proc.StartTime).TotalMinutes)" }
            finally { $proc.Dispose() }
        }
        Update-RitualWatch -Scheduled
    }
    catch { Write-KitLog ("Update-RitualWatch: " + $_.Exception.Message + " line " + $_.InvocationInfo.ScriptLineNumber) "Update-RitualWatch" 30 }
    finally {
        $script:watchTimer.Interval = if ($script:ritEnabled -and $script:ritAltarOpen -and $script:ritClosedStreak -lt 3) {
            if ($script:ritConfirmPending) { 80 } else { 160 }
        } else { 800 }
    }
})

$script:expAutoTimer = New-Object System.Windows.Forms.Timer
$script:expAutoTimer.Interval = 1200
$script:expAutoTimer.Add_Tick({
    try { if ($script:expEnabled -and $script:expAuto -and -not $script:expScanning -and -not $Demo) { Invoke-ExpeditionScan $true } } catch { Write-KitLog ("Invoke-ExpeditionScan: " + $_.Exception.Message + " line " + $_.InvocationInfo.ScriptLineNumber) "Invoke-ExpeditionScan" 30 }
})

$script:ecoIconTimer = New-Object System.Windows.Forms.Timer
$script:ecoIconTimer.Interval = 30
$script:ecoIconTimer.Add_Tick({
    if ($script:priceJobs.ContainsKey('Icon')) { return }
    if (!$script:ecoIconQueue.Count) { $script:ecoIconTimer.Stop(); return }
    $item = $script:ecoIconQueue.Dequeue()
    if ($item.Gen -ne $script:ecoFillGen -or $item.Index -ge $script:ecoGrid.Rows.Count) { return }
    Start-PriceWork Icon $script:iconWorker @{
        Url=$item.Url; Gen=$item.Gen; Index=$item.Index
        Directory=$script:ecoIconDir; Loader=${function:Get-EcoIconBitmap}.ToString()
    }
})

$script:ecoRefreshTimer = New-Object System.Windows.Forms.Timer
$script:ecoRefreshTimer.Interval = [Math]::Max(30, $script:ecoRefreshSeconds) * 1000
$script:ecoRefreshTimer.Add_Tick({ try { Refresh-EcoData } catch { Write-KitLog ("Refresh-EcoData: " + $_.Exception.Message + " line " + $_.InvocationInfo.ScriptLineNumber) "Refresh-EcoData" 30 } })

$script:tblTimer = New-Object System.Windows.Forms.Timer
$script:tblTimer.Interval = 700
$script:tblTimer.Add_Tick({
    try {
        if ($Demo) { return }
        if ($script:tblScanning -or -not $script:tblResults -or $script:tblResults.Count -eq 0) { return }
        Import-Trade2Prices
        Update-TabletInfoText
        if ($script:tblOverlay -and $script:tblOverlay.Visible) {
            # auto-clear once the stash Tablets page is no longer on screen (checked every 1.4s)
            $script:tblTickN++
            if (($script:tblTickN % 2) -eq 0) {
                $g = Get-GameWindow
                if ($g -ne [IntPtr]::Zero) {
                    $shot = Get-GameWindowShot $g
                    if ($shot) {
                        try {
                            if (-not (Test-TabletScreen $shot.Bmp).Ok) {
                                Clear-Tablet
                                Set-TblStatus '检测到切换页签，已自动清除价格显示' $C_DIM
                            }
                        }
                        finally { try { $shot.Bmp.Dispose() } catch { } }
                    }
                }
            }
        }
    } catch { Write-KitLog ('tblTimer error: ' + $_.Exception.Message) 'tbl-timer' 60 }
})

$script:wayTimer = New-Object System.Windows.Forms.Timer
$script:wayTimer.Interval = 700
$script:wayTimer.Add_Tick({
    try {
        if ($Demo) { return }
        if ($script:wayScanning -or -not $script:wayResults -or $script:wayResults.Count -eq 0) { return }
        if ($script:tabs.SelectedIndex -ne 7 -or !$script:wayOverlay) {return}
        Import-Trade2Prices
        Update-WaystoneInfoText
        $script:wayTickN++
        if ($script:wayTickN % 2) {return}
        $g=Get-GameWindow
        if ($g -eq [IntPtr]::Zero) { Hide-WaystoneOverlay; return }
        $shot=Get-GameWindowShot $g
        if (!$shot) {return}
        try {
            $action=Get-WaystoneVisibility $shot.Bmp
            if ($action -eq 'hide') { Hide-WaystoneOverlay }
            elseif ($action -eq 'show' -and !$script:wayOverlay.Visible) {
                $script:wayWinRect=@{Left=$shot.Rect.Left;Top=$shot.Rect.Top;Width=$shot.Bmp.Width;Height=$shot.Bmp.Height}
                $script:wayOverlayGeo=Get-WaystoneShotGeometry $shot.Bmp
                Show-WaystoneOverlay
            }
        } finally { $shot.Bmp.Dispose() }
    } catch { Write-KitLog ('wayTimer error: ' + $_.Exception.Message) 'way-timer' 60 }
})

$script:tradeWatchTimer = New-Object System.Windows.Forms.Timer
$script:tradeWatchTimer.Interval = 3000
$script:tradeWatchTimer.Add_Tick({
    try {
        if ($Demo) { return }
        Import-Trade2Prices
        Import-Trade2Queue
        Ensure-Trade2Worker
    } catch { Write-KitLog ('tradeWatch error: ' + $_.Exception.Message) 'tradewatch' 60 }
})

# ---------- self test ----------
if ($SelfTest) {
    $img = Join-Path $root "_t\rune_example_repo.png"
    if (-not (Test-Path -LiteralPath $img)) { Write-Host "missing $img"; exit 1 }
    if (-not (Initialize-Poe2Ocr)) { Write-Host "OCR unavailable"; exit 1 }
    try {
        $json = Get-Content -LiteralPath $DbFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:chaosPerDiv = [double]$json.ChaosPerDiv
        $map = @{}
        foreach ($it in $json.Items) { $map[([string]$it.Name).Trim().ToLowerInvariant()] = $it }
        $script:db = $map
        $script:nameIndex = Build-Poe2NameIndex $script:db
    } catch { Write-Host "db load failed: $($_.Exception.Message)"; exit 1 }
    $bmp = New-Object System.Drawing.Bitmap $img
    try {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $lines = Get-Poe2OcrLines $bmp 0 0 2.0
        $rows = @(Parse-Poe2ListRows $lines $script:nameIndex)
        $sw.Stop()
        Write-Host ("ocr {0}ms lines={1} rows={2}" -f $sw.ElapsedMilliseconds, $lines.Count, $rows.Count)
        foreach ($r in $rows) {
            $k = Find-Poe2NameMatch $script:nameIndex $r.Item 0.85
            $pr = if ($k) { $script:db[$k] } else { $null }
            $tot = if ($pr) { [double]$pr.Chaos * $r.Count } else { $null }
            Write-Host ("  x{0} {1} -> {2} total_chaos={3}" -f $r.Count, $r.Item, $k, $tot)
        }
    } finally { $bmp.Dispose() }
    exit 0
}

# ---------- boot ----------
$form.Add_FormClosing({ Stop-OcrWork; Stop-PriceWork; Clear-Well; $script:wellOverlay.Dispose(); Stop-ZhOcr
    try { Save-ToolkitSettings } catch { }
    try { Hide-StashValueOverlay } catch { }
    try { Close-AutoPotGame } catch { }
    try { Stop-TradeLoginBrowser } catch { }
    foreach ($t in @($script:apTimer, $script:hkTimer, $script:watchTimer, $script:expAutoTimer, $script:ecoRefreshTimer, $script:ecoIconTimer, $script:tblTimer, $script:wayTimer, $script:tradeWatchTimer, $script:tblLoginTimer)) { try { $t.Stop() } catch { } }
})

$script:formPosLeft = $null; $script:formPosTop = $null
$placed = $false
if ($s -and $null -ne $s.Left -and $null -ne $s.Top) {
    $sl = [int]$s.Left; $st = [int]$s.Top
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    if ($sl -gt -10000 -and $st -gt -10000 -and $sl -lt ($vs.Right - 80) -and $st -lt ($vs.Bottom - 60) -and ($sl + $script:form.Width) -gt ($vs.Left + 80) -and ($st + 40) -gt $vs.Top) {
        $script:form.Left = $sl; $script:form.Top = $st; $placed = $true
    }
}
if (-not $placed) {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $script:form.Left = [int]($wa.Right - $script:form.Width - 20)
    $script:form.Top = [int]($wa.Top + 40)
}
Fit-ToolkitWindow ([Windows.Forms.Screen]::FromControl($script:form).WorkingArea)
$script:form.Add_ResizeEnd({Fit-ToolkitWindow ([Windows.Forms.Screen]::FromControl($script:form).WorkingArea)})
$script:formPosLeft = [int]$script:form.Left; $script:formPosTop = [int]$script:form.Top
$script:form.Add_LocationChanged({
    try {
        $l = [int]$script:form.Left; $t = [int]$script:form.Top
        if ($script:form.Visible -and $l -gt -10000 -and $t -gt -10000) { $script:formPosLeft = $l; $script:formPosTop = $t }
    } catch { }
})
if ($PSBoundParameters.ContainsKey('Tab')) {
    $ti = [Math]::Min([Math]::Max(0, [int]$Tab), $script:tabs.TabPages.Count - 1)
    $script:tabs.SelectedIndex = $ti
} elseif ($s -and $null -ne $s.Tab) {
    # Keep the saved Settings ID stable across releases with hidden tabs.
    $ti = [int]$s.Tab
    if ($ti -eq 9) { $ti=$script:tabs.TabPages.IndexOf($pageWell) }
    elseif ($ti -eq 8 -or ($script:stashTradePaused -and $ti -in 6,7)) { $ti=$script:tabs.TabPages.IndexOf($pageSettings) }
    if ($ti -ge 0 -and $ti -lt $script:tabs.TabPages.Count) { $script:tabs.SelectedIndex = $ti }
}
$script:uiReady = $true

if ($Demo) {
    $script:ritRect = New-Object System.Drawing.Rectangle 340, 200, 770, 700
    $script:ritCols = 11; $script:ritRows = 10
    $names = @("Divine Orb", "Exalted Orb", "Chaos Orb", "Mirror of Kalandra", "Hinekora's Lock", "Runeseeker's Call", "Unknown Thing", "Fracturing Orb", "Perfect Jeweller's Orb", "Orb of Annulment", "Vaal Orb", "Cryptic Key")
    $script:ritResults = @()
    for ($i = 0; $i -lt 12; $i++) {
        $nm = $names[$i % $names.Count]
        $script:ritResults += [pscustomobject]@{ Name = $nm; Price = (Get-Price $nm) }
    }
    $script:expRect = New-Object System.Drawing.Rectangle 340, 200, 574, 420
    $enames = @("Rune of Vital Flame", "Ancient Rune of Dueling", "Ancient Rune of Retaliation", "Ancient Rune of Animosity", "Ancient Rune of the Horde", "Artificer's Orb", "Ward Rune", "Mind Rune")
    $ecounts = @(1, 1, 1, 1, 1, 2, 1, 1)
    $items = @()
    for ($i = 0; $i -lt $enames.Count; $i++) {
        $k = $enames[$i].ToLowerInvariant()
        $pr = if ($script:db.ContainsKey($k)) { $script:db[$k] } else { $null }
        $y = 130 + $i * 47
        if ($pr) {
            $tc = [double]$pr.Chaos * $ecounts[$i]; $td = $tc / $script:chaosPerDiv
            $txt = Format-OverlayPrice ([pscustomobject]@{ Chaos = $tc; Divine = $td }) $script:expPriceMode
            $col = if ($td -ge 1.0) { $C_UP } elseif ($td -ge 0.1) { $C_WARN } else { [System.Drawing.Color]::FromArgb(200, 200, 205) }
            $items += [pscustomobject]@{ Y = $y; Text = $txt; Color = $col; Sub = $null }
        } else {
            $items += [pscustomobject]@{ Y = $y; Text = "?"; Color = $C_DOWN; Sub = $enames[$i] }
        }
    }
    $script:expItems = $items
}

$form.Add_Shown({
        try { Import-Trade2Prices; Import-Trade2Queue } catch { }
    try { [void][TK.Kb]::Install() } catch { }
    try { $script:tabs.Refresh() } catch { }
    try { Load-OverlayPrices $false } catch { }
    $script:apTimer.Start()
    $script:hkTimer.Start()
    $script:watchTimer.Start()
    $script:expAutoTimer.Start()
    if (!$script:stashTradePaused) {
        $script:tblTimer.Start()
        $script:wayTimer.Start()
    }
    $script:tradeWatchTimer.Start()
    $script:ecoRefreshTimer.Start()
    [void]$script:form.BeginInvoke([Action]{ try { Refresh-EcoData } catch { Write-KitLog ("Refresh-EcoData: " + $_.Exception.Message + " line " + $_.InvocationInfo.ScriptLineNumber) "Refresh-EcoData" 30 } })
    if ($ScanTablets -and !$Demo -and !$script:stashTradePaused) {
        [void]$script:form.BeginInvoke([Action]{
            $script:tabs.SelectedIndex = 6
            Write-KitLog "Tablet test started $script:toolkitVersion"
            Invoke-TabletScan $false -TabletsOnly
            Write-KitLog ("Tablet test result " + $script:tblStatus.Text)
        })
    }
    if ($Demo) {
        Build-RitualGroups
        Show-RitualOverlay
        Show-ExpeditionOverlay
    }
})
[void]$script:form.ShowDialog()
foreach ($t in @($script:apTimer, $script:hkTimer, $script:watchTimer, $script:expAutoTimer, $script:ecoRefreshTimer, $script:ecoIconTimer, $script:tblTimer, $script:wayTimer, $script:tradeWatchTimer, $script:tblLoginTimer)) { try { $t.Stop() } catch { } }





