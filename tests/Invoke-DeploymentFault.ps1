# 仅供 Test-Deployment.ps1 的专用子进程使用。退出码 81 表示捕获到预期异常，82 模拟进程中断。
param(
    [Parameter(Mandatory)][ValidatePattern('^CadPluginTest-[a-f0-9]{32}\z')][string]$Token,
    [Parameter(Mandatory)][ValidateSet('Throw','InstallFile','InstallRegistry','UninstallFile','UninstallRegistry')][string]$Fault
)
$ErrorActionPreference = 'Stop'
$work = Join-Path ([IO.Path]::GetTempPath()) $Token
$tree = "HKCU:\Software\$Token"
$user = "$tree\User"
$dest = "$work\installed\SampleTool"
$pkg = "$work\upgrade"
if (!(Test-Path -LiteralPath $user) -or !(Test-Path -LiteralPath "$tree\Machine") -or
    !(Test-Path -LiteralPath "$pkg\manifest.json")) { throw '缺少专用测试环境' }

# 只在此子进程替换故障点，直接使用解压包中的部署函数，发布代码无需测试开关。
. "$pkg\acad-common.ps1"
. "$pkg\deploy-common.ps1"
$originalMove = ${function:Move-CadFile}
function Move-CadFile {
    param($From, $To, $Hash)
    & $originalMove @PSBoundParameters
    # 已移走旧 DLL，尚未切换新 DLL。
    if ($Fault -like '*File' -and $From.StartsWith("$dest\") -and
        [IO.Path]::GetFileName($From) -eq 'SampleTool.dll') { [Environment]::Exit(82) }
}
function New-ItemProperty {
    param($LiteralPath, $Name, $Value, $PropertyType, [switch]$Force)
    if (!$LiteralPath.StartsWith("$user\")) { throw '超出私有测试树' }
    if ($Name -eq 'LOADER') {
        if ($Fault -eq 'Throw') { throw 'TEST_WRITE_LOADER' }
        if ($Fault -eq 'InstallRegistry' -and $LiteralPath.EndsWith('\ACAD-4001:409\Applications\SampleTool')) {
            [Environment]::Exit(82)
        }
    }
    Microsoft.PowerShell.Management\New-ItemProperty @PSBoundParameters
}
function Remove-ItemProperty {
    param($LiteralPath, $Name)
    if (!$LiteralPath.StartsWith("$user\")) { throw '超出私有测试树' }
    Microsoft.PowerShell.Management\Remove-ItemProperty @PSBoundParameters
    if ($Fault -eq 'UninstallRegistry' -and $Name -eq 'LOADER' -and
        $LiteralPath.EndsWith('\ACAD-4001:409\Applications\SampleTool')) { [Environment]::Exit(82) }
}

try {
    if ($Fault -like 'Uninstall*') {
        Invoke-CadDeployment -Directory $dest -Registry $user
    } else {
        Invoke-CadDeployment -Directory $dest -Registry $user -Machine "$tree\Machine" -Source $pkg
    }
} catch {
    if ($Fault -eq 'Throw' -and $_.Exception.Message -match 'TEST_WRITE_LOADER') { exit 81 }
    throw
}
throw "未触发预期故障 $Fault"
