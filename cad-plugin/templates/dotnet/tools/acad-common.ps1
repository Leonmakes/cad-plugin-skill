# 兼容 Windows PowerShell 5.1 和 PowerShell 7。所有入口使用同一组引用检查。
# 每个 R 主版本只发一个 DLL。具体最低次版本和目标框架还要看清单。
param([string]$InspectReferences)
if ($InspectReferences) {
    # 仅 Windows PowerShell 5.1 的独立只读子进程使用。标准输出仅包含两个整数。
    $ErrorActionPreference = 'Stop'
    foreach ($file in 'acdbmgd.dll','accoremgd.dll') {
        $bytes = [IO.File]::ReadAllBytes([IO.Path]::Combine($InspectReferences, $file))
        $assembly = [Reflection.Assembly]::ReflectionOnlyLoad($bytes)
        $refs = @($assembly.GetReferencedAssemblies() | Where-Object Name -eq 'System.Runtime')
        if ($refs.Count -ne 1) { throw "无法确定 $file 的目标运行时" }
        $refs[0].Version.Major
    }
    return
}
$script:AcadFamilies = @{
    19 = @{ Band = '2013-2014'; Tfm = 'net472' }
    20 = @{ Band = '2015-2016'; Tfm = 'net472' }
    21 = @{ Band = '2017';      Tfm = 'net472' }
    22 = @{ Band = '2018';      Tfm = 'net472' }
    23 = @{ Band = '2019-2020'; Tfm = 'net472' }
    24 = @{ Band = '2021-2024'; Tfm = 'net472' }
    25 = @{ Band = '2025-2026'; Tfm = 'net8.0-windows' }
    26 = @{ Band = '2027';      Tfm = 'net10.0-windows' }
}

$script:AcadReleaseYears = @{
    'R19.0' = 2013; 'R19.1' = 2014; 'R20.0' = 2015; 'R20.1' = 2016
    'R21.0' = 2017; 'R22.0' = 2018; 'R23.0' = 2019; 'R23.1' = 2020
    'R24.0' = 2021; 'R24.1' = 2022; 'R24.2' = 2023; 'R24.3' = 2024
    'R25.0' = 2025; 'R25.1' = 2026; 'R26.0' = 2027
}

function Get-AcadFamily([int]$Major) {
    if ($script:AcadFamilies.ContainsKey($Major)) { return $script:AcadFamilies[$Major] }
    return $null
}

function ConvertTo-AcadVersion([string]$Release) {
    if ($script:AcadReleaseYears.ContainsKey($Release)) { return [version]$Release.Substring(1) }
    return $null
}

function Test-AcadProductKey([string]$Release, [string]$Product) {
    return ($script:AcadReleaseYears.ContainsKey($Release) -and $Product -match '^ACAD-[0-9A-Fa-f]{4}:[0-9A-Fa-f]{3,4}\z')
}

