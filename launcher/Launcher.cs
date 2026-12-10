using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace MinecraftPortable
{
    internal static class Program
    {
        [STAThread]
        private static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool autoPlay = false;
            string userName = null;
            string lang = null;
            int ram = 0;
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i].ToLowerInvariant();
                if (a == "--play") { autoPlay = true; }
                else if (a == "--username" && i + 1 < args.Length) { userName = args[++i]; }
                else if (a == "--ram" && i + 1 < args.Length) { int.TryParse(args[++i], out ram); }
                else if (a == "--lang" && i + 1 < args.Length) { lang = args[++i]; }
            }
            Application.Run(new LauncherForm(autoPlay, userName, ram, lang));
        }
    }

    /// <summary>Tiny runtime localization helper: S(chinese, english).</summary>
    internal static class L
    {
        public static bool Zh = DetectSystemChinese();

        public static bool DetectSystemChinese()
        {
            CultureInfo ui = CultureInfo.CurrentUICulture;
            string two = ui == null ? "" : ui.TwoLetterISOLanguageName;
            if (string.IsNullOrEmpty(two) || two == "iv")
            {
                CultureInfo ci = CultureInfo.CurrentCulture;
                two = ci == null ? "" : ci.TwoLetterISOLanguageName;
            }
            return two != null && two.StartsWith("zh", StringComparison.OrdinalIgnoreCase);
        }

        public static string S(string chinese, string english)
        {
            return Zh ? chinese : english;
        }
    }

    /// <summary>Version metadata produced by the build script (portable.json).</summary>
    internal sealed class BuildInfo
    {
        public string Minecraft = "";
        public string Fabric = "";
        public string AssetIndex = "";
        public string VersionName = "";
        public string MainClass = "net.fabricmc.loader.impl.launch.knot.KnotClient";
        public string LauncherVersion = "2.0";
        public string JavaMajor = "25";

        public static BuildInfo Load(string path)
        {
            BuildInfo info = new BuildInfo();
            Dictionary<string, string> map = ReadFlatJson(path);
            info.Minecraft = Get(map, "minecraft", info.Minecraft);
            info.Fabric = Get(map, "fabric", info.Fabric);
            info.AssetIndex = Get(map, "assetIndex", info.AssetIndex);
            info.VersionName = Get(map, "versionName", info.VersionName);
            info.MainClass = Get(map, "mainClass", info.MainClass);
            info.LauncherVersion = Get(map, "launcherVersion", info.LauncherVersion);
            info.JavaMajor = Get(map, "javaMajor", info.JavaMajor);
            if (info.VersionName.Length == 0 && info.Minecraft.Length > 0)
            {
                info.VersionName = "fabric-loader-" + info.Fabric + "-" + info.Minecraft;
            }
            return info;
        }

        private static string Get(Dictionary<string, string> map, string key, string fallback)
        {
            string v;
            if (map.TryGetValue(key, out v) && v != null && v.Length > 0) { return v; }
            return fallback;
        }

        /// <summary>Reads a flat JSON object of string/number/bool values without extra dependencies.</summary>
        public static Dictionary<string, string> ReadFlatJson(string path)
        {
            string text = File.ReadAllText(path, Encoding.UTF8);
            Dictionary<string, string> result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            Regex re = new Regex("\"([^\"]+)\"\\s*:\\s*(?:\"([^\"]*)\"|([-+0-9.eE]+)|(true|false))");
            foreach (Match m in re.Matches(text))
            {
                string key = m.Groups[1].Value;
                string val;
                if (m.Groups[2].Success) { val = m.Groups[2].Value; }
                else if (m.Groups[3].Success) { val = m.Groups[3].Value; }
                else { val = m.Groups[4].Value; }
                result[key] = val;
            }
            return result;
        }
    }

    internal sealed class LauncherForm : Form
    {
        private BuildInfo info;
        private readonly string root;
        private readonly string configPath;
        private readonly string mutexName;
        private Mutex mutex;
        private Process gameProcess;

        private TextBox txtName;
        private ComboBox cboRam;
        private Button btnPlay;
        private Button btnFolder;
        private Button btnHelp;
        private Label lblTitle;
        private Label lblStatus;
        private Label lblMem;
        private Label lblName;
        private Label lblRam;
        private Label lblHint;
        private Label lblSub;
        private LinkLabel lnkLang;
        private bool languageExplicit;
        private bool autoPlayPending;
        private string pendingName;
        private int pendingRam;

        [StructLayout(LayoutKind.Sequential)]
        private struct MEMORYSTATUSEX
        {
            public uint dwLength;
            public uint dwMemoryLoad;
            public ulong ullTotalPhys;
            public ulong ullAvailPhys;
            public ulong ullTotalPageFile;
            public ulong ullAvailPageFile;
            public ulong ullTotalVirtual;
            public ulong ullAvailVirtual;
            public ulong ullAvailExtendedVirtual;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

        private static long TotalPhysicalMemory()
        {
            MEMORYSTATUSEX m = new MEMORYSTATUSEX();
            m.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
            if (GlobalMemoryStatusEx(ref m)) { return (long)m.ullTotalPhys; }
            return 8L * 1024 * 1024 * 1024;
        }

        public LauncherForm(bool autoPlay, string userName, int ram, string lang)
        {
            root = Path.GetDirectoryName(Application.ExecutablePath);
            configPath = Path.Combine(root, "launcher.ini");
            autoPlayPending = autoPlay;
            pendingName = userName;
            pendingRam = ram;

            string infoPath = Path.Combine(root, "portable.json");
            if (!File.Exists(infoPath))
            {
                MessageBox.Show("portable.json is missing.\r\n\r\nThis package is incomplete - please extract the whole archive again.\r\n" +
                                "缺少 portable.json，便携包不完整，请重新完整解压。",
                    "Minecraft Portable", MessageBoxButtons.OK, MessageBoxIcon.Error);
                Environment.Exit(1);
            }
            info = BuildInfo.Load(infoPath);

            if (!string.IsNullOrEmpty(lang))
            {
                ApplyLangOverride(lang);
                languageExplicit = true;
            }

            byte[] key = Encoding.UTF8.GetBytes(root.ToLowerInvariant());
            byte[] hash = MD5.Create().ComputeHash(key);
            mutexName = "MCPortable_" + BitConverter.ToString(hash, 0, 8).Replace("-", "");

            bool created;
            mutex = new Mutex(true, mutexName, out created);
            if (!created)
            {
                MessageBox.Show(L.S("Minecraft " + info.Minecraft + " 已经在运行中。\r\n\r\n如果启动器窗口看不到，请检查任务栏。",
                                    "Minecraft " + info.Minecraft + " is already running.\r\n\r\nIf you cannot see the launcher window, check the taskbar."),
                    L.S("Minecraft " + info.Minecraft + " 便携版", "Minecraft " + info.Minecraft + " Portable"),
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
                Environment.Exit(0);
            }

            BuildUi();
            LoadConfig();
            this.FormClosed += delegate { if (mutex != null) { mutex.ReleaseMutex(); mutex.Dispose(); } };
        }

        private static void ApplyLangOverride(string lang)
        {
            string l = lang.Trim().ToLowerInvariant();
            if (l.StartsWith("zh")) { L.Zh = true; }
            else if (l.StartsWith("en")) { L.Zh = false; }
        }

        private string TitleText()
        {
            return L.S("Minecraft " + info.Minecraft + " 便携版", "Minecraft " + info.Minecraft + " Portable");
        }

        private void BuildUi()
        {
            this.ClientSize = new Size(468, 392);
            this.FormBorderStyle = FormBorderStyle.FixedSingle;
            this.MaximizeBox = false;
            this.StartPosition = FormStartPosition.CenterScreen;
            this.BackColor = Color.FromArgb(24, 24, 24);
            this.ForeColor = Color.White;
            try { this.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); }
            catch { }

            Font fTitle = new Font("Microsoft YaHei UI", 19F, FontStyle.Bold);
            Font fSub = new Font("Microsoft YaHei UI", 9F);
            Font fLabel = new Font("Microsoft YaHei UI", 9.5F);
            Font fSmall = new Font("Microsoft YaHei UI", 8.5F);

            lblTitle = new Label();
            lblTitle.Font = fTitle;
            lblTitle.ForeColor = Color.FromArgb(235, 235, 235);
            lblTitle.AutoSize = true;
            lblTitle.Location = new Point(24, 18);
            this.Controls.Add(lblTitle);

            lblSub = new Label();
            lblSub.Font = fSub;
            lblSub.ForeColor = Color.FromArgb(150, 150, 150);
            lblSub.AutoSize = true;
            lblSub.Location = new Point(27, 62);
            this.Controls.Add(lblSub);

            PictureBox icon = new PictureBox();
            icon.Image = this.Icon == null ? null : this.Icon.ToBitmap();
            icon.SizeMode = PictureBoxSizeMode.Zoom;
            icon.Location = new Point(374, 16);
            icon.Size = new Size(68, 68);
            this.Controls.Add(icon);

            Panel line = new Panel();
            line.BackColor = Color.FromArgb(60, 133, 39);
            line.Location = new Point(27, 96);
            line.Size = new Size(414, 2);
            this.Controls.Add(line);

            lblName = new Label();
            lblName.Font = fLabel;
            lblName.ForeColor = Color.FromArgb(200, 200, 200);
            lblName.AutoSize = true;
            lblName.Location = new Point(27, 112);
            this.Controls.Add(lblName);

            txtName = new TextBox();
            txtName.Font = new Font("Consolas", 11F);
            txtName.Location = new Point(27, 134);
            txtName.Size = new Size(238, 26);
            txtName.BackColor = Color.FromArgb(44, 44, 44);
            txtName.ForeColor = Color.White;
            txtName.BorderStyle = BorderStyle.FixedSingle;
            txtName.MaxLength = 16;
            this.Controls.Add(txtName);

            lblRam = new Label();
            lblRam.Font = fLabel;
            lblRam.ForeColor = Color.FromArgb(200, 200, 200);
            lblRam.AutoSize = true;
            lblRam.Location = new Point(27, 172);
            this.Controls.Add(lblRam);

            cboRam = new ComboBox();
            cboRam.Font = new Font("Microsoft YaHei UI", 9.5F);
            cboRam.DropDownStyle = ComboBoxStyle.DropDownList;
            cboRam.Location = new Point(27, 194);
            cboRam.Size = new Size(120, 25);
            cboRam.FlatStyle = FlatStyle.Flat;
            cboRam.BackColor = Color.FromArgb(44, 44, 44);
            cboRam.ForeColor = Color.White;
            this.Controls.Add(cboRam);

            lblMem = new Label();
            lblMem.Font = fSmall;
            lblMem.ForeColor = Color.FromArgb(140, 140, 140);
            lblMem.AutoSize = true;
            lblMem.Location = new Point(160, 199);
            this.Controls.Add(lblMem);

            lblHint = new Label();
            lblHint.Font = fSmall;
            lblHint.ForeColor = Color.FromArgb(140, 140, 140);
            lblHint.AutoSize = true;
            lblHint.Location = new Point(27, 230);
            this.Controls.Add(lblHint);

            btnPlay = new Button();
            btnPlay.Font = new Font("Microsoft YaHei UI", 11F, FontStyle.Bold);
            btnPlay.Location = new Point(27, 258);
            btnPlay.Size = new Size(200, 46);
            btnPlay.FlatStyle = FlatStyle.Flat;
            btnPlay.FlatAppearance.BorderSize = 0;
            btnPlay.BackColor = Color.FromArgb(60, 133, 39);
            btnPlay.ForeColor = Color.White;
            btnPlay.Cursor = Cursors.Hand;
            btnPlay.Click += delegate { Play(); };
            this.Controls.Add(btnPlay);

            btnFolder = new Button();
            btnFolder.Font = new Font("Microsoft YaHei UI", 9F);
            btnFolder.Location = new Point(237, 258);
            btnFolder.Size = new Size(98, 46);
            btnFolder.FlatStyle = FlatStyle.Flat;
            btnFolder.FlatAppearance.BorderColor = Color.FromArgb(70, 70, 70);
            btnFolder.BackColor = Color.FromArgb(40, 40, 40);
            btnFolder.ForeColor = Color.FromArgb(220, 220, 220);
            btnFolder.Cursor = Cursors.Hand;
            btnFolder.Click += delegate
            {
                string gameDir = Path.Combine(root, "game");
                if (Directory.Exists(gameDir)) { Process.Start("explorer.exe", "\"" + gameDir + "\""); }
            };
            this.Controls.Add(btnFolder);

            btnHelp = new Button();
            btnHelp.Font = new Font("Microsoft YaHei UI", 9F);
            btnHelp.Location = new Point(343, 258);
            btnHelp.Size = new Size(98, 46);
            btnHelp.FlatStyle = FlatStyle.Flat;
            btnHelp.FlatAppearance.BorderColor = Color.FromArgb(70, 70, 70);
            btnHelp.BackColor = Color.FromArgb(40, 40, 40);
            btnHelp.ForeColor = Color.FromArgb(220, 220, 220);
            btnHelp.Cursor = Cursors.Hand;
            btnHelp.Click += delegate { OpenReadMe(); };
            this.Controls.Add(btnHelp);

            lblStatus = new Label();
            lblStatus.Font = fSmall;
            lblStatus.ForeColor = Color.FromArgb(160, 160, 160);
            lblStatus.AutoSize = false;
            lblStatus.Location = new Point(27, 320);
            lblStatus.Size = new Size(330, 44);
            this.Controls.Add(lblStatus);

            lnkLang = new LinkLabel();
            lnkLang.Font = fSmall;
            lnkLang.LinkColor = Color.FromArgb(120, 190, 100);
            lnkLang.ActiveLinkColor = Color.FromArgb(160, 220, 140);
            lnkLang.VisitedLinkColor = Color.FromArgb(120, 190, 100);
            lnkLang.LinkBehavior = LinkBehavior.HoverUnderline;
            lnkLang.AutoSize = true;
            lnkLang.Location = new Point(372, 322);
            lnkLang.Click += delegate
            {
                L.Zh = !L.Zh;
                languageExplicit = true;
                SaveConfig(txtName.Text.Trim(), cboRam.SelectedIndex + 1);
                ApplyLanguage();
            };
            this.Controls.Add(lnkLang);

            this.AcceptButton = btnPlay;
            ApplyLanguage();
        }

        private void ApplyLanguage()
        {
            this.Text = TitleText();
            lblTitle.Text = "Minecraft " + info.Minecraft;
            lblSub.Text = L.S("便携版  ·  Fabric Loader " + info.Fabric + "  ·  Java " + info.JavaMajor + " 内置运行时",
                              "Portable  ·  Fabric Loader " + info.Fabric + "  ·  Bundled Java " + info.JavaMajor);
            lblName.Text = L.S("玩家名称", "Player name");
            lblRam.Text = L.S("内存分配", "Memory");
            lblHint.Text = L.S("离线模式：使用自定义名称登录，支持单人游戏与局域网联机。",
                               "Offline mode: custom username, single-player and LAN supported.");
            btnPlay.Text = L.S("开始游戏", "Play");
            btnFolder.Text = L.S("游戏目录", "Game folder");
            btnHelp.Text = L.S("说明", "Read me");
            lnkLang.Text = L.S("English", "中文");
            lblStatus.Text = L.S("就绪", "Ready");
        }

        private long totalRamBytes;

        private void LoadConfig()
        {
            totalRamBytes = TotalPhysicalMemory();
            int totalGb = (int)(totalRamBytes / (1024L * 1024L * 1024L));
            if (totalGb < 1) { totalGb = 1; }

            string name = "Player";
            int ram = 0;
            string lang = null;
            try
            {
                if (File.Exists(configPath))
                {
                    string[] lines = File.ReadAllLines(configPath);
                    foreach (string raw in lines)
                    {
                        string l = raw.Trim();
                        int eq = l.IndexOf('=');
                        if (eq <= 0) { continue; }
                        string k = l.Substring(0, eq).Trim().ToLowerInvariant();
                        string v = l.Substring(eq + 1).Trim();
                        if (k == "username" && v.Length > 0) { name = v; }
                        if (k == "ram") { int.TryParse(v, out ram); }
                        if (k == "language") { lang = v; }
                    }
                }
            }
            catch { }

            if (!string.IsNullOrEmpty(lang))
            {
                ApplyLangOverride(lang);
                languageExplicit = true;
                ApplyLanguage();
            }

            if (!string.IsNullOrEmpty(pendingName)) { name = pendingName; }
            if (pendingRam > 0) { ram = pendingRam; }

            int maxRam = Math.Min(64, Math.Max(2, totalGb - 1));
            cboRam.Items.Clear();
            for (int g = 1; g <= maxRam; g++) { cboRam.Items.Add(g + " GB"); }

            if (ram <= 0)
            {
                int preferred = totalGb / 2;
                if (preferred < 2) { preferred = 2; }
                if (preferred > 4) { preferred = 4; }
                if (preferred > maxRam) { preferred = maxRam; }
                ram = preferred;
            }
            if (ram > maxRam) { ram = maxRam; }
            if (ram < 1) { ram = 1; }

            txtName.Text = name;
            cboRam.SelectedIndex = ram - 1;
            lblMem.Text = L.S("检测到 " + totalGb + " GB 物理内存（建议 4 GB 左右）",
                              "Detected " + totalGb + " GB RAM (4 GB recommended)");

            if (autoPlayPending)
            {
                this.Shown += delegate { Play(); };
            }
        }

        private void SaveConfig(string name, int ram)
        {
            try
            {
                StringBuilder sb = new StringBuilder();
                sb.Append("username=").Append(name).Append("\r\n");
                sb.Append("ram=").Append(ram).Append("\r\n");
                if (languageExplicit) { sb.Append("language=").Append(L.Zh ? "zh" : "en").Append("\r\n"); }
                File.WriteAllText(configPath, sb.ToString(), Encoding.UTF8);
            }
            catch { }
        }

        private static string QuoteArg(string s)
        {
            if (s.Length == 0) { return "\"\""; }
            StringBuilder sb = new StringBuilder();
            sb.Append('"');
            int backslashes = 0;
            for (int i = 0; i < s.Length; i++)
            {
                char c = s[i];
                if (c == '\\') { backslashes++; sb.Append(c); }
                else if (c == '"')
                {
                    sb.Append('\\', backslashes + 1);
                    sb.Append('"');
                    backslashes = 0;
                }
                else { sb.Append(c); backslashes = 0; }
            }
            if (backslashes > 0) { sb.Append('\\', backslashes); }
            sb.Append('"');
            return sb.ToString();
        }

        private static string OfflineUuid(string name)
        {
            MD5 md5 = MD5.Create();
            byte[] hash = md5.ComputeHash(Encoding.UTF8.GetBytes("OfflinePlayer:" + name));
            hash[6] = (byte)((hash[6] & 0x0F) | 0x30);
            hash[8] = (byte)((hash[8] & 0x3F) | 0x80);
            string hex = BitConverter.ToString(hash).Replace("-", "").ToLowerInvariant();
            return hex.Substring(0, 8) + "-" + hex.Substring(8, 4) + "-" + hex.Substring(12, 4) + "-" +
                   hex.Substring(16, 4) + "-" + hex.Substring(20, 12);
        }

        private static bool ValidName(string name)
        {
            if (string.IsNullOrEmpty(name) || name.Length < 1 || name.Length > 16) { return false; }
            for (int i = 0; i < name.Length; i++)
            {
                char c = name[i];
                bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
                if (!ok) { return false; }
            }
            return true;
        }

        private void OpenReadMe()
        {
            string zh = Path.Combine(root, "ReadMe!.txt");
            string en = Path.Combine(root, "ReadMe (English).txt");
            string preferred = L.Zh ? zh : en;
            string fallback = L.Zh ? en : zh;
            try
            {
                if (File.Exists(preferred)) { Process.Start(preferred); }
                else if (File.Exists(fallback)) { Process.Start(fallback); }
                else
                {
                    MessageBox.Show(L.S("未找到 ReadMe 说明文件。", "The ReadMe file was not found."), TitleText(),
                        MessageBoxButtons.OK, MessageBoxIcon.Information);
                }
            }
            catch { }
        }

        private void Play()
        {
            if (gameProcess != null && !gameProcess.HasExited)
            {
                lblStatus.Text = L.S("游戏已经在运行中。", "The game is already running.");
                return;
            }

            string name = txtName.Text.Trim();
            if (!ValidName(name))
            {
                MessageBox.Show(L.S("玩家名称只能包含英文字母、数字和下划线，长度 1-16 个字符。",
                                    "Player name may only contain letters, digits and underscores (1-16 characters)."),
                    L.S("名称无效", "Invalid name"), MessageBoxButtons.OK, MessageBoxIcon.Warning);
                txtName.Focus();
                txtName.SelectAll();
                return;
            }

            int ram = cboRam.SelectedIndex + 1;
            SaveConfig(name, ram);

            string javaw = Path.Combine(root, @"runtime\jre\bin\javaw.exe");
            string clientJar = Path.Combine(root, Path.Combine(@"versions\" + info.Minecraft, info.Minecraft + ".jar"));
            string assetIndex = Path.Combine(root, Path.Combine(@"assets\indexes", info.AssetIndex + ".json"));
            string libRoot = Path.Combine(root, "libraries");

            if (!File.Exists(javaw))
            {
                Fail(L.S("缺少内置 Java 运行时：\r\n" + javaw + "\r\n\r\n请重新解压完整的便携版压缩包。",
                         "The bundled Java runtime is missing:\r\n" + javaw + "\r\n\r\nPlease extract the full portable package."));
                return;
            }
            if (!File.Exists(clientJar))
            {
                Fail(L.S("缺少 Minecraft 客户端文件：\r\n" + clientJar,
                         "The Minecraft client jar is missing:\r\n" + clientJar));
                return;
            }
            if (!File.Exists(assetIndex))
            {
                Fail(L.S("缺少游戏资源索引：\r\n" + assetIndex,
                         "The asset index is missing:\r\n" + assetIndex));
                return;
            }
            if (!Directory.Exists(libRoot))
            {
                Fail(L.S("缺少游戏依赖库目录：\r\n" + libRoot,
                         "The libraries folder is missing:\r\n" + libRoot));
                return;
            }

            List<string> jars;
            try
            {
                jars = new List<string>(Directory.GetFiles(libRoot, "*.jar", SearchOption.AllDirectories));
            }
            catch (Exception ex)
            {
                Fail(L.S("读取依赖库失败：\r\n" + ex.Message, "Failed to read libraries:\r\n" + ex.Message));
                return;
            }
            jars.RemoveAll(delegate(string p)
            {
                return Path.GetFileName(p).IndexOf("-natives-", StringComparison.OrdinalIgnoreCase) >= 0;
            });
            jars.Sort(StringComparer.OrdinalIgnoreCase);
            jars.Add(clientJar);

            List<string> rel = new List<string>(jars.Count);
            foreach (string j in jars)
            {
                rel.Add(j.StartsWith(root, StringComparison.OrdinalIgnoreCase)
                    ? j.Substring(root.Length).TrimStart('\\')
                    : j);
            }
            string classpath = string.Join(";", rel.ToArray());

            string gameDir = Path.Combine(root, "game");
            if (!Directory.Exists(gameDir)) { Directory.CreateDirectory(gameDir); }
            string logsDir = Path.Combine(root, "logs");
            if (!Directory.Exists(logsDir)) { Directory.CreateDirectory(logsDir); }

            try
            {
                string optionsPath = Path.Combine(gameDir, "options.txt");
                if (!File.Exists(optionsPath))
                {
                    File.WriteAllText(optionsPath, "lang:" + (L.Zh ? "zh_cn" : "en_us") + "\r\n", new UTF8Encoding(false));
                }
            }
            catch { }

            List<string> a = new List<string>();
            a.Add("-XX:StackShadowPages=32");
            a.Add("--enable-native-access=ALL-UNNAMED");
            a.Add("--add-exports");
            a.Add("java.base/jdk.internal.misc=ALL-UNNAMED");
            a.Add("-Xmx" + ram + "G");
            a.Add(@"-Djava.library.path=natives\java");
            a.Add(@"-Djna.tmpdir=natives\jna");
            a.Add(@"-Dorg.lwjgl.system.SharedLibraryExtractPath=natives\lwjgl");
            a.Add(@"-Dorg.lwjgl.librarypath=natives\java");
            a.Add(@"-Dio.netty.native.workdir=natives\netty");
            a.Add("-Dminecraft.launcher.brand=MCPortable");
            a.Add("-Dminecraft.launcher.version=" + info.LauncherVersion);
            a.Add("-DFabricMcEmu= net.minecraft.client.main.Main ");
            a.Add("-cp");
            a.Add(classpath);
            a.Add(info.MainClass);
            a.Add("--username");
            a.Add(name);
            a.Add("--version");
            a.Add(info.VersionName);
            a.Add("--gameDir");
            a.Add("game");
            a.Add("--assetsDir");
            a.Add("assets");
            a.Add("--assetIndex");
            a.Add(info.AssetIndex);
            a.Add("--uuid");
            a.Add(OfflineUuid(name));
            a.Add("--accessToken");
            a.Add("0");
            a.Add("--clientId");
            a.Add("0");
            a.Add("--xuid");
            a.Add("0");
            a.Add("--versionType");
            a.Add("release");

            StringBuilder cmd = new StringBuilder();
            for (int i = 0; i < a.Count; i++)
            {
                if (i > 0) { cmd.Append(' '); }
                cmd.Append(QuoteArg(a[i]));
            }

            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = javaw;
                psi.Arguments = cmd.ToString();
                psi.WorkingDirectory = root;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                gameProcess = Process.Start(psi);
                gameProcess.EnableRaisingEvents = true;
                gameProcess.Exited += new EventHandler(GameExited);

                btnPlay.Enabled = false;
                btnPlay.Text = L.S("游戏运行中…", "Running…");
                lblStatus.Text = L.S("正在启动 Minecraft " + info.Minecraft + "（Fabric " + info.Fabric + "，" + ram + " GB 内存）…\r\n首次启动需要生成资源索引，请耐心等待。",
                                     "Starting Minecraft " + info.Minecraft + " (Fabric " + info.Fabric + ", " + ram + " GB RAM)…\r\nFirst launch builds the asset index and may take a while.");
                this.Text = L.S("Minecraft " + info.Minecraft + " 便携版 — 游戏运行中",
                                "Minecraft " + info.Minecraft + " Portable — Running");
                this.WindowState = FormWindowState.Minimized;
            }
            catch (Exception ex)
            {
                Fail(L.S("启动失败：\r\n" + ex.Message, "Failed to start the game:\r\n" + ex.Message));
            }
        }

        private void GameExited(object sender, EventArgs e)
        {
            if (this.IsDisposed) { return; }
            try
            {
                this.BeginInvoke(new MethodInvoker(delegate
                {
                    btnPlay.Enabled = true;
                    btnPlay.Text = L.S("开始游戏", "Play");
                    this.Text = TitleText();
                    if (this.WindowState == FormWindowState.Minimized)
                    {
                        this.WindowState = FormWindowState.Normal;
                    }
                    this.Activate();
                    int code = -1;
                    try { code = gameProcess.ExitCode; }
                    catch { }
                    if (code == 0)
                    {
                        lblStatus.Text = L.S("游戏已正常退出。", "The game exited normally.");
                    }
                    else
                    {
                        lblStatus.Text = L.S("游戏已退出（代码 " + code + "）。如果未能进入主菜单，请查看 logs\\latest.log。",
                                             "The game exited (code " + code + "). If it did not reach the main menu, check logs\\latest.log.");
                    }
                }));
            }
            catch { }
        }

        private void Fail(string message)
        {
            MessageBox.Show(message, TitleText(), MessageBoxButtons.OK, MessageBoxIcon.Error);
            lblStatus.Text = L.S("启动失败，请检查文件是否完整。", "Launch failed. Please verify the package is complete.");
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (gameProcess != null && !gameProcess.HasExited && e.CloseReason == CloseReason.UserClosing)
            {
                DialogResult r = MessageBox.Show(
                    L.S("游戏正在运行。\r\n关闭启动器不会关闭游戏。确定要关闭启动器吗？",
                        "The game is running.\r\nClosing the launcher will not close the game. Close the launcher anyway?"),
                    TitleText(), MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                if (r != DialogResult.Yes) { e.Cancel = true; return; }
            }
            base.OnFormClosing(e);
        }
    }
}
