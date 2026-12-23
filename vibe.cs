using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Globalization;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

// Vibe mode: while music plays, a moving picture in the album's colours between the wallpaper and the desktop icons. The wallpaper itself is never
// changed: closing the island, or a crash, leaves it as it was. One shader on the graphics card draws both screens as one, from a thread of its own.
public static class Vibe {
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr h; public uint m; public IntPtr w, l; public uint time; public int x, y; }
  [StructLayout(LayoutKind.Sequential)] struct SWAPCHAIN { public int W, H, RateN, RateD, Format, Order, Scaling, Samples, Quality, Usage, Buffers; public IntPtr Window; public int Windowed, Effect, Flags; }
  [StructLayout(LayoutKind.Sequential)] struct BUFFER { public int Size, Usage, Bind, Cpu, Misc, Stride; }
  [StructLayout(LayoutKind.Sequential)] struct VIEWPORT { public float X, Y, W, H, Near, Far; }
  [StructLayout(LayoutKind.Sequential)] struct TEXTURE { public int W, H, Mips, Count, Format, Samples, Quality, Usage, Bind, Cpu, Misc; }
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string t);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p, IntPtr after, string c, string t);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr r);
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateWindowEx(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr p);
  [DllImport("user32.dll")] static extern bool DestroyWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint flags);
  [DllImport("user32.dll")] static extern bool SetLayeredWindowAttributes(IntPtr h, uint key, byte alpha, uint flags);
  [DllImport("user32.dll")] static extern bool PeekMessage(out MSG m, IntPtr h, uint a, uint b, uint remove);
  [DllImport("user32.dll")] static extern IntPtr DispatchMessage(ref MSG m);
  [DllImport("d3d11.dll")] static extern int D3D11CreateDeviceAndSwapChain(IntPtr adapter, int driver, IntPtr software, uint flags, IntPtr levels, uint count, uint sdk, ref SWAPCHAIN d, out IntPtr chain, out IntPtr device, IntPtr level, out IntPtr context);
  [DllImport("d3dcompiler_47.dll", CharSet = CharSet.Ansi)] static extern int D3DCompile(byte[] src, IntPtr size, string name, IntPtr defines, IntPtr include, string entry, string target, uint f1, uint f2, out IntPtr code, out IntPtr errors);

  // Direct3D objects are called through their function tables
  delegate IntPtr BlobPointer(IntPtr o); delegate int MakeBuffer(IntPtr o, ref BUFFER d, IntPtr data, out IntPtr b); delegate int MakeView(IntPtr o, IntPtr res, IntPtr d, out IntPtr v);
  delegate int MakeShader(IntPtr o, IntPtr code, IntPtr size, IntPtr link, out IntPtr s); delegate void SetShader(IntPtr o, IntPtr s, IntPtr inst, uint n); delegate void SetConstants(IntPtr o, uint slot, uint n, ref IntPtr b);
  delegate void Draw(IntPtr o, uint n, uint start); delegate void SetShape(IntPtr o, int shape); delegate void SetTarget(IntPtr o, uint n, ref IntPtr v, IntPtr depth); delegate void SetViewport(IntPtr o, uint n, ref VIEWPORT v);
  delegate void Update(IntPtr o, IntPtr res, uint sub, IntPtr box, float[] data, uint row, uint depth); delegate int Present(IntPtr o, uint sync, uint flags); delegate int GetBuffer(IntPtr o, uint i, ref Guid id, out IntPtr t);
  delegate int MakeTexture(IntPtr o, ref TEXTURE d, IntPtr data, out IntPtr t); delegate void SetTextures(IntPtr o, uint slot, uint n, IntPtr[] v); delegate void Upload(IntPtr o, IntPtr res, uint sub, IntPtr box, byte[] data, uint row, uint depth);
  static T Call<T>(IntPtr o, int slot) { return (T)(object)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(o), slot * IntPtr.Size), typeof(T)); }
  static void Check(int hr, string what) { if (hr < 0) throw new Exception(what + " failed (0x" + hr.ToString("X8") + ")"); }

  const string Shader = @"
