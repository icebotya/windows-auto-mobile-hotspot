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
- **完全无窗口**：计划任务用 `wscript.exe` 调用 PowerShell（补充说明见下），不会每次触发都闪一下黑框——用 `powershell.exe -WindowStyle Hidden` 是挡不住那个闪窗的
- 不需要管理员权限（任务以当前用户交互会话运行）

## 隐私说明

- **全程本地运行**：只调用 Windows 自带的网络/热点接口，不连接任何第三方服务器，没有任何遥测或统计。
- **不收集任何数据**：不读你的浏览记录、不传你的 SSID/密码、不上报使用情况。
- **日志只在本机**：`hotspot.log` 就在脚本同目录，记录的是“什么时候开的、开没开成功”这类运行事件，可以随时删。
- 如果你把本目录放到 Git 仓库，`.gitignore` 已经把日志和开关配置排除掉了。

## 环境要求

- Windows 10 / Windows 11，机器有可用的 Wi-Fi 网卡（用来发射热点）
- 必须处于**已登录的用户会话**：移动热点是用户级功能，SYSTEM 会话下无法开启，因此用“登录触发”而不是“启动触发”
- 热点的开/关依赖 WinRT 接口，**必须由 Windows PowerShell 5.1（`powershell.exe`）执行**；PowerShell 7（`pwsh`）加载不了这些 WinRT 类型，会报 `Unable to find type`。安装脚本已经固定用 `powershell.exe`，手动测试时也请用 `powershell.exe`

## 安装

```powershell
# 1. 克隆或下载到任意目录（路径建议纯英文）
git clone https://github.com/icebotya/windows-auto-mobile-hotspot.git

# 2. 注册计划任务（无需管理员）
cd windows-auto-mobile-hotspot
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-AutoHotspot.ps1
```

安装脚本会：

1. 写 `hotspot.config.json`（开关，**默认开启**，安装时会问你一次，回车即开）
2. 生成 `run-hidden.vbs`（无窗口启动器）
3. 注册计划任务 `AutoMobileHotspot`，**三个触发时机**：
   - 登录后 20 秒
   - 网络连接事件（`Microsoft-Windows-NetworkProfile/Operational` 事件 ID 10000）后 20 秒 —— 插网线、连上 WiFi 立刻响应
   - 每 30 分钟复查一次

   动作都是 `wscript.exe` 调用那个 vbs，所以不会闪黑框。

## 开关（默认开）

```powershell
# 关掉自动开热点（已经开着的热点不会自动关，需要手动关一次）
.\Toggle-AutoHotspot.ps1 -Off

# 重新打开
.\Toggle-AutoHotspot.ps1 -On

# 只看状态
.\Toggle-AutoHotspot.ps1
```

开关的实现方式：`hotspot.config.json` 里 `{"Enabled": true|false}`，脚本一启动就先读它，关掉就直接退出（不写日志、不碰网络）。同时会把计划任务停用/启用，两边状态一致。

> 注意用法：`-Off` / `-On` 是不带值的开关参数，别写成 `-Off $true`。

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
