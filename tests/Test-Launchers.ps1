<#
.SYNOPSIS
  在隔离目录验证三个批处理入口。安装和卸载只运行替身，不接触 CAD 或注册表。
  测试需要允许执行本地未签名测试脚本的 Windows 环境。
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$tools = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..\cad-plugin\templates\dotnet\tools')).FullName
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root = Join-Path $temp ('CadLaunch-' + [guid]::NewGuid().ToString('N'))
$fixture = Join-Path $root "space [1] O'Brien !"
$savedError = $env:ERRORLEVEL
$savedPolicy = $env:PSExecutionPolicyPreference

function Invoke-LauncherCheck([string]$Entry, [int]$Expected, [string]$Arg) {
    $ErrorActionPreference = 'Continue'
    $argsList = @()
    if ($Arg) { $argsList += $Arg }
    $out = '' | & "$fixture\$Entry.bat" @argsList 2>&1
    $rc = $LASTEXITCODE
    if ($rc -ne $Expected) { throw "$Entry 返回 $rc，预期 $Expected。$out" }
    return ($out -join [Environment]::NewLine)
}

if (Test-Path -LiteralPath $root) { throw '测试目录已存在' }
$null = New-Item -ItemType Directory -Path $root
try {
    $null = [IO.Directory]::CreateDirectory($fixture)
    # 只复制三个启动器。安装和卸载替身仅打印标记并退出。
    foreach ($entry in 'Install','Uninstall','Verify') {
        Copy-Item -LiteralPath "$tools\$entry.bat" -Destination $fixture
        $stub = "$fixture\$entry.ps1"
        foreach ($code in 0,1,2) {
            $finish = if ($entry -eq 'Verify' -and $code -eq 0) { 'return $true' } else { "exit $code" }
            [IO.File]::WriteAllText($stub,"Write-Host 'LAUNCH-STUB'`r`n$finish")
            foreach ($shadow in $null,'0','9') {
                $env:ERRORLEVEL = $shadow
                $output = Invoke-LauncherCheck $entry $code
                if (!$output.Contains('LAUNCH-STUB')) { throw "$entry 未运行替身" }
            }
        }
        Write-Host "PASS $entry 返回 0、1、2，覆盖未设置及继承 ERRORLEVEL=0、9"
    }

    # 在子进程中模拟从安装目录卸载，启动器会在脚本返回前消失。
    [IO.File]::WriteAllText("$fixture\Uninstall.ps1",@'
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetDirectoryName($PSScriptRoot)
if ([IO.Path]::GetFileName($root) -notmatch '^CadLaunch-[a-f0-9]{32}$' -or
    [IO.Path]::GetDirectoryName($root) -ne [IO.Path]::GetTempPath().TrimEnd('\')) { throw 'Unexpected test path' }
Remove-Item -LiteralPath "$PSScriptRoot\Uninstall.bat"
exit 2
'@
    )
    $env:ERRORLEVEL = '0'
    $null = Invoke-LauncherCheck Uninstall 2
    if (Test-Path -LiteralPath "$fixture\Uninstall.bat") { throw '替身未移除启动器' }
    Write-Host 'PASS 自卸载时保留退出码'

    # 截断至辅助脚本已引入、目录检查尚未开始。无报错也不得返回成功。
    foreach ($script in 'acad-common.ps1','deploy-common.ps1') {
        Copy-Item -LiteralPath "$tools\$script" -Destination $fixture -Force
    }
    $verify = "$fixture\Verify.ps1"
    $source = [IO.File]::ReadAllText("$tools\Verify.ps1")
    foreach ($broken in '', 'exit 0', $source.Substring(0,$source.IndexOf('try {'))) {
        [IO.File]::WriteAllText($verify,$broken,[Text.UTF8Encoding]::new($true))
        $null = Invoke-LauncherCheck Verify 1
    }
    Write-Host 'PASS 拒绝空白脚本、仅返回 0 的脚本和截断脚本'

    Copy-Item -LiteralPath "$tools\Verify.ps1" -Destination $fixture -Force
    $output = Invoke-LauncherCheck Verify 1 "$root\package [2] O'Brien !.zip"
    if (!$output.Contains('Double-click Verify.bat')) { throw "入口未拒绝参数。$output" }
    Write-Host 'PASS 只支持无参数预检解压目录'

    $output = Invoke-LauncherCheck Verify 1
    if (!$output.Contains('manifest.json')) { throw "缺少清单却没有进入校验。$output" }

    # 用真实预检脚本和最小清单检查成功分支。模拟 DLL 只是数据，安装与卸载仍是替身。
    . "$fixture\deploy-common.ps1"
    foreach ($name in $script:PackageFiles) {
        if (![IO.File]::Exists("$fixture\$name")) { [IO.File]::WriteAllText("$fixture\$name",'1.0') }
    }
    $band = '2019-2020'
    $null = [IO.Directory]::CreateDirectory("$fixture\$band")
    $dll = "$band\__NAME__.dll"
    [IO.File]::WriteAllText("$fixture\$dll",'sample')
    $id = Get-CadBandDigest $band @{ $dll = Get-CadFileHash "$fixture\$dll" }
    $mvid = [guid]::NewGuid().ToString()
    [IO.File]::WriteAllLines("$fixture\$band\build-id.txt",@($mvid,'net472',$id))
    $entries = foreach ($name in $script:PackageFiles + @($dll,"$band\build-id.txt")) {
        @{ path = $name; sha256 = Get-CadFileHash "$fixture\$name" }
    }
    $record = @{ band = $band; release = 'R23.1'; targetFramework = 'net472'; mvid = $mvid; contentId = $id }
    $manifest = @{ name = $script:PluginId; version = '1.0'; bands = @($record); files = $entries }
    [IO.File]::WriteAllText("$fixture\manifest.json",($manifest | ConvertTo-Json -Depth 4))
    $env:ERRORLEVEL = '9'
    $null = Invoke-LauncherCheck Verify 0
    [IO.File]::AppendAllText("$fixture\$dll",'changed')
    $null = Invoke-LauncherCheck Verify 1
    Write-Host 'PASS 完整清单通过，文件变更后预检失败'

    # 本进程只临时收紧策略，组策略优先的机器需另用隔离环境验证。
    $env:PSExecutionPolicyPreference = 'Restricted'
    $output = Invoke-LauncherCheck Verify 3
    if (!$output.Contains('Policy blocked verification') -or $output.Contains('manifest.json')) {
        throw "没有准确提示预检被策略阻止。$output"
    }
    Write-Host 'PASS 区分清单不完整和脚本策略拒绝'
} finally {
    $env:ERRORLEVEL = $savedError
    $env:PSExecutionPolicyPreference = $savedPolicy
    $actual = (Resolve-Path -LiteralPath $root).ProviderPath
    if ($actual -ne $root -or [IO.Path]::GetDirectoryName($actual) -ne $temp -or
        [IO.Path]::GetFileName($actual) -notmatch '^CadLaunch-[a-f0-9]{32}$' -or
        ((Get-Item -LiteralPath $actual -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-ChildItem -LiteralPath $actual -Recurse -Force -Attributes ReparsePoint)) { throw '测试目录异常，请检查' }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
