<#
.SYNOPSIS
  从模板生成一个新插件工程。目标目录已存在就停止，不覆盖任何文件。

.EXAMPLE
  .\New-CadPlugin.ps1 -Name LayerTools -Prefix LT -OutDir D:\code
  .\New-CadPlugin.ps1 -Name QuickCircle -Prefix QC -Kind lisp -OutDir .
#>
param(
    [Parameter(Mandatory)][string]$Name,
    [string]$Prefix,
    [ValidateSet('dotnet', 'lisp')][string]$Kind = 'dotnet',
    [Parameter(Mandatory)][string]$OutDir,
    # LISP 文件编码：ansi = 系统代码页（2020 及以下、或 LISPSYS=0），utf8 = 2021+ 且 LISPSYS=1/2
    [ValidateSet('ansi', 'utf8')][string]$LispEncoding = 'ansi',
    # 为其他电脑生成旧版 LISP 时指定其 ANSI 代码页，例如 936。
    [ValidateRange(1, 65535)][int]$CodePage
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\templates\dotnet\tools\acad-common.ps1')

# ---- 名称和前缀 ----
$csharpKeywords = 'abstract as base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach goto if implicit in int interface internal is lock long namespace new null object operator out override params private protected public readonly ref return sbyte sealed short sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked unsafe ushort using virtual void volatile while' -split ' '
$deviceNames = 'CON PRN AUX NUL COM1 COM2 COM3 COM4 COM5 COM6 COM7 COM8 COM9 LPT1 LPT2 LPT3 LPT4 LPT5 LPT6 LPT7 LPT8 LPT9' -split ' '
if ($Name -cnotmatch '\A[A-Za-z][A-Za-z0-9]{1,40}\z') { throw 'Name 只能用英文字母和数字，以字母开头，2～41 个字符。' }
if ($csharpKeywords -contains $Name.ToLowerInvariant()) { throw "Name 不能是 C# 关键字：$Name" }
if ($deviceNames -contains $Name.ToUpperInvariant()) { throw "Name 不能是 Windows 保留名：$Name" }

if (-not $Prefix) {
    $Prefix = $Name -creplace '[^A-Z]', ''
    if ($Prefix.Length -lt 2) {
        $letters = $Name -creplace '[^A-Za-z]', ''
        if ($letters.Length -lt 2) { throw "$Name 只有一个字母，无法自动生成前缀。请另加 -Prefix AB（2～5 个英文字母）。" }
        $Prefix = $letters.Substring(0, 2)
    }
    if ($Prefix.Length -gt 5) { $Prefix = $Prefix.Substring(0, 5) }
}
$Prefix = $Prefix.ToUpperInvariant()
if ($Prefix -cnotmatch '\A[A-Z]{2,5}\z') { throw "Prefix 必须是 2～5 个英文字母：$Prefix" }
if ($Prefix -match '^T') { Write-Warning "前缀 $Prefix 以 T 开头：天正命令大多以 T 开头，容易撞名或让用户混淆。" }

# ---- 路径：统一解析成绝对路径，检查和写入用同一个结果 ----
$template = Resolve-FullPath (Join-Path $PSScriptRoot "..\templates\$Kind")
$target = Join-Path (Resolve-FullPath $OutDir) $Name
if (Test-Path -LiteralPath $target) { throw "$target 已存在，不会覆盖。换一个名字或目录。" }

$utf8Bom = [Text.UTF8Encoding]::new($true, $true)
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$lisp = $utf8
if ($PSBoundParameters.ContainsKey('CodePage') -and ($Kind -ne 'lisp' -or $LispEncoding -ne 'ansi')) {
    throw '-CodePage 只适用于 -Kind lisp -LispEncoding ansi。'
}
if ($Kind -eq 'lisp' -and $LispEncoding -eq 'ansi') {
    # Windows PowerShell 的 Default 是系统 ACP。PowerShell 7 的 Default 是 UTF-8。
    $cp = $CodePage
    if (!$cp) {
        if ($PSVersionTable.PSEdition -eq 'Desktop') { $cp = [Text.Encoding]::Default.CodePage }
        else { $cp = [Text.CodePagesEncodingProvider]::Instance.GetEncoding(0).CodePage }
    }
    if (!$cp -or $cp -in 1200,1201,12000,12001,65000) { throw '无法确定适用的 ANSI 代码页，请用 -CodePage 指定目标电脑的 Windows 代码页。' }
    try {
        $lisp = [Text.Encoding]::GetEncoding($cp, [Text.EncoderFallback]::ExceptionFallback, [Text.DecoderFallback]::ExceptionFallback)
    } catch { throw "不支持代码页 $cp，请核对目标电脑的代码页。" }
}

# 先严格预编码和回读全部文件。任何字符无法表示时不创建目标目录。
$jobs = foreach ($f in Get-ChildItem -LiteralPath $template -Recurse -File -Force) {
    $rel = $f.FullName.Substring($template.Length + 1).Replace('__NAME__', $Name)
    $text = [IO.File]::ReadAllText($f.FullName, $utf8).Replace('__NAME__', $Name).Replace('__PREFIX__', $Prefix)
    $enc = switch ($f.Extension) {
        '.ps1' { $utf8Bom }
        '.lsp' { $lisp }
        default { $utf8 }
    }
    try {
        $bytes = $enc.GetBytes($text)
        if (![string]::Equals($text, $enc.GetString($bytes), [StringComparison]::Ordinal)) { throw '字符回读不一致' }
    } catch {
        throw "$rel 无法以代码页 $($enc.CodePage) 无损保存。核对目标代码页或改用纯 ASCII 提示。AutoCAD 2021+ 且 LISPSYS=1/2 可用 -LispEncoding utf8。"
    }
    [pscustomobject]@{ Path = Join-Path $target $rel; Bytes = [byte[]]($enc.GetPreamble() + $bytes) }
}
New-Item -ItemType Directory -Path $target | Out-Null
foreach ($j in $jobs) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($j.Path)) | Out-Null
    $stream = [IO.File]::Open($j.Path, 'CreateNew', 'Write', 'None')
    try { $stream.Write($j.Bytes, 0, $j.Bytes.Length) } finally { $stream.Dispose() }
}

Write-Host "已生成：$target" -ForegroundColor Green
Write-Host "命令前缀：$Prefix"
if ($Kind -eq 'dotnet') {
    $quoted = $target.Replace("'", "''")
    Write-Host "Set-Location -LiteralPath '$quoted'"
    Write-Host '在 src\Commands.cs 的 #if DEBUG 外添加业务命令，再用 .\build.ps1 -AcadDir 指定目标引用目录。'
} else {
    Write-Host "LISP 代码页 $($lisp.CodePage)"
    Write-Host "下一步：把 $Name.lsp 拖进 AutoCAD 绘图区，输入 ${Prefix}CIRCLES"
}
