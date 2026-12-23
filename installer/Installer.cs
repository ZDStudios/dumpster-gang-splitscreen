// One-click installer for the Dumpster Gang split-screen mod.
// The mod files are embedded as payload.zip. Command line (used by tests): /install | /uninstall [/dir "<game folder>"]
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Dumpster Gang Split-Screen Installer")]
[assembly: AssemblyProduct("Dumpster Gang Split-Screen")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]

static class Mod
{
    const string AppId = "2870790", GameDir = "Dumpster Gang", Process_ = "RaccoonGame-Win64-Shipping";
    const string ModRel = @"ue4ss\Mods\SplitScreen", Record = "installed-files.txt";
    const string IniText = "\n[InputPlatformSettings_Windows InputPlatformSettings]\ninput.DeviceMappingPolicy=1\n";

    static string Bin(string game) { return Path.Combine(game, @"RaccoonGame\Binaries\Win64"); }
    public static bool IsGame(string d) { return !string.IsNullOrEmpty(d) && File.Exists(Path.Combine(Bin(d), Process_ + ".exe")); }
    // UE4SS is normally in Win64\ue4ss; older setups keep it directly in Win64
    static string ModDir(string game)
    {
        string bin = Bin(game);
        bool old = File.Exists(Path.Combine(bin, "UE4SS.dll")) && !File.Exists(Path.Combine(bin, @"ue4ss\UE4SS.dll"));
        return Path.Combine(bin, old ? @"Mods\SplitScreen" : ModRel);
    }
    static bool HasLoader(string bin)
    {
        return File.Exists(Path.Combine(bin, @"ue4ss\UE4SS.dll")) || File.Exists(Path.Combine(bin, "UE4SS.dll"));
    }
    public static bool IsInstalled(string game) { return File.Exists(Path.Combine(ModDir(game), @"Scripts\main.lua")); }
    public static string ConfigPath(string game) { return Path.Combine(ModDir(game), "config.lua"); }
    public static bool Running() { return Process.GetProcessesByName(Process_).Length > 0; }

