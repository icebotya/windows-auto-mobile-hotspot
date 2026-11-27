# 开机登录后自动开启 Windows 移动热点（仅在已联网时执行）
# 两段式节奏：
#   1) 没网时每 PollSeconds（25 秒）检测一次，最长等 WaitSeconds（29 分钟）
#   2) 一检测到联网就立刻开热点，之后交给"每 30 分钟一次"的计划任务复查
# 由计划任务 AutoMobileHotspot 调用：登录触发 + 每 30 分钟触发

param(
    [int]$WaitSeconds = 1740,
    [int]$PollSeconds = 25
)

$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $PSScriptRoot 'hotspot.log'

function Write-Log {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
}

# 日志过大时只保留最近 500 行
if ((Test-Path -LiteralPath $LogFile) -and ((Get-Item -LiteralPath $LogFile).Length -gt 1MB)) {
    $tail = Get-Content -LiteralPath $LogFile -Encoding UTF8 | Select-Object -Last 500
    Set-Content -LiteralPath $LogFile -Value $tail -Encoding UTF8
}

# ===== 开关 =====
# hotspot.config.json 里写 { "Enabled": true } 或 { "Enabled": false }
# 文件不存在或没写 Enabled 时，默认视为开启
$ConfigFile = Join-Path $PSScriptRoot 'hotspot.config.json'
$Enabled = $true
if (Test-Path -LiteralPath $ConfigFile) {
    try {
        $hc = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $hc.Enabled) { $Enabled = [bool]$hc.Enabled }
    }
    catch {
        # 配置读坏了按默认开启处理，不让一个坏文件把功能卡死
    }
}
if (-not $Enabled) {
    # 用户关掉了自动开热点：直接退出，不写日志、不做任何事
    exit 0
}

function Get-TetheringState {
    param($Manager)
    return $Manager.TetheringOperationalState.ToString()
}

try {
    # PowerShell 5.1 才能直接加载 WinRT 类型
    [Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime] | Out-Null
    [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager, Windows.Networking.NetworkOperators, ContentType = WindowsRuntime] | Out-Null
}
catch {
    Write-Log ('[ERROR] 加载 WinRT 组件失败: ' + $_.Exception.Message)
    exit 2
}

# 1. 没网时高频检测（每 25 秒一次），一联网立刻往下走
$profile = $null
$firstCheck = $true
$deadline = (Get-Date).AddSeconds($WaitSeconds)
while ($true) {
    try {
        $p = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
        if (($null -ne $p) -and ($p.GetNetworkConnectivityLevel().ToString() -eq 'InternetAccess')) {
            $profile = $p
            break
        }
    }
    catch {
        # 网络切换瞬间可能抛异常，忽略后继续等
    }
    if ($firstCheck) {
        Write-Log ('当前未联网，开始每 ' + $PollSeconds + ' 秒检测一次，最长等待 ' + [math]::Round($WaitSeconds / 60) + ' 分钟。')
        $firstCheck = $false
    }
    if ((Get-Date) -ge $deadline) { break }
    Start-Sleep -Seconds $PollSeconds
}

if ($null -eq $profile) {
    Write-Log '等待超时仍未联网，本次结束；下一次定时触发会重新开始高频检测。'
    exit 0
}

try {
    $mgr = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager]::CreateFromConnectionProfile($profile)
}
catch {
    Write-Log ('[ERROR] 创建热点控制器失败: ' + $_.Exception.Message)
    exit 3
}

$state = Get-TetheringState $mgr
if ($state -eq 'On') {
    # 热点已经开着：不调用任何开启接口，直接退出本次运行
    Write-Log ('跳过：热点已在开启状态（联网方式: ' + $profile.ProfileName + '），脚本直接退出，不做任何操作。')
    exit 0
}

if ($state -eq 'Transitioning') {
    $i = 0
    while ((Get-TetheringState $mgr) -eq 'Transitioning' -and $i -lt 15) {
        Start-Sleep -Seconds 1
        $i++
    }
    if ((Get-TetheringState $mgr) -eq 'On') {
        Write-Log '热点已在切换过程中开启。'
        exit 0
    }
}

Write-Log ('开始开启热点，联网方式: ' + $profile.ProfileName + ' ...')
try {
    # PowerShell 5.1 拿不到 WinRT 异步返回值，这里只管发起，随后轮询实际状态
    $null = $mgr.StartTetheringAsync()
}
catch {
    Write-Log ('[ERROR] 调用开启接口失败: ' + $_.Exception.Message)
    exit 4
}

# 轮询热点状态，最多等 60 秒
$i = 0
$state = Get-TetheringState $mgr
while (($state -ne 'On') -and ($i -lt 60)) {
    Start-Sleep -Seconds 1
    $i++
    $state = Get-TetheringState $mgr
}

if ($state -eq 'On') {
    Start-Sleep -Seconds 1
    $cfg = $mgr.GetCurrentAccessPointConfiguration()
    Write-Log ('[OK] 热点已开启 | SSID: ' + $cfg.Ssid + ' | 密码: ' + $cfg.Passphrase + ' | 状态: ' + $state)
    exit 0
}
else {
    Write-Log ('[FAIL] 开启热点未成功，当前状态: ' + $state)
    exit 1
}
