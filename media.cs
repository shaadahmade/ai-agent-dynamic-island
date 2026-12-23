// Built into bin\media.dll (PowerShell's Add-Type can't reference Windows runtime types). Rebuild after editing:
//   $fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
//   & "$fw\csc.exe" /nologo /target:library /out:bin\media.dll "/r:$fw\System.Runtime.WindowsRuntime.dll" "/r:$fw\System.Runtime.dll" "/r:$fw\System.Threading.Tasks.dll" "/r:$fw\System.IO.dll" "/r:C:\Program Files (x86)\Windows Kits\10\UnionMetadata\10.0.26100.0\Windows.winmd" media.cs
using System;
using System.IO;
using Windows.Media.Control;
using Windows.Storage.Streams;

// Windows notifications currently in the notification centre (Windows has already said this PC allows reading them).
public class NoteNow { public uint Id; public string App, AppId, Title, Body; public DateTime At; }

public static class DeskNotes {
  static readonly System.Collections.Generic.Dictionary<string, byte[]> icons = new System.Collections.Generic.Dictionary<string, byte[]>();
  static System.Collections.Generic.Dictionary<uint, NoteNow> seen = new System.Collections.Generic.Dictionary<uint, NoteNow>();

  // Windows takes about 2 s to list notifications (mostly waiting), so a background thread keeps a fresh copy
  static NoteNow[] cache = new NoteNow[0];
  static System.Threading.Thread worker;
  public static NoteNow[] Get() {
    if (worker == null) {
      worker = new System.Threading.Thread(() => { while (true) { cache = Read(); System.Threading.Thread.Sleep(4000); } });
      worker.IsBackground = true; worker.Start();
    }
    return cache;
  }

  static NoteNow[] Read() {
    var list = new System.Collections.Generic.List<NoteNow>();
    try {
      var l = Windows.UI.Notifications.Management.UserNotificationListener.Current;
      if (l.GetAccessStatus() != Windows.UI.Notifications.Management.UserNotificationListenerAccessStatus.Allowed) return list.ToArray();
      var keep = new System.Collections.Generic.Dictionary<uint, NoteNow>();
      foreach (var n in l.GetNotificationsAsync(Windows.UI.Notifications.NotificationKinds.Toast).AsTask().Result) {
        // a notification never changes, and reading its text from Windows is slow: read each one once
        NoteNow known;
        if (seen.TryGetValue(n.Id, out known)) { keep[n.Id] = known; list.Add(known); continue; }
        var x = new NoteNow { Id = n.Id, At = n.CreationTime.LocalDateTime, App = "", AppId = "", Title = "", Body = "" };
        try { x.App = n.AppInfo.DisplayInfo.DisplayName; x.AppId = n.AppInfo.AppUserModelId; } catch { }
        try {
          var b = n.Notification.Visual.GetBinding(Windows.UI.Notifications.KnownNotificationBindings.ToastGeneric);
          if (b != null) {
            var texts = new System.Collections.Generic.List<string>();
            foreach (var t in b.GetTextElements()) if (!string.IsNullOrWhiteSpace(t.Text)) texts.Add(t.Text.Trim());
            if (texts.Count > 0) x.Title = texts[0];
            if (texts.Count > 1) x.Body = string.Join(" ", texts.GetRange(1, texts.Count - 1));
          }
        } catch { }
        lock (icons) { if (x.AppId != "" && !icons.ContainsKey(x.AppId)) icons[x.AppId] = Logo(n.AppInfo); }
        keep[n.Id] = x; list.Add(x);
      }
      seen = keep;   // dismissed ones drop out
    } catch { }
    return list.ToArray();
  }

  public static byte[] Icon(string appId) { byte[] b; lock (icons) { return appId != null && icons.TryGetValue(appId, out b) ? b : null; } }

