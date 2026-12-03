# NetworkGuard · Windows 网络守护

面向 Clash Verge Rev / Mihomo 的本地 Windows 网络诊断与保守自愈工具。基于 Windows PowerShell 5.1 + WPF/XAML，托盘保留原生 Windows 通知图标，无需额外运行库。

**当前版本：1.0.0-rc.4（预发布）**。稳定版仍需要受控实机故障恢复和长期兼容性验收。

## 功能

- 物理网卡、IP、路由、DNS、HTTPS、代理端口检测。物理断网时等待恢复，不重启网卡。
- 独立 Google 204 连通性检测，显示探测路径、HTTP 状态、耗时、最近检测时间及异常类型。Google 单独失败不触发整体断网修复。普通联网目标默认为百度和 Example；旧默认微软站点在升级时被移除，自定义目标保留。
- WPF 单窗口工作台：概览、设置、历史、诊断和更新在同一窗口内切换；中文 / English / 跟随系统语言。语言、主题和通知为当前用户的即时偏好，无须管理员授权或重启。
- 受保护的后台策略仅在有实际变化并点击应用时请求一次管理员授权。固定的策略入口只接收经过验证的字段，不执行任意命令。守护程序在检测周期边界加载并确认配置版本，不重启进程；确认失败时尝试回滚。
- Clash 界面、内核、服务、TUN/VPN 辅助诊断；只读 Mihomo 本地控制器状态查询。
- SafeAuto：连续同类故障后清理 Windows DNS 缓存，或尝试启动符合验证条件的已停止 Clash 服务。
- 高级恢复（默认关闭）：可选认证 API DNS 缓存清理、运行中服务重启、临时直连和 TUN 关闭/回滚试验。
- 有界本地历史、每日健康采样趋势、事件时间线、双语 HTML 报告和 JSON 汇总。
- 登录自启、单实例、恢复限频、配置迁移、安装升级备份；EXE 安装向导、MSI 部署启动器、ZIP 及 SHA-256 校验，升级验证新进程的心跳。

## 安装 / 升级