function Resolve-FullPath([string]$Path) {
    $p = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $p = [IO.Path]::GetFullPath($p)
    if ($p.Length -gt 3) { $p = $p.TrimEnd('\') }
    return $p
}

function Test-UnderDir([string]$Child, [string]$Parent) {
    return $Child.StartsWith($Parent.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Test-FileLocked([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try { $s = [IO.File]::Open($Path, 'Open', 'ReadWrite', 'None'); $s.Close(); return $false }
    catch { return $true }
}

# 只读取引用表，不执行 AutoCAD 代码，不依赖目标机器装有 .NET SDK。
function Get-AcadRuntimeMajors([string]$Dir) {
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        # 同一 R25.0 的更新前后 DLL 可能具有相同程序集标识，不能共用反射加载上下文。
        # -File 直接输出整数，避免 -Command 脚本块对管道输入和 CLIXML 会话的依赖。
        $runtime = @(& "$PSHOME\powershell.exe" -NoProfile -NonInteractive -File $PSCommandPath -InspectReferences $Dir)
        if ($LASTEXITCODE -ne 0 -or $runtime.Count -ne 2 -or $runtime[0] -notmatch '^\d+$' -or $runtime[1] -notmatch '^\d+$') {
            throw "无法读取 System.Runtime 引用：$Dir"
        }
        return [int[]]$runtime
    }
    foreach ($file in 'acdbmgd.dll', 'accoremgd.dll') {
        $path = Join-Path $Dir $file
        $runtime = $null
        $stream = [IO.File]::OpenRead($Path)
        $pe = $null
        try {
            $pe = [System.Reflection.PortableExecutable.PEReader]::new($stream)
            $md = [System.Reflection.Metadata.PEReaderExtensions]::GetMetadataReader($pe)
            foreach ($handle in $md.AssemblyReferences) {
                $ref = $md.GetAssemblyReference($handle)
                if ($md.GetString($ref.Name) -eq 'System.Runtime') { $runtime = $ref.Version.Major; break }
            }
        } finally {
            if ($pe) { $pe.Dispose() }
            $stream.Dispose()
        }
        if (-not $runtime) { throw "引用缺少可识别的 System.Runtime：$path" }
        $runtime
    }
}

function Get-AcadRefInfo([string]$Dir) {
    $dir = Resolve-FullPath $Dir
    $versions = foreach ($base in 'acdbmgd', 'accoremgd') {
        $path = Join-Path $dir "$base.dll"
        if (-not [IO.File]::Exists($path)) { throw "缺少 AutoCAD 引用：$path" }
        $assembly = [Reflection.AssemblyName]::GetAssemblyName($path)
        $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($path)
        $release = "R$($vi.FileMajorPart).$($vi.FileMinorPart)"
        if ($assembly.Name -ne $base -or $assembly.Version.ToString(2) -ne $release.Substring(1)) {
            throw "程序集标识与文件版本不一致：$path"
        }
        if (-not $script:AcadReleaseYears.ContainsKey($release)) { throw "不支持的 AutoCAD 引用：$release" }
        [pscustomobject]@{
            File = [version]::new($vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart)
            Assembly = $assembly.Version
        }
    }
    $a,$b = $versions
    if ($a.File -ne $b.File -or $a.Assembly -ne $b.Assembly) {
        throw "acdbmgd 与 accoremgd 不配套：$dir。请使用同一版本、同一更新的引用。"
    }
    $runtime = 4
    if ($a.File.Major -ge 25) {
        $runtime,$other = Get-AcadRuntimeMajors $dir
        if ($runtime -ne $other -or $runtime -notin 8,10 -or ($a.File.Major -eq 26 -and $runtime -ne 10)) {
            throw "AutoCAD 引用的 .NET 版本冲突或不在支持表内：$dir ($runtime / $other)"
        }
    }
    $family = Get-AcadFamily $a.File.Major
    [pscustomobject]@{
        Name         = "AutoCAD $($script:AcadReleaseYears[$release])"
        Year         = $script:AcadReleaseYears[$release]
        Version      = $a.File
        Release      = $release
        Major        = $a.File.Major
        Band         = $family.Band
        RuntimeMajor = $runtime
        Dir          = $dir
        Product      = ''
    }
}

function Get-InstalledAcad([string]$MachineRoot = 'HKLM:\SOFTWARE\Autodesk\AutoCAD') {
    if (-not (Test-Path -LiteralPath $MachineRoot)) { return }
    foreach ($rel in Get-ChildItem -LiteralPath $MachineRoot) {
        foreach ($prod in Get-ChildItem -LiteralPath $rel.PSPath) {
            if (-not (Test-AcadProductKey $rel.PSChildName $prod.PSChildName)) {
                if ($prod.PSChildName -like 'ACAD-*') {
                    Write-Warning "忽略未识别的产品键：$($rel.PSChildName)\$($prod.PSChildName)"
                }
                continue
            }
            $p = Get-ItemProperty -LiteralPath $prod.PSPath
            if (-not $p.AcadLocation -or $p.AcadLocation -notmatch '^(?:[a-z]:[\\/]|\\\\)') {
                Write-Warning "无法确认产品安装目录：$($rel.PSChildName)\$($prod.PSChildName)"
                continue
            }
            try {
                $target = Get-AcadRefInfo $p.AcadLocation
                if ($target.Release -ne $rel.PSChildName) { throw "目录中的引用为 $($target.Release)" }
                if ($p.ProductName) { $target.Name = $p.ProductName }
                $target.Product = $prod.PSChildName
                $target
            } catch {
                Write-Warning "忽略 $($rel.PSChildName)\$($prod.PSChildName)：$($_.Exception.Message)"
            }
        }
    }
}

function Test-AcadBandSupport($Product, $BandInfo) {
    $minimum = ConvertTo-AcadVersion $BandInfo.release
    $actual = ConvertTo-AcadVersion $Product.Release
    if (-not $minimum -or -not $actual -or $actual.Major -ne $minimum.Major -or $actual -lt $minimum) { return $false }
    $family = Get-AcadFamily $actual.Major
    if ($BandInfo.band -ne $family.Band -or $Product.Band -ne $family.Band) { return $false }
    if ($actual.Major -eq 25) {
        if ($BandInfo.targetFramework -eq 'net10.0-windows') { return ($Product.RuntimeMajor -eq 10) }
        return ($minimum.Minor -eq 0 -and $BandInfo.targetFramework -eq 'net8.0-windows' -and $Product.RuntimeMajor -in 8,10)
    }
    return ($BandInfo.targetFramework -eq $family.Tfm)
}
