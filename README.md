# Windows 自动移动热点（开机 + 联网自动开启）

一个 PowerShell 脚本 + 计划任务：**开机登录后，一旦检测到网络可用，自动打开 Windows 的“移动热点”；没网时每 25 秒检测一次，开启后改为每 30 分钟轻量复查（已开则直接退出）。**

全部使用系统自带接口（WinRT `NetworkOperatorTetheringManager`），不装第三方软件，不用 `netsh wlan set hostednetwork` 那套已废弃的虚拟热点方案。

## 行为节奏

| 场景 | 动作 |
| --- | --- |
| 登录后 20 秒 | 启动检测 |
| 检测不到 `InternetAccess` | 每 25 秒检测一次，最长等 29 分钟 |
| 一检测到联网 | 立刻开热点（约 2 秒），本次结束 |
| 之后 | 每 30 分钟复查一次；热点已开就 1 秒内退出，未开且已联网就开 |
| 29 分钟内始终没网 | 写一条“等待超时”日志后结束，下一个 30 分钟触发重新开始 25 秒节奏 |

## 特性

- **幂等**：热点已开启时只读取状态然后退出，不会重复开启、不会改动现有热点配置（SSID/密码沿用系统里已保存的设置）
- **资源占用小**：单次运行约 1 秒、内存峰值 60–80 MB（进程退出即释放）；只有“没网等待”期间才会常驻一个进程
- **日志**：`hotspot.log` 与脚本同目录，超过 1 MB 自动裁剪到最近 500 行
- **隐藏窗口**：计划任务以隐藏窗口运行，不弹黑框
- 不需要管理员权限（任务以当前用户交互会话运行）

## 环境要求

- Windows 10 / Windows 11，机器有可用的 Wi-Fi 网卡（用来发射热点）
- 必须处于**已登录的用户会话**：移动热点是用户级功能，SYSTEM 会话下无法开启，因此用“登录触发”而不是“启动触发”

## 安装

```powershell
# 1. 克隆或下载到任意目录
git clone https://github.com/icebotya/windows-auto-mobile-hotspot.git

# 2. 注册计划任务（无需管理员）
cd windows-auto-mobile-hotspot
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-AutoHotspot.ps1
```

安装脚本会注册计划任务 `AutoMobileHotspot`：**登录后延迟 20 秒触发一次 + 每 30 分钟重复一次**。

## 手动测试

```powershell
# 用较短的等待参数试一次，方便观察
powershell -NoProfile -ExecutionPolicy Bypass -File .\Start-MobileHotspot.ps1 -WaitSeconds 60 -PollSeconds 10
```

参数说明：

| 参数 | 默认 | 含义 |
| --- | --- | --- |
| `-WaitSeconds` | 1740 | 无网时最长等待秒数（29 分钟） |
| `-PollSeconds` | 25 | 无网时的检测间隔秒数 |

## 查看状态与日志

```powershell
Get-ScheduledTaskInfo -TaskName AutoMobileHotspot
Get-ScheduledTask -TaskName AutoMobileHotspot | Select-Object -ExpandProperty Triggers
Get-Content .\hotspot.log -Tail 20 -Encoding UTF8
```

## 卸载

```powershell
Unregister-ScheduledTask -TaskName AutoMobileHotspot -Confirm:$false
```

## 原理

1. `Windows.Networking.Connectivity.NetworkInformation::GetInternetConnectionProfile()` 判断当前是否有 `InternetAccess` 级别的连接（有线、Wi-Fi、USB 网络共享都算）。
2. `NetworkOperatorTetheringManager::CreateFromConnectionProfile($profile)` 取得热点控制器。
3. `TetheringOperationalState` 读取热点开关状态；`StartTetheringAsync()` 发起开启，随后轮询状态直到变成 `On`（PowerShell 5.1 拿不到 WinRT 异步返回值，所以用轮询而不是读异步结果）。
4. 计划任务负责节奏：登录触发 + 30 分钟重复，脚本内部负责“没网时高频检测”。

## 已知限制

- 如果上网方式是 **Wi-Fi 本身**，开启热点后部分网卡/驱动会断开原 Wi-Fi 连接，属于硬件并发能力限制；用有线或 USB 网络共享时最稳。
- 热点开启后 Wi-Fi 网卡持续工作，笔记本上更耗电。
- 移动热点是用户级设置，注销或切换用户后不会自动跟随。
- 部分精简版系统镜像/企业策略会禁用移动热点（`GetTetheringCapabilityFromConnectionProfile` 返回非 `Enabled`），此时脚本会失败并写日志。

## License

本仓库暂未附加开源协议（作者保留权利）。如需复用，请自行联系作者；或按你的需要补一份 MIT / Apache-2.0。
