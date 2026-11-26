# 一键注册计划任务 AutoMobileHotspot（无需管理员权限）
# 作用：开机登录后，没网时每 25 秒检测一次，一联网立刻开热点；之后每 30 分钟复查一次。

$ErrorActionPreference = 'Stop'

$ScriptPath = Join-Path $PSScriptRoot 'Start-MobileHotspot.ps1'
if (-not (Test-Path -LiteralPath $ScriptPath)) {
    throw '未找到 Start-MobileHotspot.ps1，请把本脚本与它放在同一目录。'
}

$TaskName = 'AutoMobileHotspot'
$User = whoami
$PowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# 已存在则先删除，保证参数是最新的
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}

$Argument = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -WaitSeconds 1740 -PollSeconds 25' -f $ScriptPath

$Action = New-ScheduledTaskAction -Execute $PowerShell -Argument $Argument
$TriggerLogon = New-ScheduledTaskTrigger -AtLogOn -User $User
$TriggerLogon.Delay = 'PT20S'
$TriggerRepeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(5) -RepetitionInterval (New-TimeSpan -Minutes 30)
$Principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited
$Settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 35)

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger @($TriggerLogon, $TriggerRepeat) -Principal $Principal -Settings $Settings `
    -Description '开机登录后：没网时每25秒检测，一联网立刻开热点；之后每30分钟复查，已开则直接退出' -Force | Out-Null

Write-Host ('已注册计划任务 {0}' -f $TaskName)
Write-Host ('脚本路径: {0}' -f $ScriptPath)
Write-Host ('用户: {0}' -f $User)
Write-Host ''
Write-Host '验证方式:'
Write-Host ('  Start-ScheduledTask -TaskName {0}' -f $TaskName)
Write-Host ('  Get-ScheduledTaskInfo -TaskName {0}' -f $TaskName)
