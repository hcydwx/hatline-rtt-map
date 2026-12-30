<#
    summarize.ps1 —— 把 measure.ps1 产出的明细 CSV 汇总成 p50 / p95 与验收判定。

    用法：
      .\summarize.ps1 -Path .\result\rtt-20261230-120000.csv

    输出：
      - 控制台打印 Markdown 表格（可直接贴进文档）
      - 同目录生成同名的 -summary.md
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [double]$LossThresholdPct = 0.5,
    [double]$JitterThresholdMs = 20
)

$ErrorActionPreference = "Stop"
$rows = Import-Csv -Path $Path
if (-not $rows) { throw "没有数据：$Path" }

function Get-Percentile {
    param([double[]]$Values, [double]$Percentile)
    if ($Values.Count -eq 0) { return "" }
    $sorted = $Values | Sort-Object
    $rank = ($Percentile / 100) * ($sorted.Count - 1)
    $low = [math]::Floor($rank)
    $high = [math]::Ceiling($rank)
    if ($low -eq $high) { return $sorted[$low] }
    return [math]::Round($sorted[$low] + ($sorted[$high] - $sorted[$low]) * ($rank - $low), 1)
}

$lines = @()
$lines += "| 区域 | 枢纽 | 样本轮次 | RTT p50 | RTT p95 | 抖动均值 | 丢包均值 | 判定 |"
$lines += "| --- | --- | --- | --- | --- | --- | --- | --- |"

foreach ($group in ($rows | Group-Object region)) {
    $valid = $group.Group | Where-Object { $_.AvgMs -ne "" }
    if (-not $valid) { continue }

    $avgValues = [double[]]($valid | ForEach-Object { [double]$_.AvgMs })
    $jitterValues = [double[]]($valid | Where-Object { $_.JitterMs -ne "" } | ForEach-Object { [double]$_.JitterMs })
    $lossValues = [double[]]($valid | ForEach-Object { [double]$_.LossPct })

    $p50 = Get-Percentile -Values $avgValues -Percentile 50
    $p95 = Get-Percentile -Values $avgValues -Percentile 95
    $jitter = if ($jitterValues.Count -gt 0) { [math]::Round(($jitterValues | Measure-Object -Average).Average, 1) } else { "" }
    $loss = if ($lossValues.Count -gt 0) { [math]::Round(($lossValues | Measure-Object -Average).Average, 2) } else { "" }

    $pass = ($loss -ne "" -and $loss -le $LossThresholdPct) -and ($jitter -ne "" -and $jitter -le $JitterThresholdMs)
    $verdict = if ($pass) { "达标" } else { "不达标" }

    $lines += ('| {0} | {1} | {2} | {3} ms | {4} ms | {5} ms | {6}% | {7} |' -f $group.Name, $valid[0].Hub, $valid.Count, $p50, $p95, $jitter, $loss, $verdict)
}

$lines += ""
$lines += ("判定口径：丢包 ≤ {0}%，抖动 ≤ {1}ms。RTT 为往返时延，不是单向时延。" -f $LossThresholdPct, $JitterThresholdMs)

$outPath = Join-Path ([System.IO.Path]::GetDirectoryName((Resolve-Path $Path).Path)) ([System.IO.Path]::GetFileNameWithoutExtension($Path) + '-summary.md')
$lines | Set-Content -Path $outPath -Encoding UTF8

$lines | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host ("已写入：{0}" -f $outPath)
