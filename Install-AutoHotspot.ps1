<#
  一键注册「开机联网自动开热点」计划任务（无需管理员权限）
  ---------------------------------------------------------
  · 无窗口启动：用 wscript 包一层，不再每 30 分钟闪一次黑框
  · 默认开启，可随时用 Toggle-AutoHotspot.ps1 关掉
  ---------------------------------------------------------
  用法：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-AutoHotspot.ps1
    只想关掉：.\Install-AutoHotspot.ps1 -Hotspot Off
#>
param(
    [ValidateSet('On', 'Off', '')][string]$Hotspot = ''
)

$ErrorActionPreference = 'Stop'

$ScriptPath = Join-Path $PSScriptRoot 'Start-MobileHotspot.ps1'
if (-not (Test-Path -LiteralPath $ScriptPath)) { throw '未找到 Start-MobileHotspot.ps1，请把本脚本与它放在同一目录。' }
$VbsPath = Join-Path $PSScriptRoot 'run-hidden.vbs'
$ConfigPath = Join-Path $PSScriptRoot 'hotspot.config.json'
$TaskName = 'AutoMobileHotspot'
$User = whoami

# 1) 开关：默认开启
$choice = $Hotspot
if (-not $choice) {
    $ans = Read-Host '是否启用“联网后自动开热点”？（回车 = 开，输入 n = 关）'
    if ($ans -match '(?i)^(n|no|否|关)') { $choice = 'Off' } else { $choice = 'On' }
}
$enabled = ($choice -ne 'Off')
$json = [ordered]@{ Enabled = $enabled } | ConvertTo-Json
[IO.File]::WriteAllText($ConfigPath, $json, [Text.UTF8Encoding]::new($true))
Write-Host ('开关已写入 hotspot.config.json : Enabled = ' + $enabled)

# 2) 生成无窗口启动器
$vbs = @"
Dim sh
Set sh = CreateObject("WScript.Shell")
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""$ScriptPath"" -WaitSeconds 1740 -PollSeconds 25", 0, False
"@
[IO.File]::WriteAllText($VbsPath, $vbs, [Text.Encoding]::ASCII)

# 3) 注册计划任务（已存在就覆盖成最新参数）
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}

# 三个触发时机：登录后 20 秒 / 网络连接事件后 20 秒 / 每 30 分钟复查
$Sub = '&lt;QueryList&gt;&lt;Query Id="0" Path="Microsoft-Windows-NetworkProfile/Operational"&gt;' +
'&lt;Select Path="Microsoft-Windows-NetworkProfile/Operational"&gt;*[System[(EventID=10000)]]&lt;/Select&gt;' +
'&lt;/Query&gt;&lt;/QueryList&gt;'
$Start = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
$TaskXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>$User</Author>
    <Description>联网后自动开热点：开机/插网线时触发，之后每 30 分钟复查（无窗口）</Description>
  </RegistrationInfo>
  <Triggers>
    <LogonTrigger><Enabled>true</Enabled><UserId>$User</UserId><Delay>PT20S</Delay></LogonTrigger>
    <EventTrigger><Enabled>true</Enabled><Subscription>$Sub</Subscription><Delay>PT20S</Delay></EventTrigger>
    <TimeTrigger>
      <StartBoundary>$Start</StartBoundary><Enabled>true</Enabled>
      <Repetition><Interval>PT30M</Interval><StopAtDurationEnd>false</StopAtDurationEnd></Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author"><UserId>$User</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings><StopOnIdleEnd>false</StopOnIdleEnd><RestartOnIdle>false</RestartOnIdle></IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT35M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec><Command>wscript.exe</Command><Arguments>"$VbsPath"</Arguments></Exec>
  </Actions>
</Task>
"@

Register-ScheduledTask -TaskName $TaskName -Xml $TaskXml -Force | Out-Null

if (-not $enabled) { Disable-ScheduledTask -TaskName $TaskName | Out-Null }

Write-Host ''
Write-Host ('已注册计划任务 : ' + $TaskName + '（' + $(if ($enabled) { '启用' } else { '停用' }) + '）')
Write-Host ('无窗口启动器   : ' + $VbsPath)
Write-Host ('热点脚本       : ' + $ScriptPath)
Write-Host ('执行用户       : ' + $User)
Write-Host ''
Write-Host '验证:'
Write-Host ('  Start-ScheduledTask -TaskName ' + $TaskName)
Write-Host ('  Get-Content .\hotspot.log -Tail 5')
Write-Host '开关:'
Write-Host '  .\Toggle-AutoHotspot.ps1 -Off   关闭'
Write-Host '  .\Toggle-AutoHotspot.ps1 -On    打开（默认）'
