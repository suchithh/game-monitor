using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;

sealed class GameMonitor : Form {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hwnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hwnd, int id);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    readonly string file = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Games.txt");
    readonly NotifyIcon tray = new NotifyIcon();
    readonly Timer timer = new Timer { Interval = 2500 };
    readonly Label label = new Label { Dock = DockStyle.Fill, Padding = new Padding(14) };
    string[] games;
    string active;
    int min, max, generation;
    bool registered, busy;
    PerformanceCounter cpu;

    [STAThread] static void Main() {
        bool first;
        using (var mutex = new System.Threading.Mutex(true, @"Local\GameMonitorTray", out first)) {
            if (!first) return;
            Application.EnableVisualStyles();
            using (var app = new GameMonitor()) {
                var handle = app.Handle;
                Application.Run();
            }
        }
    }
    GameMonitor() {
        games = File.Exists(file) ? File.ReadAllLines(file) : new string[0];
        Text = "Game Monitor"; Size = new Size(330, 160); TopMost = true;
        ShowInTaskbar = false; FormBorderStyle = FormBorderStyle.FixedToolWindow;
        label.Font = new Font("Segoe UI", 10); Controls.Add(label);
        var menu = new ContextMenuStrip();
        menu.Items.Add("Manage games...", null, (s,e) => Manage());
        AddGameSettings(menu);
        menu.Items.Add("Ctrl + Alt + F10").Enabled = false;
        menu.Items.Add("Exit", null, (s,e) => Application.ExitThread());
        tray.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); tray.Text = Text; tray.ContextMenuStrip = menu; tray.Visible = true;
        tray.DoubleClick += (s,e) => Manage();
        timer.Tick += Sample; timer.Start();
    }
    void AddGameSettings(ContextMenuStrip menu) {
        var settings = new ToolStripMenuItem("Game settings");
        if (ReadOptions("CoolBoost").Length == 0) return;
        menu.Items.Add(settings);
        AddChoices(settings, "Keyboard lighting", "Lighting", ReadOptions("Lighting"));
        AddChoices(settings, "CoolBoost", "CoolBoost", ReadOptions("CoolBoost"));
        AddChoices(settings, "GPU preset", "Gpu", ReadOptions("Gpu"));
    }
    string[] ReadOptions(string key) {
        string path = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, key + ".options");
        return File.Exists(path) ? File.ReadAllLines(path).Where(s => !String.IsNullOrWhiteSpace(s)).ToArray() : new string[0];
    }
    void AddChoices(ToolStripMenuItem parent, string title, string key, string[] choices) {
        if (choices.Length == 0) return;
        var menu = new ToolStripMenuItem(title);
        parent.DropDownItems.Add(menu);
        string path = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, key + ".txt");
        foreach (var choice in choices) {
            var item = new ToolStripMenuItem(choice);
            menu.DropDownItems.Add(item);
            item.Click += (s,e) => {
                try { File.WriteAllText(path, choice); }
                catch (IOException ex) { MessageBox.Show(ex.Message, "Game Monitor"); }
            };
        }
        menu.DropDownOpening += (s,e) => {
            string selected = choices[0];
            try { if (File.Exists(path)) selected = File.ReadAllText(path).Trim(); }
            catch (IOException) {}
            menu.DropDownItems.Cast<ToolStripMenuItem>().ToList().ForEach(item => item.Checked = item.Text == selected);
        };
    }

    void Manage() {
        using (var f = new Form { Text = "Game Monitor - Games", Size = new Size(660,300), StartPosition = FormStartPosition.CenterScreen }) {
            var list = new ListBox { Dock = DockStyle.Fill, HorizontalScrollbar = true };
            list.Items.AddRange(games);
            var bar = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 40 };
            var add = new Button { Text = "Add game..." };
            var remove = new Button { Text = "Remove" };
            var save = new Button { Text = "Save" };
            add.Click += (s,e) => {
                using (var picker = new OpenFileDialog { Filter = "Game executable (*.exe)|*.exe" }) {
                    if (picker.ShowDialog(f) == DialogResult.OK && !list.Items.Cast<string>().Contains(picker.FileName,StringComparer.OrdinalIgnoreCase))
                        list.Items.Add(picker.FileName);
                }
            };
            remove.Click += (s,e) => { if (list.SelectedIndex >= 0) list.Items.RemoveAt(list.SelectedIndex); };
            save.Click += (s,e) => {
                var entries = list.Items.Cast<string>().ToArray();
                try { File.WriteAllLines(file,entries); games = entries; f.Close(); }
                catch (IOException ex) { MessageBox.Show(f,ex.Message); }
            };
            bar.Controls.AddRange(new Control[]{add,remove,save});
            f.Controls.Add(list); f.Controls.Add(bar); f.ShowDialog();
        }
    }
    static bool Matches(Process p, string path) {
        try { return String.Equals(p.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase); }
        catch (System.ComponentModel.Win32Exception) { return false; }
        catch (InvalidOperationException) { return false; }
    }
    string FindGame() {
        foreach (var path in games) {
            var processes = Process.GetProcessesByName(Path.GetFileNameWithoutExtension(path));
            bool found = false;
            foreach (var process in processes)
                using (process) { found |= Matches(process,path); }
            if (found) return path;
        }
        return null;
    }
    async void Sample(object sender, EventArgs e) {
        var found = FindGame();
        if (active != found) {
            generation++; active = found; min = Int32.MaxValue; max = Int32.MinValue;
            Hide(); label.Text = "Waiting for readings...";
            if (registered) UnregisterHotKey(Handle,1);
            registered = active != null && RegisterHotKey(Handle,1,0x4003,0x79);
            if (active != null && !registered) tray.ShowBalloonTip(2500,Text,"Ctrl + Alt + F10 is unavailable.",ToolTipIcon.Warning);
            if (active == null && cpu != null) { cpu.Dispose(); cpu = null; }
        }
        if (active == null || busy) return;
        busy = true;
        int tickGeneration = generation;
        try {
            if (cpu == null) { cpu = new PerformanceCounter("Processor","% Processor Time","_Total"); cpu.NextValue(); }
            var load = cpu.NextValue();
            var gpu = await Task.Run(() => ReadGpu());
            if (IsDisposed || tickGeneration != generation) return;
            int temp;
            string gpuText = "GPU readings unavailable";
            if (gpu.Length == 2 && Int32.TryParse(gpu[1],out temp)) {
                min = Math.Min(min,temp); max = Math.Max(max,temp);
                gpuText = String.Format("GPU   {0}%   {1} °C\nGPU session min / max   {2} / {3} °C",gpu[0].Trim(),temp,min,max);
            }
            label.Text = String.Format("CPU   {0:F0}%\n{1}\nCPU temperature and fan RPM unavailable",load,gpuText);
        } catch (Exception ex) {
            if (!IsDisposed && tickGeneration == generation) label.Text = "Sensor error: " + ex.Message;
        } finally { busy = false; }
    }
    static string[] ReadGpu() {
        var info = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"nvidia-smi.exe"),
            "--query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits") {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true
        };
        using (var p = Process.Start(info)) {
            if (!p.WaitForExit(1500)) {
                try { p.Kill(); } catch (InvalidOperationException) {}
                return new string[0];
            }
            return (p.StandardOutput.ReadLine() ?? "").Split(',');
        }
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x312 && registered && active != null) {
            if (Visible) Hide();
            else {
                var foreground = GetForegroundWindow();
                uint pid; GetWindowThreadProcessId(foreground,out pid);
                try {
                    using (var p = Process.GetProcessById((int)pid)) {
                        if (Matches(p,active)) {
                            var area = Screen.FromHandle(foreground).WorkingArea;
                            Location = new Point(area.Right - Width - 16,area.Top + 16);
                            Show();
                        }
                    }
                } catch (ArgumentException) {}
            }
        }
        base.WndProc(ref m);
    }
    protected override void OnFormClosing(FormClosingEventArgs e) {
        if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); }
        base.OnFormClosing(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing) {
            timer.Dispose(); if (registered) UnregisterHotKey(Handle,1);
            tray.Visible = false; tray.Dispose(); if (cpu != null) cpu.Dispose();
        }
        base.Dispose(disposing);
    }
}
