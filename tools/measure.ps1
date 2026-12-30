<#
    measure.ps1 —— 多目标 RTT 轮询采样，输出可复现的 CSV。

    用法：
      .\measure.ps1 -Targets .\targets.csv -DurationHours 72

    输出：
      result\rtt-YYYYMMDD-HHMMSS.csv  每轮每目标一行

    说明：
      - 只依赖 Windows 自带 PowerShell 5.1，无需安装任何模块
      - 采样使用 ICMP Echo（System.Net.NetworkInformation.Ping）
      - 默认每 5 分钟一轮、每轮 20 次，覆盖晚高峰请自行拉长 DurationHours
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Targets,
    [int]$DurationHours = 1,
    [int]$IntervalMinutes = 5,
    [int]$PingsPerRound = 20,
    [string]$OutDir = ".\result"
)

$ErrorActionPreference = "Stop"
$targetRows = Import-Csv -Path $Targets
if (-not $targetRows) { throw "targets.csv 为空：$Targets" }

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$outFile = Join-Path $OutDir ("rtt-{0}.csv" -f $stamp)

$header = "Timestamp,Round,Region,Hub,Host,Samples,Sent,Received,LossPct,MinMs,AvgMs,MaxMs,JitterMs"
Set-Content -Path $outFile -Value $header -Encoding UTF8

$ping = New-Object System.Net.NetworkInformation.Ping
$deadline = (Get-Date).AddHours($DurationHours)
$round = 0

while ((Get-Date) -lt $deadline) {
    $round++
    foreach ($t in $targetRows) {
        $values = New-Object System.Collections.Generic.List[double]
        $sent = 0

        for ($i = 0; $i -lt $PingsPerRound; $i++) {
            $sent++
            try {
                $reply = $ping.Send($t.host, 2000)
                if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                    $values.Add([double]$reply.RoundtripTime)
                }
            } catch {
                # 超时或不可达按丢包处理，不中断整轮采样
            }
            Start-Sleep -Milliseconds 200
        }

        $received = $values.Count
        $loss = if ($sent -gt 0) { [math]::Round((($sent - $received) / $sent) * 100, 2) } else { 100 }
        $min = if ($received -gt 0) { ($values | Measure-Object -Minimum).Minimum } else { "" }
        $avg = if ($received -gt 0) { [math]::Round(($values | Measure-Object -Average).Average, 1) } else { "" }
        $max = if ($received -gt 0) { ($values | Measure-Object -Maximum).Maximum } else { "" }

        $jitter = ""
        if ($received -gt 1) {
            $diffs = @()
            for ($k = 1; $k -lt $values.Count; $k++) { $diffs += [math]::Abs($values[$k] - $values[$k - 1]) }
            $jitter = [math]::Round(($diffs | Measure-Object -Average).Average, 1)
        }

        $line = '{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $round, $t.region, $t.hub, $t.host, $sent, $received, $loss, $min, $avg, $max, $jitter
        Add-Content -Path $outFile -Value $line -Encoding UTF8
    }

    Start-Sleep -Seconds ($IntervalMinutes * 60)
}

Write-Host ("采样结束，结果写入：{0}" -f $outFile)
Write-Host ("下一步：.\summarize.ps1 -Path `"{0}`"" -f $outFile)
