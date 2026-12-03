// NetworkGuard bootstrapper. Compile with .NET Framework csc; no external runtime download.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

internal static class Setup {
    private static readonly SecurityIdentifier Admin = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
    private static readonly SecurityIdentifier SystemSid = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
    private static readonly HashSet<string> Expected = new HashSet<string>(new string[] {
        "guard.ps1","controller.ps1","settings-lib.ps1","history-lib.ps1","localization.ps1","probe-lib.ps1","wpf-ui.ps1",
        "workbench.ps1","policy-lib.ps1","preferences-lib.ps1","apply-settings.ps1",
        "report.ps1","tray.ps1","update.ps1","install.ps1","uninstall.ps1","config.example.json","setup.cmd",
        "README.md","README.en.md","LICENSE","CHANGELOG.md","SECURITY.md"
    }, StringComparer.Ordinal);
    private static bool Chinese = CultureInfo.CurrentUICulture.Name.StartsWith("zh", StringComparison.OrdinalIgnoreCase);
    private static string T(string en, string zh) { return Chinese ? zh : en; }
    private static string Sha256(Stream stream) {
        using (var sha = SHA256.Create()) {
            return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
        }
    }
    private static MemoryStream GetPayload() {
        var mem = new MemoryStream();
        try {
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("NetworkGuard.Payload.zip")) {
                if (stream == null || stream.Length > 16*1024*1024) throw new InvalidDataException("Embedded package missing or too large");
                stream.CopyTo(mem);
            }
            mem.Position = 0;
            if (!String.Equals(Sha256(mem), BuildInfo.PayloadSha256, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("Embedded package checksum mismatch");
            mem.Position = 0;
            return mem;
        } catch { mem.Dispose(); throw; }
    }
    private static void CheckArchive(ZipArchive zip) {
        if (zip.Entries.Count != Expected.Count) throw new InvalidDataException("Unexpected package file count");
        var seen = new HashSet<string>(StringComparer.Ordinal);
        long total = 0;
        foreach (var e in zip.Entries) {
            if (!Expected.Contains(e.FullName) || !seen.Add(e.FullName) || e.Name != e.FullName || e.Length > 4*1024*1024)
                throw new InvalidDataException("Unsafe or unexpected package entry");
            total += e.Length;
            if (total > 16*1024*1024) throw new InvalidDataException("Expanded package too large");
        }
    }
    private static void VerifyPackage() {
        using (var payload = GetPayload())
        using (var zip = new ZipArchive(payload, ZipArchiveMode.Read, false)) {
            CheckArchive(zip);
            foreach (var e in zip.Entries) {
                using (var stream = e.Open()) {
                    var buffer = new byte[8192]; long n=0; int read;
                    while ((read=stream.Read(buffer,0,buffer.Length))>0) { n+=read; if(n>e.Length) throw new InvalidDataException("Unexpected expanded length"); }
                    if(n!=e.Length) throw new InvalidDataException("Truncated entry");
                }
            }
        }
    }
    private static bool IsAdmin() {
        using (var id=WindowsIdentity.GetCurrent()) return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator);
    }
    private static string CreateStage() {
        var programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        if (String.IsNullOrWhiteSpace(programFiles) || !Directory.Exists(programFiles) ||
            (File.GetAttributes(programFiles) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Program Files is unavailable or unsafe");
        var security = new DirectorySecurity();
        security.SetAccessRuleProtection(true,false); security.SetOwner(Admin);
        var inherit = InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit;
        security.AddAccessRule(new FileSystemAccessRule(Admin,FileSystemRights.FullControl,inherit,PropagationFlags.None,AccessControlType.Allow));
        security.AddAccessRule(new FileSystemAccessRule(SystemSid,FileSystemRights.FullControl,inherit,PropagationFlags.None,AccessControlType.Allow));
        var stage = Path.Combine(programFiles,"NetworkGuardSetup-"+Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(stage,security);
        var actual=Directory.GetAccessControl(stage);
        if(!actual.AreAccessRulesProtected || !actual.GetOwner(typeof(SecurityIdentifier)).Equals(Admin)) throw new IOException("Unsafe setup staging ACL");
        return stage;
    }
    private static void Extract(string stage) {
        using (var payload = GetPayload())
        using (var zip = new ZipArchive(payload,ZipArchiveMode.Read,false)) {
            CheckArchive(zip);
            foreach(var e in zip.Entries) {
                var path=Path.Combine(stage,e.FullName);
                using(var input=e.Open())
                using(var output=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                    var buffer=new byte[8192]; long total=0; int n;
                    while((n=input.Read(buffer,0,buffer.Length))>0) {total+=n;if(total>e.Length)throw new InvalidDataException("Unexpected expanded size");output.Write(buffer,0,n);}
                    if(total!=e.Length)throw new InvalidDataException("Truncated package entry");
                }
                var acl=File.GetAccessControl(path);acl.SetOwner(Admin);File.SetAccessControl(path,acl);
            }
        }
    }
    private static string RunInstall(string language, bool safeAuto) {
        if (!IsAdmin()) throw new UnauthorizedAccessException("Administrator privileges required");
        if (language != "" && language != "auto" && language != "zh-CN" && language != "en-US") throw new ArgumentException("Invalid language");
        string stage = null;
        try {
            stage=CreateStage();Extract(stage);
            var exe=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
            var args="-NoLogo -NoProfile -NonInteractive -STA -ExecutionPolicy RemoteSigned -File \""+Path.Combine(stage,"install.ps1")+"\" -Start";
            if(language!="")args+=" -Language "+language;
            if(safeAuto)args+=" -SafeAuto";
            var info=new ProcessStartInfo(exe,args){WorkingDirectory=stage,UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true};
            using(var proc=Process.Start(info)) {
                var output=proc.StandardOutput.ReadToEndAsync();var errors=proc.StandardError.ReadToEndAsync();
                proc.WaitForExit();Task.WaitAll(output,errors);
                var log=output.Result+Environment.NewLine+errors.Result;
                if(proc.ExitCode!=0)throw new InvalidOperationException("Installer exit code "+proc.ExitCode.ToString(CultureInfo.InvariantCulture)+Environment.NewLine+log);
                return log;
            }
        } finally {if(stage!=null){try{Directory.Delete(stage,true);}catch{}}}
    }
    [STAThread]
    public static int Main(string[] args) {
        // Explicit noninteractive switches are deliberately restricted to the trusted embedded payload.
        try {
            if(args.Length==1 && args[0]=="--verify"){VerifyPackage();return 0;}
            if(args.Length>=1 && args[0]=="--install"){
                string lang="";
                if(args.Length==3 && args[1]=="--language")lang=args[2];
                else if(args.Length!=1)return 64;
                try {RunInstall(lang,false);return 0;}catch{return 1;}
            }
            if(args.Length!=0)return 64;
            VerifyPackage();
            Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
            using(var form=new SetupForm())Application.Run(form);
            return formResult;
        }catch(Exception ex){if(args.Length==0)MessageBox.Show(ex.Message,"NetworkGuard",MessageBoxButtons.OK,MessageBoxIcon.Error);return 1;}
    }
    private static int formResult=0;
    private sealed class SetupForm:Form {
        private readonly TableLayoutPanel layout;
        private readonly Label title, subtitle, warning, path, languageLabel, status;
        private readonly ComboBox language;
        private readonly CheckBox safe;
        private readonly Button install, cancel;
        private readonly TextBox details;
        private bool busy;
        internal SetupForm(){
            Text="NetworkGuard Setup";StartPosition=FormStartPosition.CenterScreen;
            ClientSize=new Size(690,520);MinimumSize=new Size(630,520);Font=new Font("Segoe UI",10);
            BackColor=Color.FromArgb(243,246,250);ForeColor=Color.FromArgb(20,43,66);AutoScaleMode=AutoScaleMode.Dpi;
            layout=new TableLayoutPanel(){Dock=DockStyle.Fill,Padding=new Padding(25),ColumnCount=1,RowCount=9};
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            foreach(var height in new int[]{38,32,52,44,29,43,40})layout.RowStyles.Add(new RowStyle(SizeType.Absolute,height));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));layout.RowStyles.Add(new RowStyle(SizeType.Absolute,54));Controls.Add(layout);
            title=MakeLabel(24,true);title.ForeColor=Color.FromArgb(23,104,170);layout.Controls.Add(title,0,0);
            subtitle=MakeLabel(11,false);layout.Controls.Add(subtitle,0,1);
            warning=MakeLabel(10,false);warning.ForeColor=Color.FromArgb(163,93,16);layout.Controls.Add(warning,0,2);
            path=MakeLabel(10,false);layout.Controls.Add(path,0,3);
            languageLabel=MakeLabel(10,true);layout.Controls.Add(languageLabel,0,4);
            language=new ComboBox(){DropDownStyle=ComboBoxStyle.DropDownList,Dock=DockStyle.Fill,Font=new Font("Segoe UI",11)};
            language.Items.AddRange(new object[]{"Keep current / 保留现有语言","System / 跟随系统","简体中文","English"});language.SelectedIndex=0;
            layout.Controls.Add(language,0,5);
            safe=new CheckBox(){Dock=DockStyle.Fill,AutoSize=false};layout.Controls.Add(safe,0,6);
            var panel=new TableLayoutPanel(){Dock=DockStyle.Fill,ColumnCount=1,RowCount=2};
            panel.RowStyles.Add(new RowStyle(SizeType.Absolute,28));panel.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            status=MakeLabel(10,false);panel.Controls.Add(status,0,0);
            details=new TextBox(){Dock=DockStyle.Fill,Multiline=true,ReadOnly=true,ScrollBars=ScrollBars.Vertical,Visible=false,Font=new Font("Consolas",9)};
            panel.Controls.Add(details,0,1);layout.Controls.Add(panel,0,7);
            var buttons=new FlowLayoutPanel(){Dock=DockStyle.Fill,FlowDirection=FlowDirection.RightToLeft,Padding=new Padding(0,8,0,0)};
            install=new Button(){Size=new Size(150,38),FlatStyle=FlatStyle.Flat,BackColor=Color.FromArgb(23,104,170),ForeColor=Color.White};
            install.FlatAppearance.BorderSize=0;
            cancel=new Button(){Size=new Size(120,38),FlatStyle=FlatStyle.Flat};buttons.Controls.Add(install);buttons.Controls.Add(cancel);layout.Controls.Add(buttons,0,8);
            language.SelectedIndexChanged+=(s,e)=>{Chinese=language.SelectedIndex==2||(language.SelectedIndex<=1&&CultureInfo.CurrentUICulture.Name.StartsWith("zh",StringComparison.OrdinalIgnoreCase));RefreshText();};
            cancel.Click+=(s,e)=>Close();
            install.Click+=InstallClick;
            FormClosing+=(s,e)=>{if(busy)e.Cancel=true;};
            RefreshText();
        }
        private Label MakeLabel(float size,bool bold){return new Label(){Dock=DockStyle.Fill,Font=new Font("Segoe UI",size,bold?FontStyle.Bold:FontStyle.Regular),AutoSize=false,TextAlign=ContentAlignment.MiddleLeft};}
        private void RefreshText(){
            title.Text=T("NetworkGuard setup","NetworkGuard 安装向导");
            subtitle.Text=T("Install or upgrade  ·  "+BuildInfo.Version,"安装或升级  ·  "+BuildInfo.Version);
            warning.Text=T("Unsigned prerelease. Verify the published checksum and review the source before proceeding.","未签名候选版。请核对发布校验值并审查源码，再继续安装。");
            path.Text=T("Preserves existing settings and history. Uses the registered protected directory, or Program Files on first install.","保留现有配置和历史记录。沿用已注册的受保护目录；首次安装使用 Program Files。");
            languageLabel.Text=T("Application language","软件界面语言");
            safe.Text=T("Enable conservative automatic recovery (optional)","启用保守的自动恢复（可选）");
            install.Text=T("Install / upgrade","安装 / 升级");cancel.Text=T("Cancel","取消");
            status.Text=T("Ready. Monitoring is the default for a new installation.","准备就绪。首次安装默认仅监控。");
        }
        private async void InstallClick(object sender,EventArgs e){
            if(busy)return;
            string lang=language.SelectedIndex==1?"auto":language.SelectedIndex==2?"zh-CN":language.SelectedIndex==3?"en-US":"";
            bool enabled=safe.Checked;
            busy=true;install.Enabled=false;cancel.Enabled=false;language.Enabled=false;safe.Enabled=false;
            status.Text=T("Installing and verifying the new watchdog and tray...","正在安装并验证新的守护进程与托盘…");
            try {
                string log=await Task.Run(()=>RunInstall(lang,enabled));
                details.Text=log;details.Visible=true;formResult=0;
                status.Text=T("Installation completed. Open NetworkGuard in the notification area.","安装完成。请从系统通知区域打开 NetworkGuard。");
                cancel.Text=T("Close","关闭");cancel.Enabled=true;
            } catch(Exception ex) {
                details.Text=ex.Message;details.Visible=true;formResult=1;
                status.Text=T("Setup failed. See details below.","安装失败，请查看下方详情。");
                install.Enabled=true;cancel.Enabled=true;language.Enabled=true;safe.Enabled=true;
            } finally {busy=false;}
        }
    }
}
