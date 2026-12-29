using System;
using System.Runtime.InteropServices;
using System.Text;

// Windows calls shared by the DeskHub service and the island.
public static class DeskNative {
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO i);
  struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }

  public static bool Focus(long hwnd) {
    IntPtr h = new IntPtr(hwnd);
    if (!IsWindow(h)) return false;
    if (IsIconic(h)) ShowWindow(h, 9);
    // a background process may only take the foreground right after a key event. 0xE8 is an unassigned key: Alt here
    // would open the menu bar of the app in front (Alt+Space is still held) and that app would keep the keyboard
    keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero);
    return SetForegroundWindow(h);
  }

  // media keys: 0xB3 play/pause, 0xB0 next, 0xB1 previous
  public static void MediaKey(byte vk) { keybd_event(vk, 0, 1, UIntPtr.Zero); keybd_event(vk, 0, 3, UIntPtr.Zero); }

  // Windows key + another key, e.g. Win+A for quick settings
  public static void WinKey(byte vk) {
    keybd_event(0x5B, 0, 1, UIntPtr.Zero); keybd_event(vk, 0, 0, UIntPtr.Zero); keybd_event(vk, 0, 2, UIntPtr.Zero); keybd_event(0x5B, 0, 3, UIntPtr.Zero);
  }
  // language id of the keyboard layout the front window uses; 0 if unknown
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
  public static int KeyboardLanguage() { return (int)(GetKeyboardLayout(GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero)).ToInt64() & 0xFFFF); }

  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  public static long Foreground() { return GetForegroundWindow().ToInt64(); }
  public static string Title(long h) { var s = new System.Text.StringBuilder(512); GetWindowText(new IntPtr(h), s, 512); return s.ToString(); }
  public static string ClassName(long h) { var s = new System.Text.StringBuilder(256); GetClassName(new IntPtr(h), s, 256); return s.ToString(); }

  // types text into the focused window as Unicode keystrokes, then presses Enter
  [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort vk, scan; public uint flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint data, flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Explicit)] struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public INPUTUNION u; }
  [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
  static INPUT Key(ushort vk, ushort scan, uint flags) { var i = new INPUT(); i.type = 1; i.u.ki.vk = vk; i.u.ki.scan = scan; i.u.ki.flags = flags; return i; }
  public static bool TypeText(string text) {
    var list = new System.Collections.Generic.List<INPUT>();
    foreach (char c in text) { list.Add(Key(0, c, 4)); list.Add(Key(0, c, 4 | 2)); }   // KEYEVENTF_UNICODE (| KEYUP)
    list.Add(Key(0x0D, 0, 0)); list.Add(Key(0x0D, 0, 2));
    return SendInput((uint)list.Count, list.ToArray(), Marshal.SizeOf(typeof(INPUT))) == list.Count;
  }

  // hands memory this program isn't using back to Windows; it comes back by itself if needed
  [DllImport("psapi.dll")] static extern bool EmptyWorkingSet(IntPtr h);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  public static void Trim() { GC.Collect(); GC.WaitForPendingFinalizers(); EmptyWorkingSet(GetCurrentProcess()); }

  public static double IdleSeconds() {
    var i = new LASTINPUTINFO(); i.cbSize = (uint)Marshal.SizeOf(i);
    GetLastInputInfo(ref i);
    return unchecked((uint)Environment.TickCount - i.dwTime) / 1000.0;
  }

  // master volume of the default speakers (Core Audio)
  [Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioEndpointVolume {
    int _0(); int _1(); int _2(); int _3();
    int SetMasterVolumeLevelScalar(float level, Guid ctx);
    int _5();
    int GetMasterVolumeLevelScalar(out float level);
    int _7(); int _8(); int _9(); int _10();
    int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, Guid ctx);
    int GetMute(out bool mute);
  }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDevice { int Activate(ref Guid id, int ctx, IntPtr p, out IAudioEndpointVolume v); }
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumerator { int _0(); int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice d); }
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }

  // reopening the device every second costs CPU; refresh every 30 s so a speaker change is still picked up
  static IAudioEndpointVolume cached; static DateTime cachedAt;
  static IAudioEndpointVolume Endpoint() {
    if (cached != null && (DateTime.UtcNow - cachedAt).TotalSeconds < 30) return cached;
    cached = OpenEndpoint(); cachedAt = DateTime.UtcNow; return cached;
  }
  // flow 0 = speakers, 1 = microphone
  static IAudioEndpointVolume OpenEndpoint(int flow = 0) {
    var e = (IMMDeviceEnumerator)new MMDeviceEnumerator(); IMMDevice d; IAudioEndpointVolume v;
    Marshal.ThrowExceptionForHR(e.GetDefaultAudioEndpoint(flow, 1, out d));
    var id = typeof(IAudioEndpointVolume).GUID;
    Marshal.ThrowExceptionForHR(d.Activate(ref id, 23, IntPtr.Zero, out v));
    return v;
  }
  // -1 when there is no audio device
  public static int GetVolume() {
    try { float f; bool m; var v = Endpoint(); v.GetMasterVolumeLevelScalar(out f); v.GetMute(out m); return m ? 0 : (int)Math.Round(f * 100); }
    catch { cached = null; return -1; }
  }
  public static void SetVolume(int pct) {
    try { var v = Endpoint(); v.SetMute(false, Guid.Empty); v.SetMasterVolumeLevelScalar(Math.Max(0, Math.Min(100, pct)) / 100f, Guid.Empty); } catch { }
  }

  // default microphone mute: 1 muted, 0 live, -1 no microphone
  public static int MicMuted() { try { bool m; OpenEndpoint(1).GetMute(out m); return m ? 1 : 0; } catch { return -1; } }
  public static void SetMicMute(bool mute) { try { OpenEndpoint(1).SetMute(mute, Guid.Empty); } catch { } }

  // which processes are recording from any microphone right now (active capture sessions)
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumeratorAll { int EnumAudioEndpoints(int flow, int state, out IMMDeviceCollection c); }
  [Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceCollection { int GetCount(out uint n); int Item(uint i, out IMMDeviceAny d); }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceAny { int Activate(ref Guid id, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
  [Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionManager2 { int _0(); int _1(); int GetSessionEnumerator(out IAudioSessionEnumerator e); }
  [Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionEnumerator { int GetCount(out int n); int GetSession(int i, out IAudioSessionControl2 s); }
  [Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionControl2 {
    int GetState(out int state); int _1(); int _2(); int _3(); int _4(); int _5(); int _6(); int _7(); int _8();
    int _9(); int _10(); int GetProcessId(out uint pid);
  }
  public static uint[] MicUsers() {
    var pids = new System.Collections.Generic.List<uint>();
    try {
      var e = (IMMDeviceEnumeratorAll)new MMDeviceEnumerator(); IMMDeviceCollection c; uint n;
      if (e.EnumAudioEndpoints(1, 1, out c) != 0) return pids.ToArray();   // capture devices that are plugged in
      c.GetCount(out n);
      for (uint i = 0; i < n; i++) {
        IMMDeviceAny d; c.Item(i, out d); object o; var iid = typeof(IAudioSessionManager2).GUID;
        if (d.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) continue;
        IAudioSessionEnumerator se; ((IAudioSessionManager2)o).GetSessionEnumerator(out se);
        int count; se.GetCount(out count);
        for (int k = 0; k < count; k++) {
          IAudioSessionControl2 s; se.GetSession(k, out s); int st; uint pid;
          s.GetState(out st); s.GetProcessId(out pid);
          if (st == 1 && pid != 0 && !pids.Contains(pid)) pids.Add(pid);   // 1 = active
        }
      }
    } catch { }
    return pids.ToArray();
  }

  // sound devices: which are plugged in, which is the default, and making one the default (what Windows' sound settings call)
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceInfo { int Activate(ref Guid id, int ctx, IntPtr p, out IntPtr o); int OpenPropertyStore(int access, out IPropStore s); int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); }
  [Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPropStore { int GetCount(out uint n); int GetAt(uint i, out PKey k); int GetValue(ref PKey k, out PropVar v); }
  struct PKey { public Guid fmt; public int pid; }
  [StructLayout(LayoutKind.Sequential)] struct PropVar { public ushort vt; ushort a, b, c; public IntPtr p; IntPtr q; }
  [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVar v);
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumeratorInfo { int EnumAudioEndpoints(int flow, int state, out IMMDeviceInfoCollection c); int GetDefaultAudioEndpoint(int flow, int role, out IMMDeviceInfo d); }
  [Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceInfoCollection { int GetCount(out uint n); int Item(uint i, out IMMDeviceInfo d); }
  [Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPolicyConfig { int _0(); int _1(); int _2(); int _3(); int _4(); int _5(); int _6(); int _7(); int _8(); int _9(); int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role); }
  [ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] class PolicyConfigClient { }
  // "id|1 or 0 for the default|name" per plugged-in device; flow 0 speakers, 1 microphones
  public static string[] AudioDevices(int flow) {
    var list = new System.Collections.Generic.List<string>();
    try {
      var e = (IMMDeviceEnumeratorInfo)new MMDeviceEnumerator(); string def = ""; IMMDeviceInfo d;
      if (e.GetDefaultAudioEndpoint(flow, 1, out d) == 0) d.GetId(out def);
      IMMDeviceInfoCollection c; uint n;
      if (e.EnumAudioEndpoints(flow, 1, out c) != 0) return list.ToArray();
      c.GetCount(out n);
      var key = new PKey { fmt = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), pid = 14 };   // friendly name
      for (uint i = 0; i < n; i++) {
        c.Item(i, out d); string id; d.GetId(out id); string name = id; IPropStore s; PropVar v;
        if (d.OpenPropertyStore(0, out s) == 0 && s.GetValue(ref key, out v) == 0) { if (v.vt == 31) name = Marshal.PtrToStringUni(v.p); PropVariantClear(ref v); }
        list.Add(id + "|" + (id == def ? "1" : "0") + "|" + name);
      }
    } catch { }
    return list.ToArray();
  }
  // for every role (games, media, calls), so it matches choosing it in Windows' settings
  public static bool SetAudioDefault(string id) {
    try { var p = (IPolicyConfig)new PolicyConfigClient(); for (int r = 0; r < 3; r++) Marshal.ThrowExceptionForHR(p.SetDefaultEndpoint(id, r)); cached = null; return true; }
    catch { return false; }
  }

  // screens, as Win+P sets them: 1 this screen only, 2 duplicate, 4 extend, 8 second screen only, 0 unknown
  [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
  [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint paths, IntPtr p, ref uint modes, IntPtr m, out int topology);
  [DllImport("user32.dll")] static extern int SetDisplayConfig(uint paths, IntPtr p, uint modes, IntPtr m, uint flags);
  public static int DisplayMode() {
    uint np, nm; if (GetDisplayConfigBufferSizes(4, out np, out nm) != 0) return 0;   // 4: the saved layout, which carries the mode
    IntPtr p = Marshal.AllocHGlobal((int)np * 72 + 72), m = Marshal.AllocHGlobal((int)nm * 64 + 64);
    try { int t; return QueryDisplayConfig(4, ref np, p, ref nm, m, out t) == 0 ? t : 0; } finally { Marshal.FreeHGlobal(p); Marshal.FreeHGlobal(m); }
  }
  // the main screen at its current size, moved to the rate asked for (0: the fastest it offers); the rate in use after, or -1 when it has no such rate
  [DllImport("user32.dll", EntryPoint = "EnumDisplaySettingsW", CharSet = CharSet.Unicode)] static extern bool EnumModes(string device, int mode, byte[] d);
  [DllImport("user32.dll", EntryPoint = "ChangeDisplaySettingsExW", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string device, byte[] d, IntPtr h, uint flags, IntPtr p);
  public static int SetRefresh(int want) {
    var cur = new byte[220]; cur[68] = 220;   // a DEVMODE: which fields to apply at 72, width at 172, height at 176, rate at 184
    if (!EnumModes(null, -1, cur)) return -1;
    int w = BitConverter.ToInt32(cur, 172), h = BitConverter.ToInt32(cur, 176), hz = BitConverter.ToInt32(cur, 184), best = hz;
    for (int i = 0; ; i++) {
      var d = new byte[220]; d[68] = 220; if (!EnumModes(null, i, d)) break;
      int r = BitConverter.ToInt32(d, 184);
      if (BitConverter.ToInt32(d, 172) == w && BitConverter.ToInt32(d, 176) == h && (want > 0 ? r == want : r > best)) best = r;
    }
    if (want > 0 && best != want) return -1;
    if (best == hz) return hz;
    BitConverter.GetBytes(best).CopyTo(cur, 184); BitConverter.GetBytes(0x400000).CopyTo(cur, 72);   // only the rate changes
    return ChangeDisplaySettingsEx(null, cur, IntPtr.Zero, 1, IntPtr.Zero) == 0 ? best : -1;   // 1: kept after a restart
  }
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, int id);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  // asks every program it may touch to hand back memory it isn't using right now; how many did
  public static int TrimAll() {
    int n = 0;
    foreach (var p in System.Diagnostics.Process.GetProcesses()) using (p) {
      var h = OpenProcess(0x0500, false, p.Id); if (h == IntPtr.Zero) continue;   // query and set quota
      try { if (EmptyWorkingSet(h)) n++; } finally { CloseHandle(h); }
    }
    return n;
  }
  public static bool SetDisplayMode(int mode) { return (mode == 1 || mode == 2 || mode == 4 || mode == 8) && SetDisplayConfig(0, IntPtr.Zero, 0, IntPtr.Zero, 0x80 | (uint)mode) == 0; }   // 0x80: apply

  [DllImport("user32.dll")] public static extern bool LockWorkStation();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, UIntPtr w, string l, uint flags, uint timeout, out UIntPtr r);
  // tells open windows the light/dark setting changed, so they repaint without a sign-out
  public static void BroadcastTheme() { UIntPtr r; SendMessageTimeout(new IntPtr(0xffff), 0x1A, UIntPtr.Zero, "ImmersiveColorSet", 2, 1000, out r); }
}

// window helpers for the island and the dock
public static class IslandWin {
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO i);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO { public int cb; public RECT mon, work; public uint flags; }
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT p, uint f);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
  // what the front window at this point does to its screen: 0 = nothing (or no window), 1 = maximised, 2 = fullscreen (game, video)
  public static int Cover(int x, int y) {
    var at = new POINT(); at.X = x; at.Y = y;
    var mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(mi); if (!GetMonitorInfo(MonitorFromPoint(at, 2), ref mi)) return 0;
    RECT s = mi.mon; int cover = 0;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!IsWindowVisible(h) || IsIconic(h) || (GetWindowLong(h, -20) & 0x080000A0) != 0) return true;   // overlays: tool, click-through or no-focus windows
      RECT r; if (!GetWindowRect(h, out r) || x < r.L || x >= r.R || y < r.T || y >= r.B) return true;
      int cloaked; if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
      var sb = new StringBuilder(64); GetClassName(h, sb, 64); string c = sb.ToString();
      if (c == "Progman" || c == "WorkerW") return false;   // the desktop
      if ((GetWindowLong(h, -16) & 0x01000000) != 0) cover = 1;
      else if (r.L <= s.L && r.T <= s.T && r.R >= s.R && r.B >= s.B) cover = 2;
      return false;
    }, IntPtr.Zero);
    return cover;
  }
  [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateDC(string driver, string device, string output, IntPtr mode);
  [DllImport("gdi32.dll")] static extern int GetDeviceCaps(IntPtr dc, int i);
  [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
  public static int RefreshRate(string device) { IntPtr dc = CreateDC(null, device, null, IntPtr.Zero); if (dc == IntPtr.Zero) return 0; int hz = GetDeviceCaps(dc, 116); DeleteDC(dc); return hz; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct SCREENINFO { public int cb; public RECT mon, work; public uint flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string device; }
  delegate bool ScreenProc(IntPtr m, IntPtr dc, IntPtr r, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, ScreenProc f, IntPtr l);
  [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW", CharSet = CharSet.Unicode)] static extern bool GetScreenInfo(IntPtr m, ref SCREENINFO i);
  [DllImport("user32.dll", EntryPoint = "EnumDisplaySettingsW", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string device, int mode, byte[] d);
  // every screen as "left,top,width,height,is the main one,its real width in pixels". The real width is another one than Windows tells this program
  // when the screen has another scale than the main screen had at the start
  public static string[] Screens() {
    var all = new System.Collections.Generic.List<string>();
    EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr m, IntPtr dc, IntPtr r, IntPtr l) {
      var i = new SCREENINFO(); i.cb = Marshal.SizeOf(i); if (!GetScreenInfo(m, ref i)) return true;
      int width = i.mon.R - i.mon.L; var d = new byte[220]; d[68] = 220;   // a DEVMODE: its size is at 68, the width at 172
      int real = EnumDisplaySettings(i.device, -1, d) ? BitConverter.ToInt32(d, 172) : width;
      all.Add(i.mon.L + "," + i.mon.T + "," + width + "," + (i.mon.B - i.mon.T) + "," + (i.flags & 1) + "," + real); return true;
    }, IntPtr.Zero);
    return all.ToArray();
  }
  // a see-through window drawn by the graphics card; WPF's own (AllowsTransparency) copies every frame through main memory
  [DllImport("dwmapi.dll")] static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref RECT margins);
  public static void Glass(IntPtr h) { var m = new RECT(); m.L = m.T = m.R = m.B = -1; DwmExtendFrameIntoClientArea(h, ref m); }
  // the part of the window that exists, for drawing and for clicks; all zero = none
  [DllImport("user32.dll")] static extern int SetWindowRgn(IntPtr h, IntPtr rgn, bool redraw);
  [DllImport("gdi32.dll")] static extern IntPtr CreateRectRgn(int l, int t, int r, int b);
  public static void Shape(IntPtr h, int l, int t, int r, int b) { SetWindowRgn(h, CreateRectRgn(l, t, r, b), true); }   // Windows owns the region afterwards
  // two rectangles together, e.g. the dock's halves with the gap between them left out
  [DllImport("gdi32.dll")] static extern int CombineRgn(IntPtr dest, IntPtr a, IntPtr b, int mode);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
  public static void Shape2(IntPtr h, int l1, int t1, int r1, int b1, int l2, int t2, int r2, int b2) {
    IntPtr a = CreateRectRgn(l1, t1, r1, b1), b = CreateRectRgn(l2, t2, r2, b2);
    CombineRgn(a, a, b, 2); DeleteObject(b); SetWindowRgn(h, a, true);   // 2: either
  }
  // tool window (not in Alt+Tab) that never takes focus from what you are typing in
  public static void MakeToolWindow(IntPtr h) { SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x80 | 0x08000000); }
  // the reply box needs keyboard focus, so the island may take focus only while it is open
  public static void SetActivatable(IntPtr h, bool on) { int s = GetWindowLong(h, -20); SetWindowLong(h, -20, on ? (s & ~0x08000000) : (s | 0x08000000)); }
}

// the shortcut that opens the island's ask box; on its own thread, the island looks at Presses
public static class AskKey {
  [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr h; public uint m; public IntPtr w, l; public uint time; public int x, y; }
  [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint key);
  [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
  [DllImport("user32.dll")] static extern int GetMessage(out MSG m, IntPtr h, uint a, uint b);
  [DllImport("user32.dll")] static extern bool PeekMessage(out MSG m, IntPtr h, uint a, uint b, uint remove);
  [DllImport("user32.dll")] static extern bool PostThreadMessage(uint thread, uint m, IntPtr w, IntPtr l);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  public static volatile int Presses; public static volatile string Name = "";
  static volatile uint thread; static bool enabled = true;
  static readonly string[] names = { "Alt+Space", "Ctrl+Shift+Space", "Ctrl+Alt+Space" }; static readonly uint[] mods = { 1, 6, 3 };
  static void Register() { for (int i = 0; i < names.Length; i++) if (RegisterHotKey(IntPtr.Zero, 1, mods[i] | 0x4000, 0x20)) { Name = names[i]; return; } Name = ""; }   // the first one no other app has taken
  public static void Start() {
    var t = new System.Threading.Thread(delegate() {
      MSG m; PeekMessage(out m, IntPtr.Zero, 0, 0, 0); Register(); thread = GetCurrentThreadId();
      while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) {
        if (m.m == 0x312) Presses++;
        else if (m.m == 0x8001) { UnregisterHotKey(IntPtr.Zero, 1); if (m.w != IntPtr.Zero) Register(); }
      }
    }); t.IsBackground = true; t.Start();
  }
  // off while a game fills the screen, so the game gets the keys
  public static void Enable(bool on) { if (on != enabled && thread != 0 && PostThreadMessage(thread, 0x8001, new IntPtr(on ? 1 : 0), IntPtr.Zero)) enabled = on; }
}

// how loud five bands (bass to treble) of what the speakers play are, 0 to 1. It listens to the PC's own output, never the microphone, and keeps nothing.
public static class SoundBars {
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class Devices { }
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IDevices { void _0(); [PreserveSig] int GetDefault(int flow, int role, out IDevice d); }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IDevice { [PreserveSig] int Activate(ref Guid id, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); void _1(); [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); }
  [Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IClient {
    [PreserveSig] int Initialize(int share, int flags, long buffer, long period, IntPtr format, IntPtr session);
    void _1(); void _2(); void _3(); void _4();
    [PreserveSig] int GetMixFormat(out IntPtr format); void _6();
    [PreserveSig] int Start(); [PreserveSig] int Stop(); void _9(); void _10();
    [PreserveSig] int GetService(ref Guid id, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  }
  [Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ICapture {
    [PreserveSig] int GetBuffer(out IntPtr data, out uint frames, out uint flags, out long pos, out long time);
    [PreserveSig] int ReleaseBuffer(uint frames); [PreserveSig] int GetNextPacketSize(out uint frames);
  }
  public static readonly float[] Levels = new float[5];
  public static volatile bool Running; static volatile bool wanted, switched; static DateTime failedAt;
  // which output plays the sound now: headphones, speakers, a monitor...
  public static string Output() { IDevice d; string s; return ((IDevices)new Devices()).GetDefault(0, 1, out d) == 0 && d.GetId(out s) == 0 ? s : ""; }
  // call as often as you like; after a failure (no speakers, unusual sound format) it tries again every 10 s
  public static void Start() {
    wanted = true; if (Running || (DateTime.UtcNow - failedAt).TotalSeconds < 10) return;
    Running = true; var t = new System.Threading.Thread(delegate() { switched = false; try { Listen(); } catch { } if (wanted && !switched) failedAt = DateTime.UtcNow; Array.Clear(Levels, 0, 5); Running = false; }); t.IsBackground = true; t.Start();
  }
  public static void Stop() { wanted = false; }
  static void Listen() {
    IDevice d; object o; string here; if (((IDevices)new Devices()).GetDefault(0, 1, out d) != 0 || d.GetId(out here) != 0) return;
    Guid id = typeof(IClient).GUID; if (d.Activate(ref id, 23, IntPtr.Zero, out o) != 0) return;
    var c = (IClient)o; IntPtr f; if (c.GetMixFormat(out f) != 0) return;
    int channels = Marshal.ReadInt16(f, 2), rate = Marshal.ReadInt32(f, 4), bits = Marshal.ReadInt16(f, 14), tag = (ushort)Marshal.ReadInt16(f, 0);
    if (bits != 32 || !(tag == 3 || (tag == 0xFFFE && Marshal.ReadInt32(f, 24) == 3))) { Marshal.FreeCoTaskMem(f); return; }   // Windows mixes in 32-bit float
    int hr = c.Initialize(0, 0x20000, 2000000, 0, f, IntPtr.Zero); Marshal.FreeCoTaskMem(f); if (hr != 0) return;   // loopback: what is being played
    id = typeof(ICapture).GUID; if (c.GetService(ref id, out o) != 0) return;
    var cap = (ICapture)o; if (c.Start() != 0) return;
    double[] edge = { 160, 450, 1200, 3500 }, k = new double[4], low = new double[4], sum = new double[5]; double loudest = 0.02; float[] buf = new float[0]; int tick = 0;
    for (int i = 0; i < 4; i++) k[i] = 1 - Math.Exp(-2 * Math.PI * edge[i] / rate);
    try {
      while (wanted) {
        System.Threading.Thread.Sleep(25); Array.Clear(sum, 0, 5);
        if (++tick % 40 == 0 && Output() != here) { switched = true; return; }   // another output was picked: Windows keeps the old one going silently, so start again on the new one
        int n = 0; uint frames;
        while ((hr = cap.GetNextPacketSize(out frames)) == 0 && frames > 0) {
          IntPtr data; uint flags; long a, b; if (cap.GetBuffer(out data, out frames, out flags, out a, out b) != 0) return;
          if ((flags & 2) == 0) {   // 2 = silence
            int len = (int)frames * channels; if (buf.Length < len) buf = new float[len]; Marshal.Copy(data, buf, 0, len);
            for (int i = 0; i < len; i += channels) {
              double x = channels > 1 ? (buf[i] + buf[i + 1]) / 2 : buf[i], below = 0;
              for (int j = 0; j < 4; j++) { low[j] += k[j] * (x - low[j]); double band = low[j] - below; sum[j] += band * band; below = low[j]; }
              sum[4] += (x - below) * (x - below);
            }
          }
          n += (int)frames; cap.ReleaseBuffer(frames);
        }
        if (hr != 0) return;   // the speakers changed; started again on the next call
        double top = 0; for (int j = 0; j < 5; j++) { sum[j] = n > 0 ? Math.Sqrt(sum[j] / n) : 0; top = Math.Max(top, sum[j]); }
        loudest = Math.Max(0.004, Math.Max(top, loudest * 0.995));   // follows the song's own loudness
        for (int j = 0; j < 5; j++) Levels[j] = (float)Math.Max(Math.Min(1, Math.Sqrt(sum[j] / loudest)), Levels[j] * 0.8);   // up at once, down gently
      }
    } finally { c.Stop(); Marshal.ReleaseComObject(c); }
  }
}

// unread email in a Gmail inbox, over IMAP. The inbox is opened with EXAMINE (read-only) and only senders and subjects are fetched, so nothing can be changed or marked as read.
public class MailItem { public string Id, Thread, From, Subject; public DateTime At; public bool Quote; }
public static class DeskMail {
  static readonly Encoding Raw = Encoding.GetEncoding(28591);   // one character per byte
  class Reply { public string Line; public System.Collections.Generic.List<string> Parts = new System.Collections.Generic.List<string>(); }   // Parts: the {n} blocks, kept apart so text in an email can't pass for the server's own words

  public static MailItem[] Unread(string user, string password, int max) {
    using (var tcp = new System.Net.Sockets.TcpClient()) {
      if (!tcp.ConnectAsync("imap.gmail.com", 993).Wait(10000)) throw new TimeoutException("Gmail didn't answer");
      tcp.ReceiveTimeout = tcp.SendTimeout = 15000;
      using (var tls = new System.Net.Security.SslStream(tcp.GetStream())) {
        tls.AuthenticateAsClient("imap.gmail.com", null, System.Security.Authentication.SslProtocols.Tls12, true);   // checks the certificate too
        return Unread(tls, tls, user, password, max);
      }
    }
  }
  public static MailItem[] Unread(System.IO.Stream input, System.IO.Stream output, string user, string password, int max) {
    var s = new System.IO.BufferedStream(input); int n = 0;
    Read(s);   // greeting
    try { Ask(s, output, ref n, "LOGIN " + Quoted(user) + " " + Quoted(password.Replace(" ", ""))); }
    catch (InvalidOperationException e) { throw new UnauthorizedAccessException(e.Message); }
    Ask(s, output, ref n, "EXAMINE INBOX");
    string ids = "";
    foreach (var r in Ask(s, output, ref n, "UID SEARCH X-GM-RAW \"is:unread newer_than:7d -category:promotions -category:social\"")) if (r.Line.StartsWith("* SEARCH")) ids += r.Line.Substring(8);
    string[] all = ids.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
    var list = new System.Collections.Generic.List<MailItem>();
    if (all.Length > 0) {
      int take = Math.Min(max, all.Length);
      foreach (var r in Ask(s, output, ref n, "UID FETCH " + string.Join(",", all, all.Length - take, take) + " (X-GM-THRID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])")) {
        var id = System.Text.RegularExpressions.Regex.Match(r.Line, @"\bUID (\d+)"); var th = System.Text.RegularExpressions.Regex.Match(r.Line, @"X-GM-THRID (\d+)");
        if (!id.Success || !th.Success || r.Parts.Count == 0) continue;
        var m = new MailItem { Id = id.Groups[1].Value, Thread = ulong.Parse(th.Groups[1].Value).ToString("x"), At = DateTime.Now };
        var d = System.Text.RegularExpressions.Regex.Match(r.Line, "INTERNALDATE \" ?([^\"]+) ([+-]\\d\\d)(\\d\\d)\""); DateTimeOffset at;
        if (d.Success && DateTimeOffset.TryParseExact(d.Groups[1].Value + " " + d.Groups[2].Value + ":" + d.Groups[3].Value, "d-MMM-yyyy HH:mm:ss zzz", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out at)) m.At = at.LocalDateTime;
        string from = Header(r.Parts[0], "From"); var name = System.Text.RegularExpressions.Regex.Match(from, "^\\s*\"?(.*?)\"?\\s*<([^<>]*)>\\s*$");
        m.From = name.Success ? (name.Groups[1].Value.Length > 0 ? name.Groups[1].Value : name.Groups[2].Value) : from;
        m.Subject = Header(r.Parts[0], "Subject"); if (m.Subject.Length == 0) m.Subject = "(no subject)";
        m.Quote = IsQuote(m.Subject); list.Add(m);
      }
    }
    try { Ask(s, output, ref n, "LOGOUT"); } catch (Exception) { }   // the list is already here
    return list.ToArray();
  }
  public static bool IsQuote(string subject) { return System.Text.RegularExpressions.Regex.IsMatch(subject, @"\b(rf[qp]s?|quot(e|es|ation|ations)|enquir(y|ies)|inquir(y|ies)|tenders?|price list|best price)\b", System.Text.RegularExpressions.RegexOptions.IgnoreCase); }

  static string Quoted(string t) { if (t.IndexOfAny(new[] { '\r', '\n', '\0' }) >= 0) throw new ArgumentException("not allowed in a login"); return "\"" + t.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; }
  static System.Collections.Generic.List<Reply> Ask(System.IO.Stream s, System.IO.Stream output, ref int n, string command) {
    string tag = "a" + (++n); byte[] b = Encoding.UTF8.GetBytes(tag + " " + command + "\r\n"); output.Write(b, 0, b.Length); output.Flush();
    var got = new System.Collections.Generic.List<Reply>();
    while (true) {
      var r = Read(s);
      if (!r.Line.StartsWith(tag + " ")) { got.Add(r); continue; }
      if (r.Line.StartsWith(tag + " OK")) return got;
      throw new InvalidOperationException(r.Line.Substring(tag.Length + 1));
    }
  }
  static Reply Read(System.IO.Stream s) {
    var r = new Reply(); var line = new StringBuilder();
    while (true) {
      int start = line.Length, c;
      while ((c = s.ReadByte()) != '\n') { if (c < 0) throw new System.IO.EndOfStreamException("Gmail closed the connection"); if (c != '\r') line.Append((char)c); if (line.Length > 1000000) throw new System.IO.InvalidDataException("reply too long"); }
      var m = System.Text.RegularExpressions.Regex.Match(line.ToString(start, line.Length - start), @"\{(\d{1,6})\}$");
      if (!m.Success) { r.Line = line.ToString(); return r; }
      var b = new byte[int.Parse(m.Groups[1].Value)]; int at = 0;
      while (at < b.Length) { int k = s.Read(b, at, b.Length - at); if (k <= 0) throw new System.IO.EndOfStreamException("Gmail closed the connection"); at += k; }
      r.Parts.Add(Raw.GetString(b));
    }
  }
  static string Header(string headers, string name) {
    var m = System.Text.RegularExpressions.Regex.Match(headers, "^" + name + ":[ \\t]*((?:.|\\n[ \\t])*)", System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.Multiline);
    string v = Encoding.UTF8.GetString(Raw.GetBytes(m.Groups[1].Value.Replace("\r", "").Replace("\n", "")));
    v = System.Text.RegularExpressions.Regex.Replace(v, @"(\?=)\s+(=\?)", "$1$2");   // a long subject comes in several coded pieces
    v = System.Text.RegularExpressions.Regex.Replace(v, @"(=\?([^?*]+)(?:\*[^?]*)?\?([bBqQ])\?([^?]*)\?=)+", delegate(System.Text.RegularExpressions.Match w) {
      // pieces are joined as bytes: a letter may be split over two of them
      var bytes = new System.Collections.Generic.List<byte>();
      try {
        for (int i = 0; i < w.Groups[4].Captures.Count; i++) {
          string t = w.Groups[4].Captures[i].Value;
          if (w.Groups[3].Captures[i].Value.ToLower() == "b") { bytes.AddRange(Convert.FromBase64String(t)); continue; }
          for (int k = 0; k < t.Length; k++) { if (t[k] == '=' && k + 2 < t.Length) { bytes.Add(Convert.ToByte(t.Substring(k + 1, 2), 16)); k += 2; } else bytes.Add((byte)(t[k] == '_' ? ' ' : t[k])); }
        }
        return Encoding.GetEncoding(w.Groups[2].Captures[0].Value).GetString(bytes.ToArray());
      } catch (Exception) { return w.Value; }
    });
    return System.Text.RegularExpressions.Regex.Replace(v, @"[\p{Cc}\p{Cf}\s]+", " ").Trim();   // also drops marks that can turn text around
  }
}

// Short interface sounds, made here as tones so nothing is downloaded. One switch turns them all off.
public static class DeskSfx {
  public static bool On = true;
  static readonly System.Collections.Generic.Dictionary<string, System.Media.SoundPlayer> cache = new System.Collections.Generic.Dictionary<string, System.Media.SoundPlayer>();
  public static void Play(string name) {
    if (!On) return;
    try {
      System.Media.SoundPlayer p;
      lock (cache) {
        if (!cache.TryGetValue(name, out p)) { byte[] w = Make(name); if (w == null) return; p = new System.Media.SoundPlayer(new System.IO.MemoryStream(w)); p.Load(); cache[name] = p; }
      }
      p.Play();   // returns at once; a new sound cuts off the one before
    } catch { }
  }
  // each tone: start Hz, end Hz, length ms, delay ms
  public static byte[] Make(string name) {
    double[][] t;
    switch (name) {
      case "pop":   t = new[] { new[] { 520.0, 860, 60, 0 } }; break;                                  // something opens
      case "tick":  t = new[] { new[] { 1900.0, 1700, 18, 0 } }; break;                                // a choice is made
      case "close": t = new[] { new[] { 640.0, 380, 80, 0 } }; break;                                  // something goes away
      case "ok":    t = new[] { new[] { 880.0, 880, 90, 0 }, new[] { 1318.5, 1318.5, 160, 70 } }; break;  // allowed, sent
      case "chime": t = new[] { new[] { 1318.5, 1318.5, 240, 0 }, new[] { 1760.0, 1760, 360, 120 } }; break;  // something needs you
      default: return null;
    }
    const int rate = 44100; int len = 0;
    foreach (var x in t) len = Math.Max(len, (int)((x[2] + x[3]) * rate / 1000));
    var s = new double[len];
    foreach (var x in t) {
      int n = (int)(x[2] * rate / 1000), off = (int)(x[3] * rate / 1000); double ph = 0;
      for (int i = 0; i < n; i++) {
        double k = (double)i / n; ph += 2 * Math.PI * (x[0] + (x[1] - x[0]) * k) / rate;
        double env = Math.Min(1, i / (rate * 0.003)) * Math.Pow(1 - k, 3);   // 3 ms rise so it doesn't click, then a soft fall
        s[off + i] += 0.2 * env * (Math.Sin(ph) + 0.2 * Math.Sin(2 * ph));
      }
    }
    var ms = new System.IO.MemoryStream(); var w = new System.IO.BinaryWriter(ms);
    w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + len * 2); w.Write(Encoding.ASCII.GetBytes("WAVEfmt ")); w.Write(16);
    w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
    w.Write(Encoding.ASCII.GetBytes("data")); w.Write(len * 2);
    foreach (var v in s) w.Write((short)(Math.Max(-1.0, Math.Min(1.0, v)) * 32767));
    w.Flush(); return ms.ToArray();
  }
}

// Types into another program's console without bringing its window forward. It detaches this process
// from its own console first, so it is only called from a short helper process, never from DeskHub itself.
public static class DeskConsole {
  [DllImport("kernel32.dll")] static extern bool FreeConsole();
  [DllImport("kernel32.dll")] static extern bool AttachConsole(uint pid);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr tmpl);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool WriteConsoleInputW(IntPtr h, ConRec[] recs, uint n, out uint written);
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct ConKey { public int down; public ushort repeat, vk, scan; public char ch; public uint state; }
  [StructLayout(LayoutKind.Explicit, CharSet = CharSet.Unicode)] struct ConRec { [FieldOffset(0)] public ushort type; [FieldOffset(4)] public ConKey key; }
  static ConRec Rec(char c, ushort vk, bool down) { var r = new ConRec(); r.type = 1; r.key.down = down ? 1 : 0; r.key.repeat = 1; r.key.vk = vk; r.key.ch = c; return r; }
  static bool Write(IntPtr h, System.Collections.Generic.List<ConRec> l) { uint w; return l.Count == 0 || (WriteConsoleInputW(h, l.ToArray(), (uint)l.Count, out w) && w == l.Count); }
  // text, then after a pause the key vk (13 Enter, 27 Esc, 0 none): sent apart, so the app sees typing and then a separate keypress
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern uint GetConsoleTitleW(StringBuilder b, uint n);
  // the console's title, which Windows Terminal shows as the name of its tab
  public static string Title(int pid) { FreeConsole(); if (!AttachConsole((uint)pid)) return ""; var b = new StringBuilder(1024); GetConsoleTitleW(b, 1024); FreeConsole(); return b.ToString(); }
  public static bool Send(int pid, string text, int vk) {
    FreeConsole();
    if (!AttachConsole((uint)pid)) return false;
    IntPtr h = CreateFileW("CONIN$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h == new IntPtr(-1)) return false;
    try {
      var l = new System.Collections.Generic.List<ConRec>();
      foreach (char c in text ?? "") { l.Add(Rec(c, 0, true)); l.Add(Rec(c, 0, false)); }
      if (!Write(h, l)) return false;
      if (vk == 0) return true;
      System.Threading.Thread.Sleep(l.Count > 0 ? 200 : 0);
      l.Clear(); char k = vk == 13 ? '\r' : vk == 27 ? (char)27 : '\0'; l.Add(Rec(k, (ushort)vk, true)); l.Add(Rec(k, (ushort)vk, false));
      return Write(h, l);
    } finally { CloseHandle(h); }
  }
}