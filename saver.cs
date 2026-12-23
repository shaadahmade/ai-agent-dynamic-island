// DeskHub screen saver: Windows starts it after the idle time set in Screen Saver settings.
// It spreads the dashboard over two level screens side by side (else shows all of it on every monitor) and closes it on any key or mouse move.
// Build (the .scr is a renamed exe):
//   C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /target:winexe /r:System.Windows.Forms.dll /r:System.Drawing.dll /out:bin\DeskHub.scr saver.cs
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

static class Saver {
  [StructLayout(LayoutKind.Sequential)] struct LastInput { public uint Size; public uint Time; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LastInput l);
  [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);

  static uint LastInputTime() { var l = new LastInput { Size = 8 }; GetLastInputInfo(ref l); return l.Time; }

  [STAThread]
  static int Main(string[] args) {
    // Windows passes /s to run it, /p <hwnd> for the small preview and /c for settings: only /s shows anything
    string mode = args.Length > 0 ? args[0].ToLowerInvariant() : "/c";
    if (!mode.StartsWith("/s")) return 0;
    bool first;
    using (new Mutex(true, "DeskHubScreenSaver", out first)) { if (first) Run(); }
    return 0;
  }

  static void Run() {
    string edge = @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe";
    if (!File.Exists(edge)) edge = edge.Replace(" (x86)", "");
    if (!File.Exists(edge)) return;
    AllowSetForegroundWindow(-1);   // Windows gave the screen saver the front of the screen; pass that on to Edge
    var browsers = new List<Process>();
    int n = 0;
    var all = Screen.AllScreens;
    bool pair = all.Length == 2 && all[0].Bounds.Y == all[1].Bounds.Y && all[0].Bounds.Height == all[1].Bounds.Height &&
      (all[0].Bounds.Right == all[1].Bounds.X || all[1].Bounds.Right == all[0].Bounds.X);
    foreach (var screen in all) {
      var b = screen.Bounds;
      string side = !pair ? "" : b.X == Math.Min(all[0].Bounds.X, all[1].Bounds.X) ? "&side=left" : "&side=right";
      // one browser per monitor, each with its own profile, so each window is its own process
      string profile = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DeskHub", "edge-saver-" + n++);
      var start = new ProcessStartInfo(edge, "--kiosk \"http://localhost:47821/?saver=1" + side + "\" --edge-kiosk-type=fullscreen --user-data-dir=\"" + profile +
        "\" --window-position=" + b.X + "," + b.Y + " --no-first-run --hide-crash-restore-bubble --disable-features=Translate") { UseShellExecute = false };
      try { browsers.Add(Process.Start(start)); } catch { }
    }
    uint seen = LastInputTime();
    int began = Environment.TickCount, lastPin = 0;
    while (true) {
      Thread.Sleep(200);
      int ran = Environment.TickCount - began;
      if (ran < 1500) { seen = LastInputTime(); continue; }   // ignore the moment of starting up
      if (LastInputTime() != seen) break;                     // any key, click or mouse move
      if (ran - lastPin >= 1000) { lastPin = ran; PinOnTop(browsers); }   // above always-on-top windows too
    }
    foreach (var p in browsers) { try { if (!p.HasExited) p.Kill(); } catch { } }
  }

  static void PinOnTop(List<Process> browsers) {
    var ids = new HashSet<uint>();
    foreach (var p in browsers) { try { ids.Add((uint)p.Id); } catch { } }
    EnumWindows((h, l) => {
      uint pid; GetWindowThreadProcessId(h, out pid);
      if (ids.Contains(pid) && IsWindowVisible(h)) SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010);   // topmost, no move/size/activate
      return true;
    }, IntPtr.Zero);
  }
}
