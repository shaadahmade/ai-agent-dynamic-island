using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

// Windows calls for the dock: open app windows, app icons, hiding the taskbar.
public class DockWindow { public long Hwnd; public string App; public string Title; }
public static class Dock {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int n);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string t);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr p, uint flags, StringBuilder s, ref uint n);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern int GetApplicationUserModelId(IntPtr p, ref uint n, StringBuilder s);

  [StructLayout(LayoutKind.Sequential)] struct PROPERTYKEY { public Guid id; public uint pid; }
  [StructLayout(LayoutKind.Sequential)] struct PROPVARIANT { public ushort vt, r1, r2, r3; public IntPtr p, p2; }
  [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPropertyStore { int GetCount(out uint n); int GetAt(uint i, out PROPERTYKEY k); [PreserveSig] int GetValue(ref PROPERTYKEY k, out PROPVARIANT v); }
  [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr h, ref Guid iid, out IPropertyStore s);
  [DllImport("ole32.dll")] static extern int PropVariantClear(ref PROPVARIANT v);

  // store apps share one host process, so their window says which app it is
  static string WindowAppId(IntPtr h) {
    Guid iid = typeof(IPropertyStore).GUID; IPropertyStore s;
    if (SHGetPropertyStoreForWindow(h, ref iid, out s) != 0) return null;
    var k = new PROPERTYKEY(); k.id = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"); k.pid = 5;
    PROPVARIANT v; string id = null;
    if (s.GetValue(ref k, out v) == 0) { if (v.vt == 31) id = Marshal.PtrToStringUni(v.p); PropVariantClear(ref v); }
    Marshal.ReleaseComObject(s); return id;
  }
  // what identifies (and starts) an app: its exe path, or shell:AppsFolder\<id> for a packaged app
  internal static string AppOf(IntPtr h) {
    uint pid; GetWindowThreadProcessId(h, out pid);
    IntPtr p = OpenProcess(0x1000, false, pid); if (p == IntPtr.Zero) return null;
    try {
      var s = new StringBuilder(1024); uint n = 1024;
      if (!QueryFullProcessImageName(p, 0, s, ref n)) return null;
      string exe = s.ToString(), id = null;
      if (exe.EndsWith("\\ApplicationFrameHost.exe", StringComparison.OrdinalIgnoreCase)) id = WindowAppId(h);
      else { var a = new StringBuilder(512); n = 512; if (GetApplicationUserModelId(p, ref n, a) == 0) id = a.ToString(); }
      return id != null ? "shell:AppsFolder\\" + id : exe;
    } finally { CloseHandle(p); }
  }
  // the windows a taskbar would show, front to back
  static readonly Dictionary<long, string> apps = new Dictionary<long, string>();
  // the title of a window a taskbar would show, or null
  internal static string AppTitle(IntPtr h) {
    if (!IsWindowVisible(h)) return null;
    int ex = GetWindowLong(h, -20); bool forced = (ex & 0x40000) != 0;   // WS_EX_APPWINDOW
    if (!forced && ((ex & 0x80) != 0 || GetWindow(h, 4) != IntPtr.Zero)) return null;   // tool window, or owned by another
    int cloaked; if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0 && !DockMotion.Hidden(h)) return null;   // suspended, or on another desktop
    var t = new StringBuilder(256); GetWindowText(h, t, 256); if (t.Length == 0) return null;
    var c = new StringBuilder(64); GetClassName(h, c, 64); return c.ToString() == "Progman" ? null : t.ToString();
  }
  public static DockWindow[] Windows() {
    var list = new List<DockWindow>(); var seen = new HashSet<long>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      string t = AppTitle(h); if (t == null) return true;
      long id = h.ToInt64(); string app;
      if (!apps.TryGetValue(id, out app)) { app = AppOf(h); if (app == null) return true; apps[id] = app; }
      seen.Add(id); DockMotion.Note(h); list.Add(new DockWindow { Hwnd = id, App = app, Title = t });
      return true;
    }, IntPtr.Zero);
    foreach (long old in new List<long>(apps.Keys)) if (!seen.Contains(old)) { apps.Remove(old); DockMotion.Forget(new IntPtr(old)); }   // window handles get reused
    return list.ToArray();
  }
  public static void Minimize(long h) { ShowWindowAsync(new IntPtr(h), 6); }
  public static void Close(long h) { PostMessage(new IntPtr(h), 0x10, IntPtr.Zero, IntPtr.Zero); }   // asks, so unsaved work still prompts

  [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }
  [ComImport, Guid("BCC18B79-BA16-442F-80C4-8A59C30C463B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IShellItemImageFactory { [PreserveSig] int GetImage(SIZE s, int flags, out IntPtr bmp); }
  [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHCreateItemFromParsingName(string path, IntPtr bc, ref Guid iid, out IShellItemImageFactory f);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr o);
  // an HBITMAP the caller deletes, or zero
  public static IntPtr Icon(string path, int size) {
    Guid iid = typeof(IShellItemImageFactory).GUID; IShellItemImageFactory f;
    if (SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out f) != 0) return IntPtr.Zero;
    var s = new SIZE(); s.cx = s.cy = size; IntPtr b;
    return f.GetImage(s, 4, out b) == 0 ? b : IntPtr.Zero;   // 4 = icon, never a thumbnail
  }

  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct APPBARDATA { public int cb; public IntPtr hwnd; public uint msg, edge; public RECT rc; public IntPtr l; }
  [DllImport("shell32.dll")] static extern UIntPtr SHAppBarMessage(uint m, ref APPBARDATA d);
  // Windows ignored its own auto-hide setting here (taskbar on the right, build 26300), so the dock hides the taskbar window itself
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW")] static extern bool WorkArea(uint action, uint n, ref RECT r, uint flags);
  static IntPtr Taskbar() { return FindWindow("Shell_TrayWnd", null); }
  public static bool TaskbarVisible() { return IsWindowVisible(Taskbar()); }
  public static void HideTaskbar() { ShowWindow(Taskbar(), 0); }
  public static void PeekTaskbar() { ShowWindow(Taskbar(), 8); }
  // back to normal: visible, and Windows works out its reserved space again
  public static void RestoreTaskbar() {
    ShowWindow(Taskbar(), 8);
    var d = new APPBARDATA(); d.cb = Marshal.SizeOf(d); d.hwnd = Taskbar(); d.l = new IntPtr(2);
    SHAppBarMessage(10, ref d); DockPanels.Restore();
  }
  // makes the taskbar see-through, so it can be opened for a moment without being seen
  [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] static extern bool SetLayeredWindowAttributes(IntPtr h, uint key, byte alpha, uint flags);
  public static void TaskbarOpacity(byte alpha) { IntPtr h = Taskbar(); SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x80000); SetLayeredWindowAttributes(h, 0, alpha, 2); }
  public static long TaskbarHandle() { return Taskbar().ToInt64(); }
  // lets maximised windows use the hidden taskbar's strip; true if it had to be changed
  public static bool FreeTaskbarStrip(int width, int height) {
    var r = new RECT(); WorkArea(0x30, 0, ref r, 0);
    if (r.L == 0 && r.T == 0 && r.R == width && r.B == height) return false;
    r.L = r.T = 0; r.R = width; r.B = height; WorkArea(0x2F, 0, ref r, 0); return true;   // not announced: Explorer answers an announcement by taking the strip back
  }
}