cbuffer C : register(b0) { float2 size; float time, middle; float4 low; float4 high; float4 colour; float4 words; };   // low: bass to high-mid; high: treble, loudness, flow; words: the middle of each screen, how far the new line has come in
Texture2D was : register(t0); Texture2D now : register(t1);   // the last lyric line and this one, as white text
float4 VS(uint i : SV_VertexID) : SV_Position { return float4(i == 1 ? 3 : -1, i == 2 ? -3 : 1, 0, 1); }
float hash(float2 p) { p = frac(p * float2(123.34, 345.45)); p += dot(p, p + 34.345); return frac(p.x * p.y); }
float noise(float2 p) { float2 i = floor(p), f = frac(p); f = f * f * (3 - 2 * f); return lerp(lerp(hash(i), hash(i + float2(1, 0)), f.x), lerp(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y); }
float cloud(float2 p) { return noise(p) * .55 + noise(p * 2.03 + 7.1) * .3 + noise(p * 4.01 + 3.7) * .15; }
float3 turn(float3 c, float a) { float3 k = 0.57735; float s, o; sincos(a, s, o); return saturate(c * o + cross(k, c) * s + k * dot(k, c) * (1 - o)); }   // hue
float band(float f) { f = saturate(f) * 4; float b[5] = { low.x, low.y, low.z, low.w, high.x }; int i = min(3, (int)f); return lerp(b[i], b[i + 1], smoothstep(0, 1, f - i)); }
float4 PS(float4 at : SV_Position) : SV_Target {
  at.xy /= .75;   // back to screen pixels (Res in Play)
  float2 p = float2(at.x - middle, at.y - size.y * .5) / size.y; float flow = high.z, bass = low.x;
  p *= 1 - .035 * bass;   // the whole picture breathes with the bass
  float3 main = saturate(lerp(dot(colour.rgb, float3(.3, .59, .11)), colour.rgb, 1.9)), warm = turn(main, .75), cool = turn(main, -.85);
  float2 q = float2(cloud(p * 1.1 + float2(flow * .11, flow * .05)), cloud(p * 1.1 + float2(4.2 - flow * .07, 1.3 + flow * .09)));
  float a = cloud(p * 1.3 + q * 2.1 + flow * .06), b = cloud(p * .9 - q * 1.7 + 9 - flow * .05);
  float3 c = main * .3;
  c = lerp(c, main * .85, smoothstep(.32, .78, a)); c = lerp(c, cool * .8, smoothstep(.45, .85, b) * .75); c = lerp(c, warm, smoothstep(.55, .9, q.x * a * 1.9) * .6);
  c *= .78 + .3 * bass * smoothstep(1.3, 0, length(p)) + .12 * high.y;
  // sparks that light up with the treble
  float2 g = float2(at.x, at.y + flow * 14) / 64; float2 cell = floor(g); float r = hash(cell + 3.3);
  if (r > .82) { float2 o = frac(g) - .5 - (float2(hash(cell), hash(cell + 9.1)) - .5) * .7; c += (warm + 1) * .5 * smoothstep(.05, 0, length(o)) * (.12 + .9 * high.x) * (.5 + .5 * sin(time * (1 + r * 3) + r * 90)); }
  // bars from the bottom edge, bass where the screens meet, treble at the far ends
  float step = 34, x = abs(at.x - middle), n = floor(x / step), l = band(n * step / max(middle, size.x - middle));
  float h = 10 + size.y * .34 * l * (.45 + .75 * noise(float2(n * 1.7, time * 2.2))), w = 10;
  float2 d = float2(abs(x - (n + .5) * step), size.y - at.y); float e = d.y > h - w ? length(float2(d.x, d.y - (h - w))) - w : d.x - w;
  c = lerp(c, lerp(warm, 1, .55), saturate(.5 - e) * (.22 + .5 * saturate(d.y / h))); c += warm * .10 * exp(-max(e, 0) * .09) * l;
  // the lyric, centred on each screen so the bezel never cuts a word, and high up where windows seldom cover it
  float tw, th; now.GetDimensions(tw, th); float2 tx = float2(at.x - (abs(at.x - words.x) < abs(at.x - words.y) ? words.x : words.y) + tw / 2, at.y - size.y * .18 + th / 2);
  if (all(tx > 14) && all(tx < float2(tw, th) - 30)) {
    float m = words.z; int3 a = int3(tx.x, tx.y + 14 * m, 0), b = int3(tx.x, tx.y - 14 * (1 - m), 0); float shade = 0;
    [unroll] for (int i = 0; i < 12; i++) { float2 o; sincos(i * 2.4, o.y, o.x); int3 s = int3(o * (3 + i * .8), 0); shade += lerp(was.Load(a + s).a, now.Load(b + s).a, m) / 12; }
    c = lerp(c * (1 - .6 * shade), 1, lerp(was.Load(a).a * (1 - m), now.Load(b).a * m, m));
  }
  return float4(saturate(c + (hash(at.xy + frac(time)) - .5) / 200), 1);   // a little grain, so the soft colours show no steps
}";

  static readonly object gate = new object(); static Thread thread; static volatile bool wanted; static DateTime failedAt; static float[] levels; static float[] target = { .45f, .3f, .9f }; static int middle; static int[] centres = { 0 };
  public static volatile string Line = "";   // the lyric to show; empty for none
  public static string Error = ""; public static long Frames;
  public static bool Running { get { return thread != null; } }
  // call as often as you like. bands: five live loudness values; joint: where the screens meet, screens: the middle of each, in screen pixels
  public static void Show(float[] bands, int r, int g, int b, int joint, int[] screens) {
    lock (gate) {
      levels = bands; target = new[] { r / 255f, g / 255f, b / 255f }; middle = joint; centres = screens; wanted = true;
      if (thread != null || (DateTime.UtcNow - failedAt).TotalSeconds < 30) return;
      thread = new Thread(Run); thread.IsBackground = true; thread.SetApartmentState(ApartmentState.STA); thread.Start();   // drawing text needs STA
    }
  }
  public static void Hide() { wanted = false; }
  static void Run() { try { Play(); } catch (Exception e) { Error = e.Message; failedAt = DateTime.UtcNow; } lock (gate) thread = null; }

  // behind the icons: a child of the desktop, under the icon layer. Windows 11 24H2 and later keep both layers in Progman, older ones in separate windows
  static IntPtr Desktop(out IntPtr icons) {
    IntPtr man = FindWindow("Progman", null), r; SendMessageTimeout(man, 0x052C, new IntPtr(0xD), new IntPtr(1), 0, 1000, out r);   // splits the wallpaper from the icons
    icons = FindWindowEx(man, IntPtr.Zero, "SHELLDLL_DefView", null);
    if (icons != IntPtr.Zero && FindWindowEx(man, IntPtr.Zero, "WorkerW", null) != IntPtr.Zero) return man;
    IntPtr behind = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr l) { if (FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null) == IntPtr.Zero) return true; behind = FindWindowEx(IntPtr.Zero, h, "WorkerW", null); return false; }, IntPtr.Zero);
    icons = IntPtr.Zero; return behind;
  }
  static IntPtr Compile(string entry, string model) {
    byte[] s = Encoding.ASCII.GetBytes(Shader); IntPtr code, err; int hr = D3DCompile(s, new IntPtr(s.Length), null, IntPtr.Zero, IntPtr.Zero, entry, model, 0x8000, 0, out code, out err);
    if (hr < 0) throw new Exception("shader: " + (err == IntPtr.Zero ? hr.ToString("X8") : Marshal.PtrToStringAnsi(Call<BlobPointer>(err, 3)(err)))); return code;
  }
  // WPF draws the text, as it finds a font for every script; at most two lines
  internal static byte[] Text(string line, int w, int h) {
    var v = new DrawingVisual();
    if (line != "") using (var dc = v.RenderOpen()) {
      var t = new FormattedText(line, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.Bold, FontStretches.Normal), h * .2, Brushes.White, 1);
      t.MaxTextWidth = w - 100; t.MaxLineCount = 2; t.Trimming = TextTrimming.WordEllipsis; t.TextAlignment = TextAlignment.Center; dc.DrawText(t, new Point(50, (h - t.Height) / 2));
    }
    var b = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32); b.Render(v); var px = new byte[w * h * 4]; b.CopyPixels(px, w * 4, 0); return px;
  }
  static void Play() {
    IntPtr icons, parent = Desktop(out icons); if (parent == IntPtr.Zero) throw new Exception("no desktop window");
    RECT c, p; GetClientRect(parent, out c); GetWindowRect(parent, out p);
    // layered, so it can fade over the wallpaper; click-through and never focused
    IntPtr win = CreateWindowEx(0x08080020, "Static", "DeskHub vibe", 0x58000000, 0, 0, c.R, c.B, parent, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero); if (win == IntPtr.Zero) throw new Exception("window: " + Marshal.GetLastWin32Error());
    IntPtr chain = IntPtr.Zero, dev = IntPtr.Zero, ctx = IntPtr.Zero, back = IntPtr.Zero, view = IntPtr.Zero, vs = IntPtr.Zero, ps = IntPtr.Zero, con = IntPtr.Zero, vc = IntPtr.Zero, pc = IntPtr.Zero; IntPtr[] pages = new IntPtr[2], looks = new IntPtr[2];
    try {
      SetLayeredWindowAttributes(win, 0, 0, 2); if (icons != IntPtr.Zero) SetWindowPos(win, icons, 0, 0, 0, 0, 0x13);
      const double Res = .75;   // drawn at 3/4 size and stretched: ~45% less graphics work, and the lyrics stay sharp enough to read
      int dw = (int)(c.R * Res), dh = (int)(c.B * Res);
      var d = new SWAPCHAIN(); d.W = dw; d.H = dh; d.Format = 87; d.Samples = 1; d.Usage = 0x20; d.Buffers = 1; d.Window = win; d.Windowed = 1;
      Check(D3D11CreateDeviceAndSwapChain(IntPtr.Zero, 1, IntPtr.Zero, 0, IntPtr.Zero, 0, 7, ref d, out chain, out dev, IntPtr.Zero, out ctx), "graphics card");
      Guid tex = new Guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c"); Check(Call<GetBuffer>(chain, 9)(chain, 0, ref tex, out back), "picture"); Check(Call<MakeView>(dev, 9)(dev, back, IntPtr.Zero, out view), "view");
      vc = Compile("VS", "vs_4_0"); pc = Compile("PS", "ps_4_0");
      Check(Call<MakeShader>(dev, 12)(dev, Call<BlobPointer>(vc, 3)(vc), Call<BlobPointer>(vc, 4)(vc), IntPtr.Zero, out vs), "vertex shader"); Check(Call<MakeShader>(dev, 15)(dev, Call<BlobPointer>(pc, 3)(pc), Call<BlobPointer>(pc, 4)(pc), IntPtr.Zero, out ps), "pixel shader");
      var bd = new BUFFER(); bd.Size = 80; bd.Bind = 4; Check(Call<MakeBuffer>(dev, 3)(dev, ref bd, IntPtr.Zero, out con), "constants");
      int tw = (int)(c.B * 1.4), th = (int)(c.B * .28); var td = new TEXTURE(); td.W = tw; td.H = th; td.Mips = td.Count = td.Samples = 1; td.Format = 87; td.Bind = 8; var upload = Call<Upload>(ctx, 48); var blank = new byte[tw * th * 4];
      for (int i = 0; i < 2; i++) { Check(Call<MakeTexture>(dev, 5)(dev, ref td, IntPtr.Zero, out pages[i]), "text"); Check(Call<MakeView>(dev, 7)(dev, pages[i], IntPtr.Zero, out looks[i]), "text view"); upload(ctx, pages[i], 0, IntPtr.Zero, blank, (uint)tw * 4, 0); }
      var setText = Call<SetTextures>(ctx, 8); string shown = ""; int page = 0; double mix = 1;
      var port = new VIEWPORT(); port.W = dw; port.H = dh; port.Far = 1;
      Call<SetShape>(ctx, 24)(ctx, 4); Call<SetShader>(ctx, 11)(ctx, vs, IntPtr.Zero, 0); Call<SetShader>(ctx, 9)(ctx, ps, IntPtr.Zero, 0); Call<SetConstants>(ctx, 16)(ctx, 0, 1, ref con); Call<SetViewport>(ctx, 44)(ctx, 1, ref port);
      var setTarget = Call<SetTarget>(ctx, 33); var update = Call<Update>(ctx, 48); var draw = Call<Draw>(ctx, 13); var present = Call<Present>(chain, 8);
      var k = new float[20]; var now = new float[5]; var tone = (float[])target.Clone(); double last = 0, flow = new Random().Next(500), alpha = 0; int shownAlpha = -1; var clock = System.Diagnostics.Stopwatch.StartNew(); MSG m;
      RECT at; while (IsWindow(win)) {   // gone when Explorer restarts
        if (!GetWindowRect(parent, out at) || at.L != p.L || at.T != p.T || at.R != p.R || at.B != p.B) break;   // a screen was added or removed: the next Show starts it at the new size
        while (PeekMessage(out m, IntPtr.Zero, 0, 0, 1)) DispatchMessage(ref m);
        double t = clock.Elapsed.TotalSeconds, dt = Math.Min(.1, t - last); last = t;
        alpha = wanted ? Math.Min(1, alpha + dt / 1.5) : alpha - dt / 1.2; if (alpha <= 0 && !wanted) break;
        // louder in about 80 ms and quieter in 350: the picture swells, it never flashes
        float loud = 0; for (int i = 0; i < 5; i++) { float v = levels[i]; now[i] += (v - now[i]) * (float)(1 - Math.Exp(-dt / (v > now[i] ? .08 : .35))); loud += now[i] / 5; }
        for (int i = 0; i < 3; i++) tone[i] += (target[i] - tone[i]) * (float)(1 - Math.Exp(-dt / 1.2));   // one album's colour melts into the next
        flow = flow + dt * (.5 + 2.2 * loud);
        k[0] = c.R; k[1] = c.B; k[2] = (float)(t % 1000); k[3] = middle - p.L; for (int i = 0; i < 4; i++) k[4 + i] = now[i]; k[8] = now[4]; k[9] = loud; k[10] = (float)flow; k[12] = tone[0]; k[13] = tone[1]; k[14] = tone[2];
        mix = Math.Min(1, mix + dt / .35); string line = Line ?? "";
        if (line != shown) { shown = line; page = 1 - page; mix = 0; upload(ctx, pages[page], 0, IntPtr.Zero, Text(line, tw, th), (uint)tw * 4, 0); }
        setText(ctx, 0, 2, new[] { looks[1 - page], looks[page] }); int[] mid = centres; k[16] = mid[0] - p.L; k[17] = mid[mid.Length - 1] - p.L; k[18] = (float)(mix * mix * (3 - 2 * mix));
        update(ctx, con, 0, IntPtr.Zero, k, 0, 0); setTarget(ctx, 1, ref view, IntPtr.Zero); draw(ctx, 3, 0); Check(present(chain, 1, 0), "drawing"); Frames++;
        int s = (int)(255 * alpha * alpha * (3 - 2 * alpha)); if (s != shownAlpha) { shownAlpha = s; SetLayeredWindowAttributes(win, 0, (byte)s, 2); }
        double used = (clock.Elapsed.TotalSeconds - t) * 1000; if (used < 15) Thread.Sleep((int)(16 - used));   // at most 60 a second, also when Windows doesn't wait for the screen
      }
    } finally {
      foreach (IntPtr o in new[] { looks[0], looks[1], pages[0], pages[1], con, ps, vs, pc, vc, view, back, ctx, chain, dev }) if (o != IntPtr.Zero) Marshal.Release(o);
      DestroyWindow(win);
    }
  }
}