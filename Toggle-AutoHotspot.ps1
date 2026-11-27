<#
  自动开热点 开关
  ---------------------------------------------------------------
  用法（开关参数是 -On / -Off，不带值）：
    .\Toggle-AutoHotspot.ps1            看当前状态
    .\Toggle-AutoHotspot.ps1 -Off       关掉自动开热点
    .\Toggle-AutoHotspot.ps1 -On        重新打开（默认就是开）
#>
param(
    [switch]$On,
    [switch]$Off
)

$ErrorActionPreference = 'Stop'
$Dir = $PSScriptRoot
$ConfigFile = Join-Path $Dir 'hotspot.config.json'
$TaskName = 'AutoMobileHotspot'

if ($On -and $Off) { throw '不能同时用 -On 和 -Off。' }

function Get-Enabled {
    if (-not (Test-Path -LiteralPath $ConfigFile)) { return $true }
    try {
        $c = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $c.Enabled) { return $true }
        return [bool]$c.Enabled
    }
    catch { return $true }
}

function Set-Enabled {
    param([bool]$Value)
    $json = [ordered]@{ Enabled = $Value } | ConvertTo-Json
    [IO.File]::WriteAllText($ConfigFile, $json, [Text.UTF8Encoding]::new($true))
}

function Show-Status {
    if (Get-Enabled) { $modeText = '开（联网后自动开热点）' } else { $modeText = '关（不会自动开热点）' }
    Write-Host ('配置文件开关 : ' + $modeText)
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($task) {
        Write-Host ('计划任务状态 : ' + $task.State)
    }
    else {
        Write-Host '计划任务状态 : 未注册（先跑 Install 才会创建）'
    }
    try {
        $p = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
        if ($p) {
            $m = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager]::CreateFromConnectionProfile($p)
            Write-Host ('热点当前状态 : ' + $m.TetheringOperationalState.ToString())
        }
    }
    catch {
        # PowerShell 7 加载不了 WinRT，忽略
    }
}

function Set-TaskState {
    param([bool]$Enable)
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $task) { return $false }
    if ($Enable) { Enable-ScheduledTask -TaskName $TaskName | Out-Null }
    else { Disable-ScheduledTask -TaskName $TaskName | Out-Null }
    return $true
}

if ($On) {
    Set-Enabled $true
    $ok = Set-TaskState $true
    if (-not $ok) { Write-Host '[!] 还没注册计划任务，请先运行 Install-AutoHotspot.ps1（或 Install.ps1）' }
    Write-Host '自动开热点已打开。'
    Show-Status
}
elseif ($Off) {
    Set-Enabled $false
    $null = Set-TaskState $false
    Write-Host '自动开热点已关闭（已经开着的热点不会自动关，需要手动关一次）。'
    Show-Status
}
else {
    Show-Status
}
