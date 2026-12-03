using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;

internal sealed class Launcher : Form
{
    private const string ReadyMarker = "[Defilade Assist] Ready.";
    private const string FailedMarker = "[Defilade Assist] Script could not be loaded.";
    private const string ChineseMarker = "[Defilade zh-CN] Loaded";
    private const string HudMarker = "[Defilade zh-CN] Combat HUD loaded.";

    private static readonly Color Background = Color.FromArgb(18, 23, 31);
    private static readonly Color Surface = Color.FromArgb(30, 37, 48);
    private static readonly Color Foreground = Color.FromArgb(239, 242, 246);
    private static readonly Color Secondary = Color.FromArgb(184, 194, 207);
    private static readonly Color Accent = Color.FromArgb(232, 200, 139);
    private static readonly Color ReadyColor = Color.FromArgb(156, 225, 183);
    private static readonly Color ErrorColor = Color.FromArgb(255, 177, 157);

    private readonly PortableInstall installer = new PortableInstall(AppDomain.CurrentDomain.BaseDirectory, true);
    private readonly Label gamePath = new Label();
    private readonly Button browseButton = new Button();
    private readonly Label statusTitle = new Label();
    private readonly Label statusDetail = new Label();
    private readonly Button startButton = new Button();
    private readonly Button logButton = new Button();
    private readonly ComboBox edition = new ComboBox();
    private readonly Timer timer = new Timer();
    private LaunchState state;
    private DateTime launchTime;
    private bool launchingEnglish;
    private bool installing;
    private bool watching;
    private LaunchLog launchLog;
    private string lastLogPath = LaunchLog.FindLatest(AppDomain.CurrentDomain.BaseDirectory);
    private Process gameProcess;

    private enum LaunchState
    {
        Idle,
        Switching,
        Starting,
        Ready,
        Failed
    }