    public static string FindGame()
    {
        var steam = new List<string>();
        foreach (var k in new[] { @"HKEY_CURRENT_USER\Software\Valve\Steam|SteamPath", @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam|InstallPath", @"HKEY_LOCAL_MACHINE\SOFTWARE\Valve\Steam|InstallPath" })
        {
            var p = k.Split('|');
            var v = Registry.GetValue(p[0], p[1], null) as string;
            if (!string.IsNullOrEmpty(v)) steam.Add(v.Replace('/', '\\'));
        }
        foreach (var s in steam.ToArray())
        {
            string vdf = Path.Combine(s, @"steamapps\libraryfolders.vdf");
            if (File.Exists(vdf))
                foreach (Match m in Regex.Matches(File.ReadAllText(vdf), "\"path\"\\s+\"([^\"]+)\"")) steam.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
        }
        foreach (var s in steam)
        {
            string apps = Path.Combine(s, "steamapps"), dir = GameDir, acf = Path.Combine(apps, "appmanifest_" + AppId + ".acf");
            if (File.Exists(acf))
            {
                var m = Regex.Match(File.ReadAllText(acf), "\"installdir\"\\s+\"([^\"]+)\"");
                if (m.Success) dir = m.Groups[1].Value;
            }
            string g = Path.Combine(apps, "common", dir);
            if (IsGame(g)) return g;
        }
        return "";
    }

    static string IniPath()
    {
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"RaccoonGame\Saved\Config\Windows\Input.ini");
    }

    public static string Install(string game)
    {
        string bin = Bin(game), mod = ModDir(game), rec = Path.Combine(mod, Record);
        // Files of the loader that we put there, from this or an earlier install
        var ours = new HashSet<string>(File.Exists(rec) ? File.ReadAllLines(rec) : new string[0], StringComparer.OrdinalIgnoreCase);
        bool keepLoader = HasLoader(bin) && ours.Count == 0;
        if (!HasLoader(bin) && File.Exists(Path.Combine(bin, "dwmapi.dll")))
            throw new InvalidOperationException("The game folder already has a dwmapi.dll from another mod, so nothing was installed.\n\nRemove that mod first, then try again.");
        bool keptConfig = false;
        Directory.CreateDirectory(mod);
        using (var zip = new ZipArchive(Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip")))
            foreach (var e in zip.Entries)
            {
                string rel = e.FullName.Replace('/', '\\');
                if (rel.EndsWith("\\") || rel == "README.md") continue;
                bool isMod = rel.StartsWith(ModRel + "\\", StringComparison.OrdinalIgnoreCase);
                string to = isMod ? Path.Combine(mod, rel.Substring(ModRel.Length + 1)) : Path.Combine(bin, rel);
                if (!isMod)
                {
                    if (keepLoader) continue;
                    // never overwrite a list or settings the user may have changed
                    bool settings = rel.EndsWith("mods.txt", StringComparison.OrdinalIgnoreCase) || rel.EndsWith(".ini", StringComparison.OrdinalIgnoreCase);
                    if (settings && File.Exists(to)) continue;
                    ours.Add(rel);
                }
                else if (rel.EndsWith("config.lua", StringComparison.OrdinalIgnoreCase) && File.Exists(to)) { keptConfig = true; continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(to));
                e.ExtractToFile(to, true);
            }
        File.WriteAllLines(rec, ours.ToArray());

        string ini = IniPath();
        Directory.CreateDirectory(Path.GetDirectoryName(ini));
        if (!File.Exists(ini) || File.ReadAllText(ini).IndexOf("DeviceMappingPolicy", StringComparison.OrdinalIgnoreCase) < 0) File.AppendAllText(ini, IniText);

        return "Installed. Start the game and choose Play, Play With Friends, Local Multiplayer."
            + (keptConfig ? "\nYour control settings were kept." : "")
            + (keepLoader ? "\nYour existing UE4SS mod loader was kept. If split-screen does not start, update UE4SS to a version that supports Unreal Engine 5.8." : "");
    }

    public static string Uninstall(string game)
    {
        string bin = Bin(game), mod = ModDir(game), mods = Path.GetDirectoryName(mod), rec = Path.Combine(mod, Record);
        var ours = File.Exists(rec) ? File.ReadAllLines(rec) : new string[0];
        if (Directory.Exists(mod)) Directory.Delete(mod, true);
        bool others = Directory.Exists(mods) && (Directory.GetDirectories(mods).Any(d => !Path.GetFileName(d).Equals("shared", StringComparison.OrdinalIgnoreCase))
            || (File.Exists(Path.Combine(mods, "mods.txt")) && File.ReadAllText(Path.Combine(mods, "mods.txt")).Trim() != ""));
        string note = "";
        if (ours.Length > 0 && !others)
        {
            string root = Path.GetFullPath(bin) + "\\";
            foreach (var rel in ours.Concat(new[] { @"ue4ss\UE4SS.log" }))
            {
                string f = Path.GetFullPath(Path.Combine(bin, rel));
                if (f.StartsWith(root, StringComparison.OrdinalIgnoreCase) && File.Exists(f)) File.Delete(f);
            }
            RemoveEmpty(Path.Combine(bin, "ue4ss"));
        }
        else if (HasLoader(bin)) note = "\nThe UE4SS mod loader was left in place because " + (others ? "other mods use it." : "this installer did not add it.");

        if (!others)   // other controller mods may rely on it
        {
            string ini = IniPath();
            if (File.Exists(ini))
            {
                string t = File.ReadAllText(ini), n = t.Replace(IniText, "").Replace(IniText.Replace("\n", "\r\n"), "");
                if (n.Trim() == "") File.Delete(ini); else if (n != t) File.WriteAllText(ini, n);
            }
        }
        return "Uninstalled." + note;
    }
    static void RemoveEmpty(string d)
    {
        if (!Directory.Exists(d)) return;
        foreach (var s in Directory.GetDirectories(d)) RemoveEmpty(s);
        if (!Directory.EnumerateFileSystemEntries(d).Any()) Directory.Delete(d);
    }
}

class Window : Form
{
    readonly TextBox path = new TextBox();
    readonly Label status = new Label();
    readonly Button install = new Button(), uninstall = new Button(), settings = new Button(), browse = new Button();

    public Window()
    {
        SuspendLayout();
        AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
        Text = "Dumpster Gang Split-Screen"; Font = new Font("Segoe UI", 10);
        ClientSize = new Size(520, 300); FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false; StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(28, 33, 48); ForeColor = Color.White;
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

        var title = new Label { Text = "Split-screen for 2 to 4 players", Font = new Font("Segoe UI Semibold", 16), AutoSize = true, Location = new Point(20, 16) };
        var lab = new Label { Text = "Game folder", AutoSize = true, Location = new Point(22, 66) };
        path.SetBounds(24, 90, 376, 27); path.TextChanged += delegate { Refresh_(); };
        Style(browse, "Browse...", 408, 89, 88, 29, false); browse.Click += delegate { Browse(); };
        Style(install, "Install", 24, 136, 472, 48, true); install.Click += delegate { Run(false); };
        Style(settings, "Open control settings", 24, 194, 232, 34, false);
        settings.Click += delegate { Process.Start("notepad.exe", "\"" + Mod.ConfigPath(path.Text) + "\""); };
        Style(uninstall, "Uninstall", 264, 194, 232, 34, false); uninstall.Click += delegate { Run(true); };
        status.SetBounds(22, 240, 476, 50);
        Controls.AddRange(new Control[] { title, lab, path, browse, install, settings, uninstall, status });
        AcceptButton = install;
        ResumeLayout(false); PerformLayout();
        path.Text = Mod.FindGame(); Refresh_();
    }
    static void Style(Button b, string t, int x, int y, int w, int h, bool main)
    {
        b.Text = t; b.SetBounds(x, y, w, h); b.FlatStyle = FlatStyle.Flat; b.FlatAppearance.BorderSize = 0; b.UseVisualStyleBackColor = false;
        b.BackColor = main ? Color.FromArgb(255, 204, 51) : Color.FromArgb(58, 66, 92); b.ForeColor = main ? Color.FromArgb(28, 33, 48) : Color.White;
        if (main) b.Font = new Font("Segoe UI Semibold", 13);
    }
    void Refresh_()
    {
        bool ok = Mod.IsGame(path.Text), on = ok && Mod.IsInstalled(path.Text);
        install.Enabled = ok; settings.Visible = uninstall.Visible = on;
        install.Text = on ? "Install again or update" : "Install";
        status.Text = !ok ? (path.Text == "" ? "The game was not found. Click Browse and choose the Dumpster Gang folder." : "Dumpster Gang is not in this folder.")
            : on ? "The mod is installed." : "Game found. Click Install.";
    }
    void Browse()
    {
        using (var d = new FolderBrowserDialog { Description = "Choose the Dumpster Gang folder" })
            if (d.ShowDialog(this) == DialogResult.OK) path.Text = d.SelectedPath;
    }
    void Run(bool remove)
    {
        if (Mod.Running()) { MessageBox.Show(this, "Close Dumpster Gang first, then try again.", Text, MessageBoxButtons.OK, MessageBoxIcon.Warning); return; }
        if (remove && MessageBox.Show(this, "Remove the split-screen mod and its control settings?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        try
        {
            Cursor = Cursors.WaitCursor;
            string r = remove ? Mod.Uninstall(path.Text) : Mod.Install(path.Text);
            Refresh_(); status.Text = r.Split('\n')[0];
            MessageBox.Show(this, r, Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (UnauthorizedAccessException)
        {
            if (MessageBox.Show(this, "Windows does not allow changes to the game folder. Restart this installer as administrator?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes)
                try { Process.Start(new ProcessStartInfo(Application.ExecutablePath) { Verb = "runas" }); Close(); } catch (Win32Exception) { }
        }
        catch (Exception e) { MessageBox.Show(this, e.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Error); }
        finally { Cursor = Cursors.Default; }
    }
}

static class Program
{
    [STAThread]
    static int Main(string[] a)
    {
        bool ins = a.Contains("/install"), un = a.Contains("/uninstall");
        if (ins || un)
        {
            int i = Array.IndexOf(a, "/dir");
            string g = i >= 0 && i + 1 < a.Length ? a[i + 1] : Mod.FindGame();
            try
            {
                if (!Mod.IsGame(g)) throw new Exception("game not found");
                if (Mod.Running()) throw new Exception("game is running");
                Console.WriteLine(ins ? Mod.Install(g) : Mod.Uninstall(g)); return 0;
            }
            catch (Exception e) { Console.WriteLine("ERROR " + e.Message); return 1; }
        }
        Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new Window()); return 0;
    }
}
