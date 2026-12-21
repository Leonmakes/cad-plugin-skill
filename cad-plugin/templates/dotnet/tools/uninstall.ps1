<#
.SYNOPSIS
  卸载本插件。保留日志和其他文件，清单异常、文件修改或占用时停止。
#>
param(
    [string]$InstallDir = (Join-Path $env:APPDATA 'CadPlugins\__NAME__'),
    [string]$RegistryRoot = 'HKCU:\Software\Autodesk\AutoCAD',
    # 私有测试树需要与安装时配对的机器端根，才能判断已移除产品。不会从私有树回退真实根。
    [string]$MachineRoot = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'acad-common.ps1')
. (Join-Path $PSScriptRoot 'deploy-common.ps1')

$null = Invoke-CadDeployment -Directory $InstallDir -Registry $RegistryRoot -Machine $MachineRoot
Write-Host '已卸载。日志和其他非本插件文件已保留。' -ForegroundColor Green