    [STAThread]
    private static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new Launcher());
    }

    public Launcher()
    {
        SuspendLayout();
        Text = "Defilade Demo 启动器 · 联机与混战";
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        Font = new Font("Microsoft YaHei UI", 10F);
        ClientSize = new Size(512, 383);
        BackColor = Background;
        ForeColor = Foreground;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterScreen;
        MaximizeBox = false;

        AddLabel(this, "Defilade Demo · 联机与混战", 24, 20, 464, 35, 18F, Foreground);
        AddLabel(this, "F8 修改器与局域网联机     F7 单人暂停或继续", 26, 59, 460, 26, 10F, Secondary);

        AddLabel(this, "游戏目录", 24, 97, 95, 28, 10F, Foreground);
        ConfigureLabel(gamePath, 124, 98, 290, 26, 9F, Secondary);
        gamePath.AutoEllipsis = true;
        Controls.Add(gamePath);
        ConfigureButton(browseButton, "浏览", 426, 91, 62, Surface, Foreground);
        browseButton.Height = 30;
        browseButton.Click += BrowseGame;
        Controls.Add(browseButton);

        AddLabel(this, "启动版本", 24, 148, 100, 28, 10F, Foreground);
        edition.Bounds = new Rectangle(124, 146, 364, 30);
        edition.DropDownStyle = ComboBoxStyle.DropDownList;
        edition.BackColor = Surface;
        edition.ForeColor = Foreground;
        edition.FlatStyle = FlatStyle.Flat;
        edition.Items.AddRange(new object[] { "简体中文和单人修改器", "英文原版" });
        edition.SelectedIndex = 0;
        edition.SelectedIndexChanged += delegate { state = LaunchState.Idle; RefreshStatus(); };
        Controls.Add(edition);

        var card = new Panel { BackColor = Surface, Bounds = new Rectangle(24, 200, 464, 100) };
        Controls.Add(card);
        ConfigureLabel(statusTitle, 15, 9, 434, 27, 11F, Accent);
        ConfigureLabel(statusDetail, 15, 39, 434, 41, 9F, Secondary);
        card.Controls.Add(statusTitle);
        card.Controls.Add(statusDetail);

        ConfigureButton(startButton, "安装并启动简体中文版", 24, 325, 314, Accent, Background);
        ConfigureButton(logButton, "查看日志", 350, 325, 138, Surface, Foreground);
        startButton.Click += LaunchGame;
        logButton.Click += OpenLog;
        Controls.Add(startButton);
        Controls.Add(logButton);
        AcceptButton = startButton;

        timer.Interval = 700;
        timer.Tick += delegate { RefreshStatus(); };
        Shown += delegate { RefreshStatus(); timer.Start(); };
        FormClosing += delegate(object sender, FormClosingEventArgs args) {
            if (installing && args.CloseReason == CloseReason.UserClosing)
                args.Cancel = true;
        };
        FormClosed += delegate {
            if (watching)
                launchLog.Write("启动器窗口已关闭，游戏仍可继续写入原始日志。");
            StopWatching();
            timer.Dispose();
        };
        ResumeLayout(false);
    }

    private void BrowseGame(object sender, EventArgs args)
    {
        using (var dialog = new FolderBrowserDialog())
        {
            dialog.Description = "选择 Steam 中的 Defilade Demo 安装目录";
            dialog.ShowNewFolderButton = false;
            if (PortableInstall.IsGameDirectory(installer.GameDirectory))
                dialog.SelectedPath = installer.GameDirectory;
            if (dialog.ShowDialog(this) != DialogResult.OK)
                return;
            if (!PortableInstall.IsGameDirectory(dialog.SelectedPath))
            {
                MessageBox.Show(this, "所选目录里找不到 Defilade.exe。", "请选择游戏目录",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            installer.GameDirectory = dialog.SelectedPath;
            state = LaunchState.Idle;
            RefreshStatus();
        }
    }

    private async void LaunchGame(object sender, EventArgs args)
    {
        launchingEnglish = edition.SelectedIndex == 1;
        bool unverifiedSize;
        if (installer.GameIsRunning() || installer.Validate(launchingEnglish, out unverifiedSize) != null)
        {
            state = LaunchState.Idle;
            RefreshStatus();
            return;
        }

        try
        {
            launchLog = null;
            launchLog = new LaunchLog(AppDomain.CurrentDomain.BaseDirectory);
            lastLogPath = launchLog.ReportPath;
            launchLog.Write("选择版本：" + (launchingEnglish ? "英文原版" : "简体中文和单人修改器"));
            state = LaunchState.Switching;
            RefreshStatus();
            PortableInstall.LaunchPlan plan = await Task.Run(delegate { return installer.PrepareEdition(launchingEnglish); });
            if (IsDisposed)
                return;
            launchLog.Write("原版资源：" + plan.PackPath + "（" + plan.PackSize + " 字节）");
            if (!plan.English)
                launchLog.Write("SHA-256 " + plan.PackHash + " · 补丁构建 " + plan.Patch.Id
                    + (plan.Unverified ? " · 兼容试用" : " · 已验证"));
            if (plan.Unverified && MessageBox.Show(this,
                "当前 Steam 版本尚未适配。继续将使用补丁包中最新的已验证构建（" + plan.Patch.Id
                + "）试运行。\n\n如果启动失败，可切换到「英文原版」。是否继续？",
                "版本尚未适配", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2)
                != DialogResult.Yes)
            {
                launchLog.Write("取消未适配版本的试运行。");
                state = LaunchState.Idle;
                RefreshStatus();
                return;
            }
            installing = true;
            try
            {
                await Task.Run(delegate { installer.ApplyEdition(plan, plan.Unverified); });
            }
            finally
            {
                installing = false;
            }
            if (IsDisposed)
                return;

            launchTime = DateTime.UtcNow;
            launchLog.Write("已应用所选版本，正在请求 Steam 启动游戏。");
            using (Process starter = Process.Start(new ProcessStartInfo
            {
                FileName = installer.SteamPath,
                Arguments = "-applaunch " + PortableInstall.SteamAppId + " --log-file \"" + launchLog.GamePath + "\"" +
                    (launchingEnglish ? "" : " -- --defilade-assist"),
                WorkingDirectory = installer.GameDirectory,
                UseShellExecute = false,
                CreateNoWindow = true
            }))
            {
                if (starter == null)
                    throw new InvalidOperationException("Steam 未返回启动进程。");
            }
            watching = true;
            timer.Interval = 150;
            state = LaunchState.Starting;
            RefreshStatus();
        }
        catch (Exception error)
        {
            if (!IsDisposed)
            {
                if (launchLog != null)
                    launchLog.Write(error.ToString());
                Fail("无法启动所选版本", error.Message);
                RefreshStatus();
            }
        }
    }

    private void RefreshStatus()
    {
        bool english = edition.SelectedIndex == 1;
        gamePath.Text = installer.GameDirectory ?? "尚未找到游戏目录";
        startButton.Text = english ? "启动英文原版" : "安装并启动简体中文版";
        logButton.Enabled = File.Exists(lastLogPath);
        if (state == LaunchState.Switching)
        {
            edition.Enabled = false;
            browseButton.Enabled = false;
            startButton.Enabled = false;
            SetStatus("准备所选版本", "正在识别游戏资源或应用补丁。", Accent);
            return;
        }

        if (watching)
            TrackGameProcess();
        bool running = gameProcess != null || installer.GameIsRunning();
        edition.Enabled = !running && state != LaunchState.Starting;
        browseButton.Enabled = edition.Enabled;
        if (state == LaunchState.Starting)
        {
            startButton.Enabled = false;
            string log = launchLog.ReadGameTail();
            bool ready = launchingEnglish ? log.Contains("[boot] tester menu up") :
                log.Contains(ReadyMarker) && log.Contains(ChineseMarker) && log.Contains(HudMarker);
            if (running && ready)
            {
                state = LaunchState.Ready;
                launchLog.Write("所选版本已加载。");
                if (launchingEnglish)
                    SetStatus("英文原版已加载", "已从 Steam 启动英文原版。", ReadyColor);
                else
                    SetStatus("汉化和修改器已加载", "主菜单可按 F8 选择自定义遭遇战。关卡内按 F8 打开修改器。", ReadyColor);
            }
            else if (!running && (DateTime.UtcNow - launchTime).TotalSeconds >= 5 && launchLog.GameLogIsQuiet())
            {
                FinishGame(null);
            }
            else if (running && !launchingEnglish && (log.Contains(FailedMarker) ||
                log.Contains("[Defilade Assist] Script is missing.") ||
                log.Contains("[Defilade zh-CN] Combat HUD could not load.") ||
                log.Contains("[zh-CN] Failed to load the original game resources.")))
            {
                Fail("游戏已启动，汉化或修改器加载失败", "可打开日志查看错误。请退出游戏后再重试。");
            }
            else if ((DateTime.UtcNow - launchTime).TotalSeconds >= 100)
            {
                Fail("等待加载超时", "已保存日志。可检查 Steam 是否正在更新游戏，或是否显示了启动提示。");
                launchLog.RecordGameTail();
                if (!running)
                    StopWatching();
            }
            else
            {
                SetStatus(running ? "正在加载所选版本" : "等待 Steam 启动游戏",
                    "加载完成后，这里会显示修改器状态。", Accent);
                return;
            }
        }

        if (state == LaunchState.Ready && running)
            return;
        if (state == LaunchState.Ready)
            FinishGame(null);

        if (running)
        {
            startButton.Enabled = false;
            if (state != LaunchState.Failed)
                SetStatus("Defilade Demo 正在运行", "退出当前游戏后，可在这里切换启动版本。", Accent);
            return;
        }

        bool unverifiedSize;
        string problem = installer.Validate(english, out unverifiedSize);
        startButton.Enabled = problem == null;
        if (problem != null)
            SetStatus("暂时无法启动", problem, ErrorColor);
        else if (state != LaunchState.Failed && unverifiedSize)
            SetStatus("版本尚未适配", "可尝试用最新已验证的补丁启动，也可选择英文原版。", Accent);
        else if (state != LaunchState.Failed)
        {
            string detail = english ? "会自动切换到 Steam 英文原版。" :
                "会自动启用简体中文、战斗 HUD 词条和单人修改器。";
            SetStatus("可以启动", detail, ReadyColor);
        }
    }

    private void Fail(string title, string detail)
    {
        if (launchLog != null)
            launchLog.Write(title + " · " + detail);
        state = LaunchState.Failed;
        SetStatus(title, detail, ErrorColor);
    }

    private void SetStatus(string title, string detail, Color color)
    {
        statusTitle.Text = title;
        statusTitle.ForeColor = color;
        statusDetail.Text = detail;
    }

    private void TrackGameProcess()
    {
        if (gameProcess == null)
        {
            Process candidate = installer.FindGameProcess();
            if (candidate == null)
                return;
            try
            {
                if (candidate.Handle != IntPtr.Zero)
                {
                    gameProcess = candidate;
                    timer.Interval = 700;
                    launchLog.Write("检测到游戏进程 PID " + candidate.Id);
                }
            }
            catch (InvalidOperationException) { }
            catch (Win32Exception) { }
            finally
            {
                if (gameProcess != candidate)
                    candidate.Dispose();
            }
        }
        if (gameProcess != null && gameProcess.HasExited)
        {
            int? exitCode = null;
            try { exitCode = gameProcess.ExitCode; }
            catch (InvalidOperationException) { }
            catch (Win32Exception) { }
            FinishGame(exitCode);
        }
    }

    private void FinishGame(int? exitCode)
    {
        bool ready = state == LaunchState.Ready;
        string code = exitCode.HasValue ? exitCode.Value.ToString() + "（0x"
            + unchecked((uint)exitCode.Value).ToString("X8") + "）" : "未取得";
        launchLog.Write("游戏退出，退出码 " + code);
        launchLog.RecordGameTail();
        StopWatching();
        if (ready && exitCode == 0)
            state = LaunchState.Idle;
        else if (exitCode.HasValue && exitCode != 0)
            Fail("游戏异常退出", "已保存退出码和可读取的游戏日志。");
        else
            Fail(ready ? "游戏已退出" : "游戏在加载完成前退出", "已保存本次启动日志。");
    }

    private void StopWatching()
    {
        watching = false;
        timer.Interval = 700;
        if (gameProcess != null)
        {
            gameProcess.Dispose();
            gameProcess = null;
        }
    }

    private void OpenLog(object sender, EventArgs args)
    {
        try
        {
            string path = watching && File.Exists(launchLog.GamePath) ? launchLog.GamePath : lastLogPath;
            using (Process.Start("notepad.exe", "\"" + path + "\"")) { }
        }
        catch (Exception error)
        {
            MessageBox.Show(this, error.Message, "无法打开日志", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private static void AddLabel(Control parent, string text, int x, int y, int w, int h, float size, Color color)
    {
        var label = new Label { Text = text };
        ConfigureLabel(label, x, y, w, h, size, color);
        parent.Controls.Add(label);
    }

    private static void ConfigureLabel(Label label, int x, int y, int w, int h, float size, Color color)
    {
        label.Bounds = new Rectangle(x, y, w, h);
        label.Font = new Font("Microsoft YaHei UI", size);
        label.ForeColor = color;
        label.UseMnemonic = false;
    }

    private static void ConfigureButton(Button button, string text, int x, int y, int w, Color bg, Color fg)
    {
        button.Text = text;
        button.Bounds = new Rectangle(x, y, w, 40);
        button.FlatStyle = FlatStyle.Flat;
        button.FlatAppearance.BorderSize = 0;
        button.BackColor = bg;
        button.ForeColor = fg;
        button.UseVisualStyleBackColor = false;
    }
}
