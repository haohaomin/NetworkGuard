# NetworkGuard · Windows 网络守护

轻量、本地运行的 Windows 网络诊断及有限自愈工具，面向 Clash Verge Rev / Mihomo。使用 Windows PowerShell 5.1，无额外运行库，不依赖云服务。

## 功能

- 物理网卡、IP、路由检查；物理断网等待恢复，不重置网卡。
- 系统代理端口及多目标 HTTPS 检测（证书验证），疑似 DNS、代理和上游路径故障分类。
- 只读诊断：Clash GUI、内核、服务、可能的 TUN/VPN 网卡、控制器监听状态、逐站点 HTTP 状态/耗时、DNS 和网关。
- SafeAuto：连续失败后清理 DNS 缓存；仅在 GUI 运行、内核缺失、匹配代理端口关闭且服务身份验证通过时尝试启动已停止的 Clash 服务。
- 显式可选：重启仍运行的服务；普通网络路径验证成功时临时关闭系统代理，恢复后重新启用（要求 Proxy Guard、TUN 关闭）。
- 连续失败阈值、冷却、持久化的 15 分钟限频、单次故障熔断、单实例、本地状态 JSON、滚动日志、会话健康采样比例、登录自启。

## 安装及升级

在管理员 PowerShell 中执行：

```powershell
git clone https://github.com/haohaomin/NetworkGuard.git
cd NetworkGuard
.\tests\Test-NetworkGuard.ps1
.\guard.ps1 -Once
.\install.ps1 -Start -SafeAuto
```

新安装去掉 SafeAuto 参数即为 Monitor（仅监控）模式；升级保留已知配置项并备份上版源码和配置。安装到 Program Files 下的 NetworkGuard 目录；高权限任务不从普通用户可写的源码仓库执行。代理是用户级设置，因此任务在用户登录时启动。

## 管理

```powershell
& "$env:ProgramFiles\NetworkGuard\guard.ps1" -Diagnose
Get-Content "$env:ProgramFiles\NetworkGuard\status.json"
Get-Content "$env:ProgramFiles\NetworkGuard\guard.log" -Tail 20
Stop-ScheduledTask -TaskName NetworkGuard
Start-ScheduledTask -TaskName NetworkGuard
& "$env:ProgramFiles\NetworkGuard\uninstall.ps1"
```

| 配置 | 新安装默认值 | 含义 |
| --- | --- | --- |
| Mode | Monitor | SafeAuto 才允许受限修复 |
| IntervalSec / FailThreshold | 15 / 3 | 检测后等待秒数、连续同类失败阈值 |
| CooldownSec | 60 | 恢复操作冷却秒数 |
| MinDnsFlushIntervalSec | 900 | DNS 清理最短间隔 |
| AutoFlushDns | true | SafeAuto 清 DNS 缓存 |
| AllowClashServiceStart | true | SafeAuto 启动已停止且验证通过的服务 |
| AllowClashServiceRestart | false | 允许重启仍运行的服务 |
| AllowDirectDiagnostics | false | 允许绕过 HTTP 代理探测普通路径 |
| AllowDirectFallback | false | 允许临时关闭系统代理，可能暴露应用直接流量 |

编辑已安装的 config.json 后重启计划任务。普通路径不等于绕过 TUN/VPN；本工具不是 VPN Kill Switch。诊断不读取 API secret，不自动上传数据。分享诊断前请删除敏感环境信息。

## 当前限制

服务启动不保证 GUI 自动重启内核；仅支持已知服务布局。TUN 检测是辅助线索，尚不自动关闭 TUN。健康比例是会话采样比例，不是严格的在线时长。没有在正常工作连接上人为制造断网、强制重启 Clash 或切换代理做破坏性测试。PAC、远程代理或未知配置保守处理。

English: [README.en.md](README.en.md) · MIT License