// Windows grow out of their dock icon when they open or are brought back from the dock, and shrink into it when minimised. The picture that moves is
// the live window itself, drawn by Windows' compositor on a see-through window, from a thread of its own so nothing else can stall it.
public static class DockMotion {
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr h; public uint m; public IntPtr w, l; public uint time; public POINT p; }
  [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int cb; public RECT mon, work; public uint flags; }
  [StructLayout(LayoutKind.Sequential)] struct PLACEMENT { public int len, flags, show; public POINT min, max; public RECT normal; }
  [StructLayout(LayoutKind.Sequential)] struct THUMB { public uint flags; public RECT dest, source; public byte opacity; public int visible, clientOnly; }
  delegate void EventProc(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time);
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, EventProc f, uint pid, uint tid, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateWindowEx(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr p);
  [DllImport("user32.dll")] static extern bool SetLayeredWindowAttributes(IntPtr h, uint key, byte alpha, uint flags);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint flags);
  [DllImport("user32.dll")] static extern int GetMessage(out MSG m, IntPtr h, uint a, uint b);
  [DllImport("user32.dll")] static extern bool PeekMessage(out MSG m, IntPtr h, uint a, uint b, uint remove);
  [DllImport("user32.dll")] static extern IntPtr DispatchMessage(ref MSG m);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool GetWindowPlacement(IntPtr h, ref PLACEMENT p);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromRect(ref RECT r, uint f);
  [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO i);
  [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW")] static extern bool GetSetting(uint action, uint n, out int v, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SetProp(IntPtr h, string name, IntPtr v);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetProp(IntPtr h, string name);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr RemoveProp(IntPtr h, string name);
  [DllImport("dwmapi.dll")] static extern int DwmRegisterThumbnail(IntPtr dest, IntPtr src, out IntPtr t);
  [DllImport("dwmapi.dll")] static extern int DwmUnregisterThumbnail(IntPtr t);
  [DllImport("dwmapi.dll")] static extern int DwmUpdateThumbnailProperties(IntPtr t, ref THUMB p);
  [DllImport("dwmapi.dll")] static extern int DwmFlush();
  [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int size);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT v, int size);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);

  // hides another program's window while its picture grows (what virtual desktops do); undocumented, so without it windows just open the usual way
  [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IServices { [PreserveSig] int QueryService(ref Guid service, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
  [ComImport, Guid("1841C6D7-4F9D-42C0-AF41-8747538F10E5"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IViews { void _0(); void _1(); void _2(); [PreserveSig] int GetViewForHwnd(IntPtr h, out IView v); }
  [ComImport, Guid("372E1D3B-38D3-42E4-A15B-8AB2B178F513"), InterfaceType(ComInterfaceType.InterfaceIsIInspectable)]
  interface IView { void _0(); void _1(); void _2(); void _3(); void _4(); void _5(); [PreserveSig] int SetCloak(int type, int flags); }
  static IViews views;
  static IViews Views() {
    if (views != null) return views;
    try {
      var s = (IServices)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("C2F03A33-21F5-47FA-B4BB-156362A2F239")));
      Guid id = typeof(IViews).GUID; object o; if (s.QueryService(ref id, ref id, out o) == 0) views = (IViews)o;
    } catch { }
    return views;
  }
  const string Mark = "DeskHubHidden";   // on the window itself, so a window left hidden by a stopped dock can be found again
  internal static bool Hidden(IntPtr h) { return GetProp(h, Mark) != IntPtr.Zero; }
  static bool Hide(IntPtr h, bool on) {
    long until = clock.ElapsedMilliseconds + 60;
    do {   // Explorer knows a new window only a few ms after it appears, and may have restarted since the last time
      try {
        IView v; if (Views() == null) return false;
        if (views.GetViewForHwnd(h, out v) != 0 || v == null) { System.Threading.Thread.Sleep(1); continue; }
        if (on) SetProp(h, Mark, new IntPtr(1));
        bool ok = v.SetCloak(1, on ? 2 : 0) == 0;
        if (on != ok) RemoveProp(h, Mark);
        return ok;
      } catch { views = null; }
    } while (clock.ElapsedMilliseconds < until);
    return false;
  }
  static bool Plain(IntPtr h, bool on) { int v = on ? 1 : 0; return DwmSetWindowAttribute(h, 3, ref v, 4) == 0; }   // without Windows' own animation; refused for programs run as administrator

  // the picture is cut into strips across, each placed on its own, so it can bend like a Mac's genie
  class Ghost { public IntPtr win; public IntPtr[] pics; public POINT size; public RECT at; public POINT icon; public bool grow, back, hidden; public int again; public long start; }
  public const int Strips = 16;   // Windows draws the screen slower with every strip: 16 keeps up with a 180 Hz screen, 96 dropped it to about 25 frames a second
  [DllImport("dwmapi.dll")] static extern int DwmQueryThumbnailSourceSize(IntPtr t, out POINT s);
  static readonly List<Ghost> ghosts = new List<Ghost>();
  static readonly Dictionary<string, POINT> icons = new Dictionary<string, POINT>();
  static readonly Dictionary<IntPtr, RECT> last = new Dictionary<IntPtr, RECT>();
  static readonly System.Diagnostics.Stopwatch clock = System.Diagnostics.Stopwatch.StartNew();
  static IntPtr stage; static int ox, oy; static EventProc onEvent; static Func<long, bool> focus;
  const double Genie = 480, Zoom = 220;   // ms: minimise and bring back; a new window opening
  public static long Frames, Busy;   // drawn so far and the ms spent on them, for the speed check

  // where an app's icon is on screen; "" is where the next new icon goes
  public static void Icon(string app, int x, int y) { var p = new POINT(); p.X = x; p.Y = y; lock (icons) icons[app] = p; }

  public static void Start(Func<long, bool> bringToFront) {
    focus = bringToFront; Reset(true);
    var t = new System.Threading.Thread(Run); t.IsBackground = true; t.Priority = System.Threading.ThreadPriority.Highest; t.SetApartmentState(System.Threading.ApartmentState.MTA); t.Start();   // highest: frames on time while the PC is busy; it sleeps between animations
  }
  // at start: Windows' own animation off for every app window; at stop: back on, and nothing left hidden
  public static void Reset(bool on) {
    EnumWindows(delegate(IntPtr h, IntPtr l) { if (Hidden(h)) Hide(h, false); if (Dock.AppTitle(h) != null) Plain(h, on); return true; }, IntPtr.Zero);
  }
  // to the front; a minimised window grows out of its icon first and only then comes back itself
  public static void Show(long h) { if (!IsIconic(new IntPtr(h)) || !PostMessage(stage, 0x8000, new IntPtr(h), IntPtr.Zero)) focus(h); }
  static void Handle(ref MSG m) { if (m.m == 0x8000) { if (!Begin(m.w, true, true)) focus(m.w.ToInt64()); } else DispatchMessage(ref m); }
  static void Run() {
    // layered + transparent: clicks go through; no redirection bitmap: nothing of its own to draw
    stage = CreateWindowEx(0x082800A8, "Static", "DeskHub motion", 0x80000000, 0, 0, 1, 1, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
    SetLayeredWindowAttributes(stage, 0, 255, 2);
    onEvent = OnEvent; DockPanels.Start();
    SetWinEventHook(0x16, 0x17, IntPtr.Zero, onEvent, 0, 0, 2);       // minimised, restored
    SetWinEventHook(0x8002, 0x8002, IntPtr.Zero, onEvent, 0, 0, 2);   // shown
    MSG m;
    while (true) {
      if (ghosts.Count == 0) { if (GetMessage(out m, IntPtr.Zero, 0, 0) <= 0) return; Handle(ref m); }
      while (PeekMessage(out m, IntPtr.Zero, 0, 0, 1)) Handle(ref m);
      if (ghosts.Count == 0) continue;
      long t = clock.ElapsedMilliseconds;
      for (int i = ghosts.Count - 1; i >= 0; i--) if (!Draw(ghosts[i])) End(ghosts[i]);
      DwmFlush(); Frames++; Busy += clock.ElapsedMilliseconds - t;
      if (ghosts.Count == 0) SetWindowPos(stage, IntPtr.Zero, 0, 0, 0, 0, 0x97);   // hide
    }
  }
  static void OnEvent(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time) {
    if (obj != 0 || child != 0 || h == IntPtr.Zero) return;
    if (Dock.AppTitle(h) == null) return;
    // restored: Windows' own animation plays if it was not from the dock, and is off again in time for the next minimise
    if (ev == 0x17) System.Threading.ThreadPool.QueueUserWorkItem(delegate { System.Threading.Thread.Sleep(400); if (!IsIconic(h)) Plain(h, true); });
    else Begin(h, ev != 0x16, false);
  }
  static PLACEMENT Placed(IntPtr h) { var p = new PLACEMENT(); p.len = Marshal.SizeOf(p); GetWindowPlacement(h, ref p); return p; }
  static bool Maximised(IntPtr h) { return IsIconic(h) ? (Placed(h).flags & 2) != 0 : (GetWindowLong(h, -16) & 0x01000000) != 0; }   // minimised: will it come back maximised
  static bool Fullscreen(IntPtr h, RECT r) {
    var mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(mi); if (!GetMonitorInfo(MonitorFromRect(ref r, 2), ref mi)) return false;
    return !Maximised(h) && r.L <= mi.mon.L && r.T <= mi.mon.T && r.R >= mi.mon.R && r.B >= mi.mon.B;
  }
  static bool InGame() {
    IntPtr f = GetForegroundWindow(); RECT r; if (f == IntPtr.Zero || !GetWindowRect(f, out r) || !Fullscreen(f, r)) return false;
    var c = new StringBuilder(64); GetClassName(f, c, 64); string s = c.ToString(); return s != "Progman" && s != "WorkerW";
  }
  // remembers where a window is; called by the dock's regular look at the open windows, because a snapped window's place can't be asked for once it is minimised
  internal static void Note(IntPtr h) { RECT r; if (!IsIconic(h) && DwmGetWindowAttribute(h, 9, out r, 16) == 0) lock (last) last[h] = r; }
  internal static void Forget(IntPtr h) { lock (last) last.Remove(h); }
  // where the window is, or will be once it is no longer minimised
  static RECT Place(IntPtr h) {
    RECT r; if (!IsIconic(h) && DwmGetWindowAttribute(h, 9, out r, 16) == 0) return r;
    bool known; lock (last) known = last.TryGetValue(h, out r);
    if (!known) { r = Placed(h).normal; r.L += 7; r.R -= 7; r.B -= 7; }   // less the invisible resize border
    if (Maximised(h)) { var mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(mi); GetMonitorInfo(MonitorFromRect(ref r, 2), ref mi); return mi.work; }
    return r;
  }
  static bool Begin(IntPtr h, bool grow, bool back) {
    int anim; if (GetSetting(0x1042, 0, out anim, 0) && anim == 0) { Plain(h, false); return false; }   // animations turned off in Windows' accessibility settings
    RECT at = Place(h); if (at.R - at.L < 60 || at.B - at.T < 40 || Fullscreen(h, at) || InGame()) return false;
    POINT icon; lock (icons) if (!icons.TryGetValue(Dock.AppOf(h) ?? "", out icon) && !icons.TryGetValue("", out icon)) return false;
    for (int i = ghosts.Count - 1; i >= 0; i--) if (ghosts[i].win == h) { if (ghosts[i].grow == grow) return true; End(ghosts[i]); }
    var g = new Ghost(); g.win = h; g.at = at; g.icon = icon; g.grow = grow; g.back = back;
    if (grow && !back) { g.hidden = Hide(h, true); if (!g.hidden) return false; }   // until then Windows' own fade-in covers it
    if (!Plain(h, true)) { if (g.hidden) Hide(h, false); return false; }
    if (ghosts.Count == 0) { ox = GetSystemMetrics(76); oy = GetSystemMetrics(77); SetWindowPos(stage, new IntPtr(-1), ox, oy, GetSystemMetrics(78), GetSystemMetrics(79), 0x50); }
    g.pics = new IntPtr[g.grow && !back ? 1 : Strips];   // a new window zooms as one picture
    for (int i = 0; i < g.pics.Length; i++)
      if (DwmRegisterThumbnail(stage, h, out g.pics[i]) != 0) { Release(g); if (g.hidden) Hide(h, false); return false; }
    if (DwmQueryThumbnailSourceSize(g.pics[0], out g.size) != 0 || g.size.X <= 0 || g.size.Y <= 0) { Release(g); if (g.hidden) Hide(h, false); return false; }
    g.start = clock.ElapsedMilliseconds; ghosts.Add(g); Draw(g); return true;
  }
  // how far along the way to the icon: 0 = at the window, 1 = at the icon
  public static double Away(double t, bool grow) { return grow ? Math.Pow(1 - t, 4) : t * t * (3 - 2 * t); }
  static double Smooth(double x) { x = x < 0 ? 0 : x > 1 ? 1 : x; return x * x * (3 - 2 * x); }
  // where the edges between strips go: y, left and right of each of the Strips + 1 lines across the picture
  public static void Lines(bool genie, double p, double L, double T, double W, double H, double ix, double iy, double[] y, double[] l, double[] r) {
    int n = y.Length - 1;
    for (int j = 0; j <= n; j++) {
      double s = (double)j / n;
      if (!genie) {   // a new window: up from 90% around its middle
        double k = 0.9 + 0.1 * p, cx = L + W / 2, cy = T + H / 2;
        y[j] = cy + (s - 0.5) * H * k; l[j] = cx - W * k / 2; r[j] = cx + W * k / 2; continue;
      }
      // genie, p from 0 (the window) to 1 (in the icon): first the lower part pinches into a funnel towards the icon,
      // then the window pours down through it; whatever has reached the icon's line is gone
      double pinch = Smooth(p / 0.45), drop = Smooth((p - 0.3) / 0.7), bottom = Math.Max(iy, T + H);
      double yy = Math.Min(bottom, T + s * H + drop * (bottom - T));
      double u = Smooth((yy - T) / Math.Max(1, bottom - T)) * pinch;   // 0 at the window's top, 1 at the icon
      double half = (W + (40 - W) * u) / 2, cx2 = L + W / 2 + (ix - L - W / 2) * u;
      y[j] = yy; l[j] = cx2 - half; r[j] = cx2 + half;
    }
  }
  static bool Draw(Ghost g) {
    bool genie = !g.grow || g.back;
    double t = Math.Min(1, (clock.ElapsedMilliseconds - g.start) / (genie ? Genie : Zoom));
    // Explorer sometimes shows a new window once more while it is still setting it up
    int cloaked; if (g.hidden && t < 1 && g.again < 5 && DwmGetWindowAttribute(g.win, 14, out cloaked, 4) == 0 && cloaked == 0) { g.again++; Hide(g.win, true); }
    // minimise runs forwards; bringing back runs the same path backwards, quick at first and settling into place
    double p = !genie ? 1 - Math.Pow(1 - t, 3) : g.grow ? Away(t, true) : Smooth(t);
    int n = g.pics.Length; var y = new double[n + 1]; var l = new double[n + 1]; var r = new double[n + 1];
    Lines(genie, p, g.at.L, g.at.T, g.at.R - g.at.L, g.at.B - g.at.T, g.icon.X, g.icon.Y + 23, y, l, r);
    byte alpha = (byte)(255 * (genie ? Math.Min(1, (1 - p) / 0.15) : p));
    bool ok = true;
    for (int i = 0; i < n; i++) {
      var q = new THUMB(); q.flags = 1 | 2 | 4 | 8; q.opacity = alpha;
      if (!genie) {   // a new window zooms as one whole picture: slices would show seams while it scales
        q.source.R = g.size.X; q.source.B = g.size.Y; q.visible = i == 0 ? 1 : 0;
        q.dest.L = (int)Math.Round(l[0]) - ox; q.dest.R = (int)Math.Round(r[0]) - ox; q.dest.T = (int)Math.Round(y[0]) - oy; q.dest.B = (int)Math.Round(y[n]) - oy;
        if (DwmUpdateThumbnailProperties(g.pics[i], ref q) != 0) ok = false;
        continue;
      }
      q.source.L = 0; q.source.R = g.size.X; q.source.T = g.size.Y * i / n; q.source.B = g.size.Y * (i + 1) / n;
      q.dest.T = (int)Math.Round(y[i]) - oy; q.dest.B = (int)Math.Round(y[i + 1]) - oy;
      q.dest.L = (int)Math.Round((l[i] + l[i + 1]) / 2) - ox; q.dest.R = (int)Math.Round((r[i] + r[i + 1]) / 2) - ox;
      q.visible = q.dest.B > q.dest.T && q.dest.R > q.dest.L ? 1 : 0;
      if (DwmUpdateThumbnailProperties(g.pics[i], ref q) != 0) ok = false;
    }
    return ok && t < 1;
  }
  static void Release(Ghost g) { foreach (IntPtr p in g.pics) if (p != IntPtr.Zero) DwmUnregisterThumbnail(p); }
  static void End(Ghost g) {
    ghosts.Remove(g);
    if (g.hidden) Hide(g.win, false);
    if (g.back) focus(g.win.ToInt64());
    if (g.grow) { DwmFlush(); DwmFlush(); } else Plain(g.win, false);   // the real window is there before its picture goes
    Release(g);
  }
}

// Start, quick settings, the calendar and the hidden icons open where the hidden taskbar would have them; this puts them above the dock button they belong to
public static class DockPanels {
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int cb; public RECT mon, work; public uint flags; }
  delegate void EventProc(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time);
  [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, EventProc f, uint pid, uint tid, uint flags);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint flags);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromRect(ref RECT r, uint f);
  [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO i);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string c, string t);
  const string Core = "Windows.UI.Core.CoreWindow";
  static readonly Dictionary<string, int> buttons = new Dictionary<string, int>(); static EventProc onFront;
  // the middle of a button, in screen pixels
  public static void Button(string panel, int x) { lock (buttons) buttons[panel] = x; }
  // the middle of a panel: over its button, but inside the button's screen
  public static int Middle(int button, int width, int left, int right) { return Math.Max(left + width / 2 + 8, Math.Min(right - width / 2 - 8, button)); }
  // on a thread that handles messages
  public static void Start() { onFront = OnFront; SetWinEventHook(3, 3, IntPtr.Zero, onFront, 0, 0, 2); }
  static string Program(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); try { using (var p = System.Diagnostics.Process.GetProcessById((int)pid)) return p.ProcessName; } catch { return ""; } }
  static string PanelOf(IntPtr h) {
    var s = new StringBuilder(64); GetClassName(h, s, 64); string c = s.ToString();
    if (c == "ControlCenterWindow") return "quick";
    if (c == "TopLevelWindowForOverflowXamlIsland") return "tray";
    if (c != Core) return null;
    string p = Program(h); return p == "SearchHost" || p == "StartMenuExperienceHost" ? "start" : p == "ShellExperienceHost" ? "clock" : null;
  }
  static void OnFront(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time) {
    System.Threading.ThreadPool.QueueUserWorkItem(delegate {
      string panel = PanelOf(h); int x; if (panel == null) return; lock (buttons) if (!buttons.TryGetValue(panel, out x)) return;
      var all = new List<IntPtr>(); all.Add(h);
      // Start is two windows: the search box's, as wide as Start looks, and Start's own, as wide as the screen with Start in its middle
      if (panel == "start") for (IntPtr w = IntPtr.Zero; (w = FindWindowEx(IntPtr.Zero, w, Core, null)) != IntPtr.Zero; ) if (w != h && PanelOf(w) == "start") all.Add(w);
      var until = DateTime.UtcNow.AddMilliseconds(600);   // Windows sets the place itself while a panel opens, some only after it has come to the front
      do { Put(panel, all, x); System.Threading.Thread.Sleep(8); } while (DateTime.UtcNow < until);
    });
  }
  // back to Windows' own places; Start and the calendar would otherwise keep opening over a dock that is gone
  public static void Restore() {
    var zero = new RECT(); zero.R = zero.B = 1; var mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(mi); GetMonitorInfo(MonitorFromRect(ref zero, 1), ref mi);
    RECT r; bool moved = false;   // Start's own window is as wide as the screen, so its place tells
    for (IntPtr w = IntPtr.Zero; (w = FindWindowEx(IntPtr.Zero, w, Core, null)) != IntPtr.Zero; ) if (PanelOf(w) == "start" && GetWindowRect(w, out r) && r.R - r.L == mi.mon.R - mi.mon.L && r.L != mi.mon.L) moved = true;
    for (IntPtr w = IntPtr.Zero; (w = FindWindowEx(IntPtr.Zero, w, Core, null)) != IntPtr.Zero; ) {
      string p = PanelOf(w); if (p == null || !GetWindowRect(w, out r) || r.B - r.T < (mi.mon.B - mi.mon.T) / 2) continue;
      if (p == "start" && !moved) continue;
      int left = p == "start" ? (mi.mon.L + mi.mon.R - r.R + r.L) / 2 : mi.mon.R - r.R + r.L; if (r.L != left) SetWindowPos(w, IntPtr.Zero, left, r.T, 0, 0, 0x15);
    }
  }
  static void Put(string panel, List<IntPtr> all, int x) {
    RECT r; int width = int.MaxValue; foreach (IntPtr h in all) if (GetWindowRect(h, out r) && r.R - r.L > 100) width = Math.Min(width, r.R - r.L);
    if (width == int.MaxValue) return;   // not laid out yet
    var at = new RECT(); at.L = x; at.R = x + 1; at.T = 0; at.B = 1; var mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(mi); GetMonitorInfo(MonitorFromRect(ref at, 2), ref mi);
    int mid = Middle(x, width, mi.mon.L, mi.mon.R);
    foreach (IntPtr h in all) {
      if (!GetWindowRect(h, out r) || (panel == "clock" && r.B - r.T < (mi.mon.B - mi.mon.T) / 2)) continue;   // a notification, not the calendar
      int left = mid - (r.R - r.L) / 2; if (r.L != left) SetWindowPos(h, IntPtr.Zero, left, r.T, 0, 0, 0x15);
    }
  }
}
