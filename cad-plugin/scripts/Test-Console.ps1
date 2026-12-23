param(
    [Parameter(Mandatory)][string]$ConsoleExe,
    [Parameter(Mandatory)][string]$CaseDir,
    [Parameter(Mandatory)][string]$ExpectedDll,
    [Parameter(Mandatory)][guid]$ExpectedMvid,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Product,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9-]+$')][string]$Language,
    [Parameter(Mandatory)][ValidatePattern('^[^|\r\n]+\|[a-zA-Z-]+$')][string]$ExpectedHost
)
$ErrorActionPreference = 'Stop'
$exe = (Get-Item -LiteralPath $ConsoleExe).FullName
if ([IO.Path]::GetFileName($exe) -ne 'accoreconsole.exe') { throw '需要专用控制台' }
$dir = (Get-Item -LiteralPath $CaseDir).FullName
$dwg = (Get-Item -LiteralPath (Join-Path $dir 'case.dwg')).FullName
$scr = (Get-Item -LiteralPath (Join-Path $dir 'case.scr')).FullName
$dll = (Get-Item -LiteralPath $ExpectedDll).FullName
$id = 'QC' + [guid]::NewGuid().ToString('N')
$data = [IO.Directory]::CreateDirectory((Join-Path $dir $id)).FullName
$log = Join-Path $dir "$id.out"
$err = Join-Path $dir "$id.err"
$cli = '/isolate {0} "{1}" /i "{2}" /s "{3}" /product {4} /l {5}' -f $id, $data, $dwg, $scr, $Product, $Language
@($exe, $cli, $ExpectedHost, $dll, $ExpectedMvid) | Set-Content -LiteralPath "$log.plan" -Encoding UTF8
$p = Start-Process -FilePath $exe -WorkingDirectory $dir -ArgumentList $cli -PassThru -NoNewWindow `
     -RedirectStandardOutput $log -RedirectStandardError $err
$null = $p.Handle
if (-not $p.WaitForExit(120000)) {
    if (-not $p.HasExited) { $p.Kill() }
    if (-not $p.WaitForExit(10000)) { throw "超时且未确认退出，保留现场 $dir" }
    throw "控制台超时，检查 $log 和 $err"
}
$p.WaitForExit()
if ($p.ExitCode -ne 0) { throw "退出码 $($p.ExitCode)，检查 $log 和 $err" }
$text = [IO.File]::ReadAllText($log, [Text.Encoding]::Unicode)
# 只采集独立标记和 INFO 的两个字段，保留重复项并按顺序逐行比较。
$actual = @($text -split '[\r\n]+' | ForEach-Object { $_.Trim() } |
    Where-Object { $_ -match '^(QC_HOST=|QC_(INFO_BEGIN|INFO_END|BEFORE|CREATED|UNDONE)$|(文件|构建标识)\s*[:：])' })
$expected = @("QC_HOST=$ExpectedHost", 'QC_INFO_BEGIN', "文件：$dll", "构建标识：$ExpectedMvid",
              'QC_INFO_END', 'QC_BEFORE', 'QC_CREATED', 'QC_UNDONE')
if ($actual.Count -ne $expected.Count) { throw "输出缺失或重复，检查 $log" }
for ($i = 0; $i -lt $expected.Count; $i++) {
    if (![string]::Equals($actual[$i], $expected[$i], [StringComparison]::OrdinalIgnoreCase)) {
        throw "期望 $($expected[$i])，实际 $($actual[$i])，检查 $log"
    }
}
