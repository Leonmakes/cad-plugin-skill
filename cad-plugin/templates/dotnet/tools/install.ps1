<#
.SYNOPSIS
  从完整发布包安装或升级。没有可登记产品时返回 2，保留原安装。
  同目录运行只修复登记，也会检查清单、文件和占用。
#>
param(
    [string]$InstallDir = (Join-Path $env:APPDATA 'CadPlugins\__NAME__'),
    [string]$RegistryRoot = 'HKCU:\Software\Autodesk\AutoCAD',
    [string]$MachineRoot = 'HKLM:\SOFTWARE\Autodesk\AutoCAD',
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'acad-common.ps1')
. (Join-Path $PSScriptRoot 'deploy-common.ps1')

if ($Force) { Write-Warning '-Force 不再接管其他安装的同名登记。请先从旧位置卸载。' }
if ($MachineRoot -ne 'HKLM:\SOFTWARE\Autodesk\AutoCAD' -and $RegistryRoot -eq 'HKCU:\Software\Autodesk\AutoCAD') {
    throw '自定义 -MachineRoot 时还要提供独立的 -RegistryRoot。'
}
$code = Invoke-CadDeployment -Directory $InstallDir -Registry $RegistryRoot -Machine $MachineRoot -Source $PSScriptRoot
if ($code -eq 2) { exit 2 }
Write-Host '安装完成。重新启动 AutoCAD，输入 __PREFIX__INFO 核对实际加载的版本和路径。'
Write-Host '若 SECURELOAD=2，请让管理员核对实际 DLL 所在的档位子目录、拖入的 LSP 所在目录及组织安全策略。普通受信任目录不自动包含子目录。'
