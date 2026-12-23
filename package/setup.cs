// DeskHub-Setup.exe: asks, unpacks DeskHub for this user only (no administrator rights) and runs its setup.ps1. /quiet skips the questions. Built by build.ps1.
// Exit code: 0 done, 1 failed, 2 another copy is running, 3 Windows too old, 4 cancelled
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

static class Program {
  static bool quiet;
  static int Say(string text, MessageBoxIcon icon, int code) { if (!quiet) MessageBox.Show(text, "DeskHub", MessageBoxButtons.OK, icon); return code; }
  static int PowerShell(string file) {
    var p = Process.Start(new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + file + "\"") { UseShellExecute = false, CreateNoWindow = true });
    p.WaitForExit(); return p.ExitCode;
  }
  static bool Running() { return IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Any(e => e.Port == 47821); }

  [STAThread]
  static int Main(string[] args) {
    quiet = args.Contains("/quiet");
    Application.EnableVisualStyles();
    object build = Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuildNumber", "0");
    if (int.Parse((string)build) < 22000) return Say("DeskHub needs Windows 11.", MessageBoxIcon.Warning, 3);
    if (!quiet && MessageBox.Show("Set up DeskHub on this PC?\n\n" +
        "•  Island at the top: time, music, notifications, coding agents\n•  Dock at the bottom; the Windows taskbar is hidden while it runs\n•  Plain white wallpaper\n•  Dashboard screen saver after 5 minutes\n\n" +
        "It starts with Windows and reads your notifications to show them on the island. The weather comes from the internet, using your approximate location.\n\n" +
        "To remove it and get your own settings back: Settings > Apps > Installed apps > DeskHub.", "DeskHub", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return 4;
    try {
      string dir = Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"), "Programs", "DeskHub");
      if (File.Exists(Path.Combine(dir, "stop.ps1"))) PowerShell(Path.Combine(dir, "stop.ps1"));   // an update
      for (int i = 0; i < 20 && Running(); i++) Thread.Sleep(200);
      if (Running()) return Say("Another copy of DeskHub is already running on this PC. Remove or stop that one first.", MessageBoxIcon.Warning, 2);
      using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip")) using (var zip = new ZipArchive(s))
        foreach (var e in zip.Entries) {
          string to = Path.Combine(dir, e.FullName.Replace('/', '\\')); Directory.CreateDirectory(Path.GetDirectoryName(to)); e.ExtractToFile(to, true);
        }
      if (PowerShell(Path.Combine(dir, "setup.ps1")) != 0) return Say("DeskHub could not be set up completely. You can remove it in Settings > Apps > Installed apps, or run this again.", MessageBoxIcon.Error, 1);
      // GitHub for the GitHub pill: offered only when this PC isn't signed in yet
      if (!quiet && !File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "GitHub CLI", "hosts.yml"))) {
        if (MessageBox.Show("DeskHub is ready. The island and dock appear in a few seconds.\n\nSet up GitHub now too? It installs Git and GitHub CLI if they're missing and signs you in through your browser, for git and the island's GitHub pill.\n\nYou can do it later in the island's Settings.", "DeskHub", MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes)
          Process.Start(new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File \"" + Path.Combine(dir, "github-setup.ps1") + "\"") { UseShellExecute = true });
        return 0;
      }
      return Say("DeskHub is ready. The island and dock appear in a few seconds.", MessageBoxIcon.Information, 0);
    } catch (Exception x) { return Say("DeskHub could not be set up:\n\n" + x.Message, MessageBoxIcon.Error, 1); }
  }
}