<#
.SYNOPSIS
  在解压目录只读核验主 DLL、依赖和工具。不会登记、加载或修改任何文件。
#>
[CmdletBinding()]
param([switch]$PassThru)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'acad-common.ps1')
. (Join-Path $PSScriptRoot 'deploy-common.ps1')

try {
    $package = Read-CadPackage $PSScriptRoot
    # 核验整份解压包，拦住未列入清单的旧依赖和额外工具。
    # 逐层检查目录，不跟随链接。安装目录包含本机收据，不用于此检查。
    $dirs = [Collections.Generic.Stack[string]]::new()
    $dirs.Push($PSScriptRoot)
    while ($dirs.Count) {
        foreach ($item in Get-ChildItem -LiteralPath $dirs.Pop() -Force) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "包内存在链接：$($item.FullName)"
            }
            if ($item.PSIsContainer) {
                $dirs.Push($item.FullName)
                continue
            }
            $rel = $item.FullName.Substring($PSScriptRoot.TrimEnd('\').Length + 1)
            if (!$package.Files.ContainsKey($rel)) { throw "解压目录中有额外文件：$rel" }
        }
    }
    Write-Host "__NAME__ 校验通过，共 $($package.Files.Count) 个文件（含清单）。" -ForegroundColor Green
    Write-Host '请确认发布来源可信。校验通过仅表示内容与本包清单一致。'
    # 批处理只接受完整校验后的显式成功结果，防止空白或截断的脚本被误判为通过。
    if ($PassThru) { return $true }
} catch {
    throw "校验失败，请将可信 ZIP 完整解压到新的空目录后再试。$($_.Exception.Message)"
}