  static byte[] Logo(Windows.ApplicationModel.AppInfo a) {
    try {
      var r = a.DisplayInfo.GetLogo(new Windows.Foundation.Size(48, 48));
      using (var s = r.OpenReadAsync().AsTask().Result)
      using (var net = s.AsStreamForRead()) { var ms = new MemoryStream(); net.CopyTo(ms); return ms.ToArray(); }
    } catch { return null; }
  }
}

// What any media app (Spotify, Chrome, Edge...) is playing, through Windows' media controls.
public class MediaNow {
  public string App, Title, Artist, Album, Key;
  public bool Playing;
  public double Position, Duration;
}

public static class DeskMedia {
  static GlobalSystemMediaTransportControlsSessionManager mgr;
  static string artKey; static byte[] art;

  static GlobalSystemMediaTransportControlsSessionManager Manager() {
    if (mgr == null) mgr = GlobalSystemMediaTransportControlsSessionManager.RequestAsync().AsTask().Result;
    return mgr;
  }

  // the playing session if any, else the one Windows calls current
  static GlobalSystemMediaTransportControlsSession Pick() {
    var m = Manager();
    foreach (var s in m.GetSessions())
      if (s.GetPlaybackInfo().PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing) return s;
    return m.GetCurrentSession();
  }

  public static MediaNow Get() {
    try {
      var s = Pick(); if (s == null) return null;
      var p = s.TryGetMediaPropertiesAsync().AsTask().Result;
      if (p == null || string.IsNullOrEmpty(p.Title)) return null;
      var tl = s.GetTimelineProperties();
      bool playing = s.GetPlaybackInfo().PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
      double pos = tl.Position.TotalSeconds;
      // the app reports its position now and then; add the time since, while playing
      if (playing) pos += (DateTimeOffset.Now - tl.LastUpdatedTime).TotalSeconds;
      double dur = (tl.EndTime - tl.StartTime).TotalSeconds;
      var n = new MediaNow { App = AppName(s.SourceAppUserModelId), Title = p.Title, Artist = p.Artist ?? "", Album = p.AlbumTitle ?? "", Playing = playing,
        Duration = dur, Position = dur > 0 ? Math.Max(0, Math.Min(pos, dur)) : 0 };
      n.Key = ((uint)(n.App + "|" + n.Title + "|" + n.Artist).GetHashCode()).ToString("x");
      if (n.Key != artKey) { artKey = n.Key; art = ReadArt(p.Thumbnail); }
      if (art == null) n.Key = null;
      return n;
    } catch { mgr = null; return null; }
  }

  public static byte[] Art(string key) { return key == artKey ? art : null; }

  static byte[] ReadArt(IRandomAccessStreamReference r) {
    if (r == null) return null;
    try {
      using (var s = r.OpenReadAsync().AsTask().Result)
      using (var net = s.AsStreamForRead()) { var ms = new MemoryStream(); net.CopyTo(ms); return ms.ToArray(); }
    } catch { return null; }
  }

  static string AppName(string id) {
    string l = (id ?? "").ToLowerInvariant();
    if (l.Contains("spotify")) return "Spotify";
    if (l.Contains("chrome")) return "Chrome";
    if (l.Contains("msedge") || l.Contains("edge")) return "Edge";
    if (l.Contains("firefox")) return "Firefox";
    if (l.Contains("vlc")) return "VLC";
    int bang = (id ?? "").IndexOf('!'); return bang > 0 ? id.Substring(bang + 1) : (id ?? "");
  }

  // play/pause, next, previous on the shown session (so YouTube in Chrome is controlled when it is the one shown)
  public static bool Control(string key) {
    try {
      var s = Pick(); if (s == null) return false;
      switch (key) {
        case "play": return s.TryTogglePlayPauseAsync().AsTask().Result;
        case "next": return s.TrySkipNextAsync().AsTask().Result;
        case "prev": return s.TrySkipPreviousAsync().AsTask().Result;
      }
    } catch { }
    return false;
  }
}
