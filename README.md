# NetworkGuard · Windows 网络守护

面向 Clash Verge Rev / Mihomo 的本地 Windows 网络诊断与保守自愈工具。Windows PowerShell 5.1 + WinForms，无需额外运行库。

**当前版本：1.0.0-rc.1（预发布，非稳定版）**。实际故障恢复仍需受控实机验收。

## 功能

- 物理网卡、IP、路由、DNS、HTTPS、代理端口检测；物理断网等待，不重启网卡。
- Clash GUI、内核、服务、TUN/VPN 辅助诊断；只读 Mihomo 本地 HTTP API 状态查询。
- SafeAuto 模式：连续同类故障后清 Windows DNS 缓存，或启动符合验证条件的已停止 Clash 服务。
- 可选 API DNS 缓存清理，以及 TUN 关闭/回滚试验：仅在已验证物理网络、网关、真实 TUN 状态、认证控制器和无其他活动虚拟网卡时尝试。
- 独立托盘、网络状态变更通知、仪表盘、图形化设置（修改时申请管理员权限）。
- 持久化采样和事件历史、故障/恢复时间线、独立 HTML 报告、JSON 汇总。
- 登录自启、单实例、限频熔断、升级备份、白名单 ZIP 安装包及 SHA-256 校验、手动版本检查和校验下载。

## 安装

在 [Releases](https://github.com/haohaomin/NetworkGuard/releases) 下载 ZIP 和对应的 .sha256 文件，核对哈希并审查源码后解压，双击 setup.cmd（会弹出管理员权限请求）。也可在管理员 PowerShell 运行：

```powershell
git clone https://github.com/haohaomin/NetworkGuard.git
cd NetworkGuard
.\tests\Test-NetworkGuard.ps1
.\install.ps1 -Start
```

新安装默认 Monitor（只读）；确认允许受限修复可用 .\install.ps1 -Start -SafeAuto。-NoTray 不安装托盘。升级保留已知配置并备份旧源码/配置。守护程序从受保护的 Program Files 目录运行；托盘使用普通权限，设置窗口才申请管理员权限。两者随用户登录启动。退出托盘不停止守护程序。

下载文件可能带 Windows Internet Zone 标记，RemoteSigned 可能阻止未签名脚本。确认 SHA-256 与发布页一致并审查源码后，可使用文件属性的“解除锁定”，或对已信任 ZIP 执行 Unblock-File 再解压。不要全局降低执行策略。SHA-256 校验并不等同于代码签名。

## 图形界面与日常操作

在系统通知区域双击 NetworkGuard 图标打开仪表盘；右键菜单可进入 Settings、History report、Diagnostics、Check updates。Windows 可能将图标放在折叠的托盘区域。当前 RC 界面为英文，中文文档见本页。

```powershell
& "$env:ProgramFiles\NetworkGuard\guard.ps1" -Diagnose
Get-Content "$env:ProgramFiles\NetworkGuard\status.json"
& "$env:ProgramFiles\NetworkGuard\report.ps1" -Days 30 -Open
& "$env:ProgramFiles\NetworkGuard\report.ps1" -Days 7 -Json
& "$env:ProgramFiles\NetworkGuard\update.ps1" -IncludePreview
& "$env:ProgramFiles\NetworkGuard\update.ps1" -IncludePreview -Download
Stop-ScheduledTask -TaskName NetworkGuard
Start-ScheduledTask -TaskName NetworkGuard
& "$env:ProgramFiles\NetworkGuard\uninstall.ps1"
```

更新仅在用户发起时联系 GitHub；-Download 校验 ZIP 与对应 SHA-256 文件，不解压、不执行、不自动安装。稳定版本默认不包含预发布，-IncludePreview 可选择 RC。自行审查下载源码后再安装。

## 配置

已安装的 config.json 位于 Program Files 下的 NetworkGuard 目录。设置窗口保存后重启守护任务；手动修改也需要重启任务。

| 配置 | 新安装默认值 | 说明 |
| --- | --- | --- |
| Mode | Monitor | SafeAuto 允许受限修复 |
| IntervalSec / FailThreshold | 15 / 3 | 检测后间隔、连续失败阈值 |
| CooldownSec / MinDnsFlushIntervalSec | 60 / 900 | 操作冷却、DNS 清理最短间隔 |
| AutoFlushDns | true | 清 Windows DNS 缓存 |
| AllowClashServiceStart | true | 启动符合身份条件的已停止服务 |
| AllowClashServiceRestart | false | 可选重启仍在运行的服务 |
| AllowDirectDiagnostics | false | 探测普通网络路径 |
| AllowDirectFallback | false | 临时关闭系统代理 |
| AllowApiDnsFlush | false | 使用已认证本地 API 清 Mihomo DNS |
| AllowTunRecovery | false | TUN 关闭/回滚试验 |
| EnableHistory / HistoryIntervalSec | true / 60 | 本地历史采样 |
| EnableNotifications | true | 状态变更托盘通知 |

## API 与 TUN 安全边界

支持有效配置中的 IPv4 loopback HTTP 控制器，仅接受已知 Clash Verge Rev 服务目录内的内核进程监听，并核对进程启动时间及配置更新时间。API 凭据只在本机进程内使用，输出、日志和报告不包含它们；不自动开启 API、不修改 Clash 配置文件、不开放端口。接口参考 [Mihomo API 文档](https://wiki.metacubex.one/en/api/)。

TUN 恢复要求显式开启 AllowDirectDiagnostics 和 AllowTunRecovery，且不存在其他活动非物理网卡（保守判断，可能拒绝本可恢复的场景）。试验关闭运行时 TUN 后重新探测；失败时尝试回滚，成功则保留 TUN 关闭并阻止重复试验，等待人工复核。结果不确定时同样阻止重复试验。检查 tun-state.json，确认 Clash 的实际 TUN 状态；如需恢复，手动在 Clash 中操作。只有确认状态正确、关闭相关自动恢复或明确准备重新试验，并停止守护任务后，才可以备份并移除该状态文件、再启动守护。

普通路径探测不一定绕过 OS TUN/VPN。关闭 TUN 或代理会改变其他应用流量路径，可能暴露直接网络流量。NetworkGuard 不是 VPN kill switch。DNS 服务器、网卡和 Winsock 不会被自动重置。

## 历史与隐私

history.ndjson 最多四段，每段约 2 MiB；默认每 60 秒采样并记录状态转换与恢复事件。报告以 UTC 时间呈现保留记录。健康比例为采样比例，不等同于严格在线时长。历史由新版开始积累，不补造旧数据。日志、配置、状态、诊断输出和备份留在本机；分享前检查敏感环境信息。项目不包含遥测上传。

## 测试、发布和限制

```powershell
.\tests\Test-NetworkGuard.ps1
.\build-package.ps1
```

测试涵盖 PowerShell 语法、恢复策略、模拟 TUN 事务与回滚、真实 HTTP 客户端对模拟 loopback 控制器的认证和读写、配置、报告、界面构建、更新版本比较和校验。CI 在 Windows 运行。真实断网、真实 TUN 切换、重启 Clash 的破坏性测试，以及不同 Windows/VPN 组合长期稳定性尚未完成。当前发布为 RC，不保证所有 Clash 版本、控制器布局、代理配置或 VPN 环境都可自动恢复。

English: [README.en.md](README.en.md) · MIT License