从 [Releases](https://github.com/haohaomin/NetworkGuard/releases) 下载相应安装包和 SHA-256 文件，核对哈希并审查源码后选择：

- **Setup.exe（推荐）**：双击运行安装向导，申请管理员权限，选择语言，保留现有配置和受保护运行目录。安装包内嵌文件，不联网下载代码。
- **Launcher.msi**：适用于集中部署，安装启动器及开始菜单入口；随后由实际登录用户运行 NetworkGuard Setup 完成安装或升级。MSI 不以 SYSTEM 身份注册用户级任务，卸载 MSI 仅移除启动器。守护程序的卸载使用下方卸载命令。
- **ZIP**：解压后双击 setup.cmd，或在管理员 PowerShell 中运行：

```powershell
git clone https://github.com/haohaomin/NetworkGuard.git
cd NetworkGuard
.\tests\Test-NetworkGuard.ps1
.\install.ps1 -Start -Language zh-CN
```

新安装默认 Monitor（只读）；如需受限自愈，使用 .\install.ps1 -Start -SafeAuto。-NoTray 不安装托盘。-Language 支持 auto、zh-CN、en-US。升级保留已知配置及历史并备份旧版。高权限守护运行于受保护安装目录，托盘使用普通权限；打开设置无需提权，只有提交变化的后台策略才申请授权。两者随用户登录启动。退出托盘不停止守护程序。

默认路径为 Program Files 下的 NetworkGuard。若系统已有通过管理员注册的受保护本地运行目录（HKLM:\SOFTWARE\NetworkGuard 的 InstallRoot），升级会验证其 ACL 和注册表权限后沿用；不要从普通用户可写的 Git 仓库运行管理员计划任务。

下载文件可能带 Internet Zone 标记。确认 SHA-256 与发布页一致并审查源码后，如遇 RemoteSigned 限制，可使用文件属性的“解除锁定”或对已信任 ZIP 执行 Unblock-File 再解压。不要全局降低执行策略。SHA-256 不等于代码签名。

## 图形界面

双击通知区域的 NetworkGuard 盾牌图标打开 WPF 工作台（可能在折叠托盘中）。左侧导航与托盘菜单都在同一个主窗口切换概览、设置、历史、诊断和更新，不打开独立 PowerShell 窗口。历史趋势与事件直接展示在应用内，按需导出 HTML。设置分为个人偏好、网络检测、恢复策略和历史记录。语言、浅色 / 深色 / 跟随系统主题、桌面通知即时保存。后台策略编辑保留未提交的草稿，只有实际改变策略才显示可用的应用按钮；仅本次新启用的高风险动作需要一次内联风险确认，随后由 Windows UAC 授权。配置在安全检测边界热加载，不强制重启守护或托盘。

健康状态显示正常、异常或未检测；Google 专项状态独立展示。诊断窗口列出代理/普通路径、HTTP、耗时和原因。普通路径绕过 HTTP 代理，不保证绕过 TUN/VPN。只有在配置允许时才会额外执行普通路径诊断。

## 常用命令

先定位受保护的运行目录：

```powershell
$ng = Join-Path $env:ProgramFiles 'NetworkGuard'
$registered = (Get-ItemProperty 'HKLM:\SOFTWARE\NetworkGuard' -ErrorAction SilentlyContinue).InstallRoot
if ($registered) { $ng = $registered }
& "$ng\guard.ps1" -Diagnose
Get-Content "$ng\status.json"
& "$ng\report.ps1" -Days 30 -Language zh-CN -Open
& "$ng\report.ps1" -Days 7 -Json
& "$ng\update.ps1" -IncludePreview
& "$ng\update.ps1" -IncludePreview -Download
```

管理员可执行 Stop-ScheduledTask -TaskName NetworkGuard 或 Start-ScheduledTask -TaskName NetworkGuard。卸载：& "$ng\uninstall.ps1"。

更新仅在用户发起时联系 GitHub，-Download 校验发布 ZIP，不解压、不执行、不自动安装。-IncludePreview 允许检查候选版。CLI JSON 和机器日志使用稳定英文键及状态码，界面和 HTML 报告根据语言设置翻译。

## 配置

后台策略位于实际安装目录 config.json，守护程序会在检测周期边界验证并热加载；无效配置暂停自动恢复。config-ack.json 记录当前已加载的策略版本。个人偏好保存在当前用户的注册表中，不参与高权限恢复决策。原配置的 Language / EnableNotifications 作为尚未设置个人偏好时的默认值。

| 配置 | 新安装默认值 | 说明 |
| --- | --- | --- |
| Mode / Language | Monitor / auto | 运行模式和界面语言 |
| IntervalSec / FailThreshold | 15 / 3 | 检测后等待秒数、连续同类失败阈值 |
| EnableGoogleCheck / GoogleIntervalSec | true / 60 | 独立 Google 探测与最短间隔 |
| CooldownSec / MinDnsFlushIntervalSec | 60 / 900 | 恢复冷却、DNS 清理最短间隔 |
| AutoFlushDns / AllowClashServiceStart | true / true | SafeAuto 低风险恢复 |
| AllowClashServiceRestart | false | 可选重启仍运行的服务 |
| AllowDirectDiagnostics | false | 额外探测普通网络路径 |
| AllowDirectFallback | false | 临时关闭系统代理 |
| AllowApiDnsFlush / AllowTunRecovery | false / false | 认证 API DNS 清理、TUN 关闭/回滚试验 |
| EnableHistory / HistoryIntervalSec | true / 60 | 本地历史采样 |
| EnableNotifications | true | 状态变更通知 |

## 安全边界

控制器只接受已验证的 IPv4 loopback HTTP 监听，内核须匹配已知 Clash 服务目录，进程和配置身份须保持一致。API 凭据只在本机进程内使用，不输出或写入历史；不自动开启 API、不修改 Clash YAML、不开放端口。参考 [Mihomo API](https://wiki.metacubex.one/en/api/)。

TUN 恢复须显式启用 AllowDirectDiagnostics 和 AllowTunRecovery，并且物理网络、网关、认证控制器、配置和运行时 TUN 状态满足要求，且不存在其他活动的非物理网卡。试验关闭运行时 TUN 后重测，失败尝试回滚；成功保留 TUN 关闭并阻止重复试验，不确定时同样熔断。检查 tun-state.json 与 Clash 实际状态，必要时在 Clash 中手动恢复；复核后才考虑在停止守护时备份并清理试验状态。

自动直连与 TUN 切换可能改变其他应用的网络路径、暴露直接流量。NetworkGuard 不是 VPN kill switch。默认不执行这些高风险操作，不自动修改 DNS 服务器、不重启网卡、不重置 Winsock。单站点失败不视为整体断网。

## 历史、隐私与测试

history.ndjson 保留最多四段，每段约 2 MiB；默认每 60 秒采样，记录转换和恢复。每日趋势和健康比例均为保留采样比例，不是严格在线时长，重启也可能生成状态记录。报告以 UTC 时间显示。历史、配置、日志、报告和 API 密钥不会自动上传。分享诊断输出前请检查敏感信息。

```powershell
.\tests\Test-NetworkGuard.ps1
.\tests\Test-Package.ps1
.\build-package.ps1
```

测试包括语法、恢复策略、模拟 TUN 事务、loopback 模拟 API 的真实 HTTP 客户端、Google 204/错误分类/缓存/路径隔离、配置迁移、多语言、每日趋势、界面构建、版本检查和发布包校验。真实断网、实际 TUN 切换、真实服务重启和长期跨环境兼容性仍未完成，本版本为候选版。

[English documentation](README.en.md) · MIT License
