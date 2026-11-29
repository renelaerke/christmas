# Tries the settings window's controls with the mouse without borrowing the real one, and takes pictures of it.
# The window must be open, best outside every screen: start the app with JULE_OFFSCREEN=1 and --indstillinger=N
# (and JULE_SETTINGS=<a test file>, so the real settings are not changed). The mouse messages are posted straight
# to the control under the point, so nothing shows on the screens and the pointer does not move; only a list
# that is opened shows for a moment (Windows keeps a menu on a screen).
#
#   powershell -ExecutionPolicy Bypass -File tools\settings-ui.ps1 -Dir out -Steps "list;click:783,139;shot:after"
#
# Steps, separated by ';', in order:
#   list          every control on the page that is shown: its place in the window's picture, its size, its text
#   click:X,Y     a click at that point of the window's picture
#   menu:I/N      a click on item I (from 0) of the N in the list that the last click opened
#   shot:NAME     the window's picture as DIR\NAME.png, asked from the window itself (never taken off the screen)
#   dpi:N         as if the window had been dragged to a screen of N DPI (96 = 100 %, 168 = 175 %)
#   wait:MS
# Run it with Windows PowerShell 5.1.
param([string[]]$Steps = @('list'), [string]$Dir = '.')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class SettingsUi {
  public delegate bool Proc(IntPtr h, IntPtr p);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(Proc p, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, Proc p, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  // (WM_DPICHANGED carries a rectangle, so it cannot be posted: it is sent, and Windows carries the rectangle over)
  [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW")] public static extern IntPtr SendRect(IntPtr h, uint msg, IntPtr w, ref RECT l, uint flags, uint ms, out IntPtr result);
  public static string Text(IntPtr h) { var sb = new StringBuilder(200); GetWindowText(h, sb, 200); return sb.ToString(); }
  public static string Class(IntPtr h) { var sb = new StringBuilder(200); GetClassName(h, sb, 200); return sb.ToString(); }
  public static List<IntPtr> Tops(uint pid) {
    var all = new List<IntPtr>();
    EnumWindows((h, p) => { uint owner; GetWindowThreadProcessId(h, out owner); if (owner == pid && IsWindowVisible(h)) all.Add(h); return true; }, IntPtr.Zero);
    return all;
  }
  public static List<IntPtr> Kids(IntPtr top) {
    var all = new List<IntPtr>();
    EnumChildWindows(top, (h, p) => { if (IsWindowVisible(h)) all.Add(h); return true; }, IntPtr.Zero);
    return all;
  }
  public static void Click(IntPtr h, int x, int y) {
    IntPtr l = (IntPtr)((y << 16) | (x & 0xFFFF));
    PostMessage(h, 0x200, IntPtr.Zero, l);   // WM_MOUSEMOVE
    PostMessage(h, 0x201, (IntPtr)1, l);     // WM_LBUTTONDOWN
    PostMessage(h, 0x202, IntPtr.Zero, l);   // WM_LBUTTONUP
  }
}
'@
# (system DPI aware: the script then sees the window in the same pixels as the app lays it out in)
[void][SettingsUi]::SetProcessDpiAwarenessContext([IntPtr](-2))
$Steps = @($Steps | ForEach-Object { $_.Split(';') } | Where-Object { $_ })
$top = [IntPtr]::Zero; $procId = 0
foreach ($p in Get-Process JuleHygge -ErrorAction SilentlyContinue) {
  foreach ($h in [SettingsUi]::Tops([uint32]$p.Id)) { if ([SettingsUi]::Text($h) -like '*hygge: *') { $top = $h; $procId = $p.Id } }
}
if ($top -eq [IntPtr]::Zero) { 'settings window not found'; exit 1 }
$wr = New-Object SettingsUi+RECT; [void][SettingsUi]::GetWindowRect($top, [ref]$wr)
"window $($wr.R - $wr.L)x$($wr.B - $wr.T) at $($wr.L),$($wr.T)"
$known = [SettingsUi]::Tops([uint32]$procId)

foreach ($step in $Steps) {
  $kind, $arg = $step.Split(':', 2)
  switch ($kind) {
    'list' {
      foreach ($k in [SettingsUi]::Kids($top)) {
        $r = New-Object SettingsUi+RECT; [void][SettingsUi]::GetWindowRect($k, [ref]$r)
        "  {0,5},{1,5}  {2,5}x{3,-5} {4}" -f ($r.L - $wr.L), ($r.T - $wr.T), ($r.R - $r.L), ($r.B - $r.T), [SettingsUi]::Text($k)
      }
    }
    'click' {
      $x, $y = $arg.Split(',') | ForEach-Object { [int]$_ }
      $sx = $wr.L + $x; $sy = $wr.T + $y
      # the smallest control with the point in it
      $best = [IntPtr]::Zero; $area = [long]::MaxValue; $br = $null
      foreach ($k in [SettingsUi]::Kids($top)) {
        $r = New-Object SettingsUi+RECT; [void][SettingsUi]::GetWindowRect($k, [ref]$r)
        if ($sx -ge $r.L -and $sx -lt $r.R -and $sy -ge $r.T -and $sy -lt $r.B) {
          $a = [long]($r.R - $r.L) * ($r.B - $r.T)
          if ($a -lt $area) { $area = $a; $best = $k; $br = $r }
        }
      }
      if ($best -eq [IntPtr]::Zero) { "click ${arg}: nothing there"; continue }
      [SettingsUi]::Click($best, $sx - $br.L, $sy - $br.T)
      "click $arg -> the control $($br.R - $br.L)x$($br.B - $br.T) at $($br.L - $wr.L),$($br.T - $wr.T)"
      Start-Sleep -Milliseconds 350
    }
    'menu' {
      $i, $n = $arg.Split('/') | ForEach-Object { [int]$_ }
      # the list is a new window of the app's (its shadow is another, of a class of Windows' own)
      $menu = [IntPtr]::Zero
      for ($t = 0; $t -lt 20 -and $menu -eq [IntPtr]::Zero; $t++) {
        foreach ($h in [SettingsUi]::Tops([uint32]$procId)) { if (-not $known.Contains($h) -and [SettingsUi]::Class($h).StartsWith('WindowsForms10')) { $menu = $h } }
        if ($menu -eq [IntPtr]::Zero) { Start-Sleep -Milliseconds 50 }
      }
      if ($menu -eq [IntPtr]::Zero) { "menu ${arg}: no list opened"; continue }
      $r = New-Object SettingsUi+RECT; [void][SettingsUi]::GetWindowRect($menu, [ref]$r)
      [SettingsUi]::Click($menu, [int](($r.R - $r.L) / 2), [int](($i + 0.5) * ($r.B - $r.T) / $n))
      "menu $arg -> the list $($r.R - $r.L)x$($r.B - $r.T)"
      Start-Sleep -Milliseconds 350
    }
    'shot' {
      $w = $wr.R - $wr.L; $ht = $wr.B - $wr.T
      $bmp = New-Object System.Drawing.Bitmap $w, $ht
      $g = [System.Drawing.Graphics]::FromImage($bmp)
      $dc = $g.GetHdc(); [void][SettingsUi]::PrintWindow($top, $dc, 2); $g.ReleaseHdc($dc); $g.Dispose()
      $file = Join-Path $Dir "$arg.png"
      $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
      "shot $file ${w}x$ht"
    }
    'dpi' {
      $d = [int]$arg
      $old = [Math]::Round(($wr.R - $wr.L) / 866.0 * 96)   # (the window is 866 wide at 100 %)
      $to = New-Object SettingsUi+RECT; $to.L = $wr.L; $to.T = $wr.T
      $to.R = $wr.L + [int](($wr.R - $wr.L) * $d / $old); $to.B = $wr.T + [int](($wr.B - $wr.T) * $d / $old)
      $res = [IntPtr]::Zero
      [void][SettingsUi]::SendRect($top, 0x02E0, [IntPtr]($d -bor ($d -shl 16)), [ref]$to, 2, 5000, [ref]$res)
      Start-Sleep -Milliseconds 600
      [void][SettingsUi]::GetWindowRect($top, [ref]$wr)
      "dpi $d -> window $($wr.R - $wr.L)x$($wr.B - $wr.T)"
    }
    'wait' { Start-Sleep -Milliseconds ([int]$arg) }
  }
}
