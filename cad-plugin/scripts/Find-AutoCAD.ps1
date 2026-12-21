<#
.SYNOPSIS
  列出本机的 AutoCAD 产品、所属分档、插件目标框架，以及天正和 .NET SDK 情况。只读。
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\templates\dotnet\tools\acad-common.ps1')

$list = @(Get-InstalledAcad | Sort-Object Version, Product)
if (-not $list) {
    Write-Warning '没找到 AutoCAD（HKLM\SOFTWARE\Autodesk\AutoCAD）。只能写 LISP，或用 -AcadDir 指向 SDK/NuGet 引用目录编译 .NET。'
} else {
    $running = @(Get-Process acad -ErrorAction SilentlyContinue | Where-Object Path)
    $list | ForEach-Object {
        $dir = $_.Dir
        $family = Get-AcadFamily $_.Major
        [pscustomobject]@{
            AutoCAD       = $_.Name
            Product       = "$($_.Release)\$($_.Product)"
            Band          = $(if ($family) { $family.Band } else { '不在支持表' })
            ReferenceTfm  = $(if ($_.RuntimeMajor -eq 10) { 'net10.0-windows' } elseif ($family) { $family.Tfm } else { '' })
            FileVersion   = $_.Version.ToString()
            Started       = Test-Path -LiteralPath "HKCU:\Software\Autodesk\AutoCAD\$($_.Release)\$($_.Product)"   # 启动过才能登记
            CoreConsole   = Test-Path -LiteralPath (Join-Path $dir 'accoreconsole.exe')
            AcadRunning   = [bool]($running | Where-Object { [IO.Path]::GetDirectoryName($_.Path) -eq $dir })   # 同目录的产品共享 acad.exe，只说明有进程
            Dir           = $dir
        }
    } | Format-List
    Write-Host 'ReferenceTfm 仅说明本机引用要求。R25 通用包需早期 2025 的 .NET 8 引用。实际构建范围见使用说明。'
}

if (Test-Path 'HKCU:\Software\Tangent') {
    $tz = Get-ChildItem 'HKCU:\Software\Tangent' | Select-Object -ExpandProperty PSChildName
    Write-Host "检测到天正：$($tz -join ', ')。插件要在「天正启动的 CAD」里也测一遍。" -ForegroundColor Yellow
}

if (Get-Command dotnet -ErrorAction SilentlyContinue) {
    $sdks = @(& dotnet --list-sdks 2>$null | ForEach-Object { ($_ -split ' ')[0] })
    Write-Host ".NET SDK：$(if ($sdks) { $sdks -join ', ' } else { '无' })"
} else {
    Write-Warning '没装 .NET SDK（写 LISP 不需要）。编 .NET 插件需要 8 或更新；R25 更新版专包和 2027 需要 SDK 10：https://dotnet.microsoft.com/download'
}
