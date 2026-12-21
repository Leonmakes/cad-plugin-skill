<#
.SYNOPSIS
  默认构建一个目标。有多处安装时用 -AcadDir 选择，多档分发才传多个目录。
.EXAMPLE
  .\build.ps1
  .\build.ps1 -AcadDir "C:\Program Files\Autodesk\AutoCAD 2020"
  .\build.ps1 -AcadDir D:\refs\2014, D:\refs\2025-original
  .\build.ps1 -AcadDir D:\refs\2025-updated -R25Net10
#>
param(
    [string[]]$AcadDir,
    [ValidateSet('Release','Debug')][string]$Configuration = 'Release',
    [switch]$R25Net10
)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath($PSScriptRoot)
# MSBuild 可能把工程目录名内的 %27 等解码到另一目录，连还原路径也受影响。
if ($root -match '%[0-9a-f]{2}') {
    throw '工程路径含有 MSBuild 转义序列（如 %27）。请将工程移到不含这类字符的目录。'
}
$name = '__NAME__'
. (Join-Path $root 'tools\acad-common.ps1')
. (Join-Path $root 'tools\deploy-common.ps1')

function Invoke-CadDotnet([string[]]$Arguments) {
    $saved = $ErrorActionPreference
    try {
        # PS 5.1 可能将原生 stderr 转成异常。保留全部输出并检查原生退出码。
        $ErrorActionPreference = 'Continue'
        $lines = & $dotnet @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $saved }
    if ($code -ne 0) {
        $lines | ForEach-Object { Write-Host $_ }
        throw "dotnet 执行失败（退出码 $code）。请检查上面的首个错误。"
    }
    $lines
}

# 先检查目录本身，再逐层检查子项。不能顺着目录联接点进入其他项目。
function Assert-CadBuildPath([string]$Path, [switch]$Tree) {
    if ($Path -ne $root -and -not (Test-UnderDir ([IO.Path]::GetFullPath($Path)) $root)) {
        throw "路径不在项目内：$Path"
    }
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $node = Get-Item -LiteralPath $Path -Force
    if ($node.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "构建目录包含链接：$Path" }
    if ($Tree -and $node.PSIsContainer) {
        foreach ($child in Get-ChildItem -LiteralPath $Path -Force) { Assert-CadBuildPath $child.FullName -Tree }
    }
}

# MSBuild 在复制符号和本地依赖时，把 -o 路径嵌进单引号表达式。
function ConvertTo-CadOutputPath([string]$Path) {
    return $Path.Replace('%', '%25').Replace("'", '%27')
}

# 用已安装 SDK 编一个独立的元数据读取器。只读 PE，不加载插件或 AutoCAD 依赖。
function New-CadInspector([string]$Dir, [int]$Sdk) {
    $null = [IO.Directory]::CreateDirectory($Dir)
    $project = Join-Path $Dir 'ReadPlugin.csproj'
    [IO.File]::WriteAllText($project, @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net$Sdk.0</TargetFramework>
    <OutputType>Exe</OutputType>
    <UseAppHost>false</UseAppHost>
    <NuGetAudit>false</NuGetAudit>
  </PropertyGroup>
</Project>
"@
    )
    [IO.File]::WriteAllText((Join-Path $Dir 'ReadPlugin.cs'), @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;
using System.Text.Json;

// Scan the unpacked archive, including dependencies and nested native components.
if (args[0] == "--archive") {
    foreach (var path in Directory.EnumerateFiles(args[1], "*", SearchOption.AllDirectories)) {
        using var stream = File.OpenRead(path);
        if (stream.ReadByte() != 'M' || stream.ReadByte() != 'Z') continue;
        stream.Position = 0;
        using var image = new PEReader(stream);
        if (image.HasMetadata) {
            // CallerFilePath emits an ordinary string literal, independent of PDB settings.
            var metadata = image.GetMetadataReader();
            for (var handle = metadata.GetNextHandle(default(UserStringHandle));
                 !handle.IsNil; handle = metadata.GetNextHandle(handle)) {
                var text = metadata.GetUserString(handle);
                if (Path.IsPathFullyQualified(text) &&
                    (text.EndsWith(".cs", StringComparison.OrdinalIgnoreCase) ||
                     text.EndsWith(".vb", StringComparison.OrdinalIgnoreCase) ||
                     text.EndsWith(".fs", StringComparison.OrdinalIgnoreCase))) {
                    Console.Error.WriteLine("Unmapped source path in " + path + ". Check PathMap for linked sources and CallerFilePath.");
                    Environment.ExitCode = 1;
                    return;
                }
            }
        }
        foreach (var entry in image.ReadDebugDirectory()) {
            if (entry.Type == DebugDirectoryEntryType.CodeView) {
                CheckPath(image.ReadCodeViewDebugDirectoryData(entry).Path, path);
            } else if (entry.Type == DebugDirectoryEntryType.EmbeddedPortablePdb) {
                using var provider = image.ReadEmbeddedPortablePdbDebugDirectoryData(entry);
                var pdb = provider.GetMetadataReader();
                foreach (var doc in pdb.Documents) CheckPath(pdb.GetString(pdb.GetDocument(doc).Name), path);
            }
        }
    }
    return;
}

static void CheckPath(string raw, string image) {
    var path = raw.Replace('\\', '/');
    if (Path.IsPathRooted(path) && !path.StartsWith("/_/", StringComparison.Ordinal))
        throw new InvalidDataException("Unmapped debug path in " + image + ". Check PathMap or replace this dependency.");
}

using var file = File.OpenRead(args[0]);
using var pe = new PEReader(file);
var md = pe.GetMetadataReader();
var mvid = md.GetGuid(md.GetModuleDefinition().Mvid);

bool Matches(CustomAttribute attr, string name) {
    if (attr.Constructor.Kind != HandleKind.MemberReference) return false;
    var ctor = md.GetMemberReference((MemberReferenceHandle)attr.Constructor);
    if (ctor.Parent.Kind != HandleKind.TypeReference) return false;
    var type = md.GetTypeReference((TypeReferenceHandle)ctor.Parent);
    return md.StringComparer.Equals(type.Namespace, "Autodesk.AutoCAD.Runtime")
        && md.StringComparer.Equals(type.Name, name);
}

string FullName(TypeDefinition type) {
    var name = md.GetString(type.Name);
    if (type.IsNested) return FullName(md.GetTypeDefinition(type.GetDeclaringType())) + "+" + name;
    return type.Namespace.IsNil ? name : md.GetString(type.Namespace) + "." + name;
}

bool Exported(TypeDefinition type) {
    var visibility = type.Attributes & TypeAttributes.VisibilityMask;
    return visibility == TypeAttributes.Public || (visibility == TypeAttributes.NestedPublic
        && Exported(md.GetTypeDefinition(type.GetDeclaringType())));
}

var classes = new HashSet<string>(StringComparer.Ordinal);
foreach (var handle in md.GetAssemblyDefinition().GetCustomAttributes()) {
    var attr = md.GetCustomAttribute(handle);
    if (!Matches(attr, "CommandClassAttribute")) continue;
    var value = md.GetBlobReader(attr.Value);
    if (value.ReadUInt16() != 1) throw new InvalidDataException("Invalid CommandClass");
    var name = value.ReadSerializedString();
    if (string.IsNullOrEmpty(name) || name.Contains(','))
        throw new InvalidDataException("Expected a local CommandClass type");
    classes.Add(name);
}

bool Discoverable(MethodDefinition method, bool probe = false) {
    var flags = method.Attributes;
    if ((flags & MethodAttributes.MemberAccessMask) != MethodAttributes.Public ||
        (flags & MethodAttributes.Abstract) != 0 || method.GetGenericParameters().Count != 0) return false;
    var type = md.GetTypeDefinition(method.GetDeclaringType());
    if ((type.Attributes & TypeAttributes.Interface) != 0 || type.GetGenericParameters().Count != 0 ||
        ((type.Attributes & TypeAttributes.Abstract) != 0 && (flags & MethodAttributes.Static) == 0)) return false;
    if (classes.Count == 0 ? !Exported(type) : !classes.Contains(FullName(type))) return false;
    var sig = md.GetBlobReader(method.Signature);
    sig.ReadSignatureHeader();
    if (!probe) return sig.ReadCompressedInteger() == 0 && sig.ReadSignatureTypeCode() == SignatureTypeCode.Void;
    // The LSP calls one public static string function with a ResultBuffer argument.
    if ((flags & MethodAttributes.Static) == 0 || sig.ReadCompressedInteger() != 1 ||
        sig.ReadSignatureTypeCode() != SignatureTypeCode.String || sig.ReadSignatureTypeCode() != SignatureTypeCode.TypeHandle)
        return false;
    var arg = sig.ReadTypeHandle();
    if (arg.Kind != HandleKind.TypeReference) return false;
    var param = md.GetTypeReference((TypeReferenceHandle)arg);
    return md.StringComparer.Equals(param.Namespace, "Autodesk.AutoCAD.DatabaseServices") &&
           md.StringComparer.Equals(param.Name, "ResultBuffer");
}

bool identity = false;
var commands = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
foreach (var method in md.MethodDefinitions)
foreach (var handle in md.GetMethodDefinition(method).GetCustomAttributes()) {
    var attr = md.GetCustomAttribute(handle);
    if (Matches(attr, "LispFunctionAttribute")) {
        var fn = md.GetBlobReader(attr.Value);
        if (fn.ReadUInt16() == 1 && fn.ReadSerializedString() == "CADPLUGIN___NAME___IDENTITY" &&
            Discoverable(md.GetMethodDefinition(method), true)) identity = true;
        continue;
    }
    if (!Matches(attr, "CommandMethodAttribute") || !Discoverable(md.GetMethodDefinition(method))) continue;
    var ctor = md.GetMemberReference((MemberReferenceHandle)attr.Constructor);
    // CommandMethod(globalName, ...) or CommandMethod(groupName, globalName, ...).
    var signature = md.GetBlobReader(ctor.Signature);
    signature.ReadSignatureHeader();
    int count = signature.ReadCompressedInteger();
    var value = md.GetBlobReader(attr.Value);
    if (signature.ReadSignatureTypeCode() != SignatureTypeCode.Void ||
        signature.ReadSignatureTypeCode() != SignatureTypeCode.String || value.ReadUInt16() != 1)
        throw new InvalidDataException("Unknown CommandMethod signature");
    string command = value.ReadSerializedString();
    if (count > 1 && signature.ReadSignatureTypeCode() == SignatureTypeCode.String)
        command = value.ReadSerializedString();
    if (string.IsNullOrWhiteSpace(command)) throw new InvalidDataException("Empty GlobalName");
    commands.Add(command);
}
Console.WriteLine(JsonSerializer.Serialize(new { mvid, commands, identity, classes }));
'@
    )
    $bin = Join-Path $Dir 'out'
    Invoke-CadDotnet @('build', $project, '-nologo', '-v:q', '-o', (ConvertTo-CadOutputPath $bin)) | Out-Host
    return Join-Path $bin 'ReadPlugin.dll'
}

function Assert-CadArchive([string]$Zip, [string]$CheckDir, [string]$ManifestPath, [string]$Inspector) {
    [IO.Compression.ZipFile]::ExtractToDirectory($Zip, $CheckDir)
    $copy = Join-Path $CheckDir 'manifest.json'
    if ((Get-FileHash -LiteralPath $copy).Hash -ne (Get-FileHash -LiteralPath $ManifestPath).Hash) {
        throw 'ZIP 中的清单与发布清单不符。'
    }
    # 与安装和预检共用清单及哈希核对。只调用工程中的函数，不执行 ZIP 内的脚本。
    $checked = Read-CadPackage $CheckDir
    foreach ($file in Get-ChildItem -LiteralPath $CheckDir -File -Force -Recurse) {
        $rel = $file.FullName.Substring($CheckDir.Length + 1)
        if (-not $checked.Files.ContainsKey($rel)) { throw "ZIP 含有未登记文件：$rel" }
    }
    Invoke-CadDotnet @($Inspector, '--archive', $CheckDir) | Out-Host
}

$dotnet = (Get-Command dotnet -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $dotnet) { throw '没找到 dotnet。请安装 .NET SDK 8 或更新版本。' }
$sdk = [int]((Invoke-CadDotnet @('--version') | Select-Object -Last 1) -split '\.')[0]
if ($sdk -lt 8) { throw '需要 .NET SDK 8 或更新版本。' }

# 1. 发布目标优先。显式传错目录、未知版本或缺少 R25 基线都要停止，不能悄悄缩小范围。
if ($AcadDir) { $candidates = @(foreach ($dir in $AcadDir) { Get-AcadRefInfo $dir }) }
else {
    $candidates = @(Get-InstalledAcad)
    $dirs = @($candidates.Dir | Sort-Object -Unique)
    if ($dirs.Count -gt 1) {
        throw "检测到多个 AutoCAD 目录。请用 -AcadDir 指定目标目录。可选目录：$($dirs -join '、')"
    }
}
if (-not $candidates) { throw '没找到配套的 AutoCAD 引用。请用 -AcadDir 指向安装目录或 SDK 引用目录。' }
if ($R25Net10 -and 25 -notin $candidates.Major) { throw '-R25Net10 需要提供 R25 更新后的引用。' }
$targets = foreach ($group in ($candidates | Group-Object Major | Sort-Object Name)) {
    $available = $group.Group
    if ($group.Name -eq '25') {
        if ($R25Net10) {
            $available = $available | Where-Object RuntimeMajor -eq 10
            if (-not $available) { throw 'R25 更新版专包需要 .NET 10 的 AutoCAD 2025/2026 引用。' }
        } else {
            $available = $available | Where-Object { $_.Release -eq 'R25.0' -and $_.RuntimeMajor -eq 8 }
            if (-not $available) {
                throw '兼容更新前后的 R25 包需要早期 2025 的 .NET 8 引用。仅面向已更新的宿主时，显式传 -R25Net10 并提供 .NET 10 引用。'
            }
        }
    }
    $available | Sort-Object Version, Dir, Product | Select-Object -First 1
}
if ($sdk -lt 10 -and 10 -in $targets.RuntimeMajor) { throw '本次引用需要 .NET SDK 10 或更新版本。' }
if ($targets.Dir -match '%[0-9a-f]{2}') { throw '引用路径含有 MSBuild 转义序列（如 %27），请使用其他引用目录。' }

$project = Join-Path $root "$name.csproj"
[xml]$proj = [IO.File]::ReadAllText($project)
$version = $proj.SelectSingleNode('//Version').InnerText
if ($version -notmatch '^[0-9]+(?:\.[0-9]+){1,3}(?:[-+][0-9A-Za-z.+-]+)?\z') { throw '项目 Version 必须是明确的版本号。' }
$toolsDir = Join-Path $root 'tools'
$loader = "DragIntoCAD-$name.lsp"
$tools = @('acad-common.ps1', 'deploy-common.ps1', 'install.ps1', 'uninstall.ps1', 'Install.bat', 'Uninstall.bat', 'Verify.bat', 'Verify.ps1', $loader)
$objDir = Join-Path $root 'obj'
$artifacts = Join-Path $root 'artifacts'
$dist = Join-Path $root 'dist'
$suffix = if ($R25Net10) { '-R25-net10' } else { '' }
if ($Configuration -eq 'Debug') { $suffix += '-debug' }
$zip = Join-Path $artifacts "$name-$version$suffix.zip"
Assert-CadBuildPath $root
foreach ($path in $objDir, $toolsDir, $dist) { Assert-CadBuildPath $path -Tree }
Assert-CadBuildPath $artifacts
Assert-CadBuildPath $zip
foreach ($f in Get-ChildItem -LiteralPath $toolsDir -Force) {
    if ($f.Name -in 'manifest.json','version.txt','使用说明.txt','build-id.txt') {
        throw "tools 中含有保留的生成物名称：$($f.Name)。请先移出此文件。"
    }
    if ($f.Name -notin $tools) { Write-Warning "不打包 tools 中的额外文件：$($f.Name)" }
}
foreach ($file in $tools) {
    if (-not [IO.File]::Exists((Join-Path $toolsDir $file))) { throw "tools 下缺少 $file" }
}

# 2. 每次只在本次生成的独立目录中构建和解包。
$id = [guid]::NewGuid().ToString('N')
$scratch = Join-Path $objDir "build-$id"
$stage = Join-Path $scratch 'package'
$backup = Join-Path $scratch 'previous'
$tmpZip = Join-Path $scratch 'package.zip'
$ascii = [Text.Encoding]::ASCII
$built = @()
$rows = @()
$guide = @()
$preserve = $false
if (Test-Path -LiteralPath $scratch) { throw "暂存目录冲突：$scratch" }
$null = [IO.Directory]::CreateDirectory($stage)
try {
    # 对 ProjectReference 的子项目分别映射自身目录，并排除其他档的中间产物。
    $map = Join-Path $scratch 'CadPathMap.targets'
    [IO.File]::WriteAllText($map, @'
<Project>
  <PropertyGroup>
    <!-- 保留各项目已声明的映射，尤其是链接进来的外部共享代码。 -->
    <PathMap Condition="'$(PathMap)' == ''">$(MSBuildProjectDirectory)=/_/src</PathMap>
    <DefaultItemExcludes>$(DefaultItemExcludes);**/obj/**;**/bin/**</DefaultItemExcludes>
  </PropertyGroup>
</Project>
'@
    )
    $inspect = New-CadInspector (Join-Path $scratch 'inspector') $sdk
    foreach ($t in $targets) {
        $tfm = (Get-AcadFamily $t.Major).Tfm
        if ($t.RuntimeMajor -eq 10) { $tfm = 'net10.0-windows' }
        $out = Join-Path $stage $t.Band
        Write-Host "== $($t.Release) $($t.Version) $tfm，引用 $($t.Dir)" -ForegroundColor Cyan
        Invoke-CadDotnet @(
            'build', $project, '-c', $Configuration, '--no-incremental', '-nologo', '-v:q',
            "-p:AcadDir=$($t.Dir)", "-p:AcadMajor=$($t.Major)", "-p:AcadTfm=$tfm",
            "-p:CustomAfterMicrosoftCommonTargets=$map",
            "-p:BaseIntermediateOutputPath=obj/R$($t.Major)/$tfm/", "-p:CadPluginOutput=$($out.Substring($root.Length + 1))"
        ) | Out-Host

        Assert-CadBuildPath $out -Tree
        $main = Join-Path $out "$name.dll"
        if (-not [IO.File]::Exists($main)) { throw "编译未输出 $name.dll" }
        foreach ($f in Get-ChildItem -LiteralPath $out -File -Recurse -Force) {
            if ($f.Extension -eq '.pdb') { Remove-Item -LiteralPath $f.FullName -Force }
            if ($f.Name -in 'acdbmgd.dll','accoremgd.dll','acmgd.dll','build-id.txt') {
                throw "输出包含不应分发的文件：$($f.Name)"
            }
        }
        $metadata = Invoke-CadDotnet @($inspect, $main) | ConvertFrom-Json
        if ('__PREFIX__INFO' -notin $metadata.commands) {
            throw "$($t.Band) 缺少诊断命令 __PREFIX__INFO。保留公开的无参命令方法，使用 CommandClass 时还要登记 __NAME__.Commands。"
        }
        if ($metadata.classes.Count -and ('__NAME__.Commands' -notin $metadata.classes -or '__NAME__.PluginApp' -notin $metadata.classes)) {
            throw "$($t.Band) 使用 CommandClass 时请同时登记 __NAME__.Commands 和 __NAME__.PluginApp。"
        }
        if (!$metadata.identity) {
            throw "$($t.Band) 缺少身份探针。请保留 PluginApp 中的 LispFunction CADPLUGIN___NAME___IDENTITY 和 public static string LoadedIdentity(ResultBuffer args)。"
        }
        $mvid = ([guid]$metadata.mvid).ToString('D')
        if ($mvid -eq [guid]::Empty) { throw "无法读取 $name.dll 的 MVID。" }
        $payload = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($file in Get-ChildItem -LiteralPath $out -File -Force -Recurse) {
            $rel = $file.FullName.Substring($stage.Length + 1)
            $null = Get-ManagedPath $stage $rel
            $payload.Add($rel, (Get-CadFileHash $file.FullName))
        }
        $contentId = Get-CadBandDigest $t.Band $payload
        [IO.File]::WriteAllText((Join-Path $out 'build-id.txt'), "$mvid`r`n$tfm`r`n$contentId`r`n", $ascii)

        $built += [pscustomobject]@{
            band = $t.Band
            release = $t.Release
            targetFramework = $tfm
            builtAgainst = "AutoCAD $($t.Year) / acdbmgd $($t.Version)"
            mvid = $mvid
            contentId = $contentId
        }
        $latest = $script:AcadReleaseYears.Keys | Where-Object { $_ -like "R$($t.Major).*" } |
            ForEach-Object { ConvertTo-AcadVersion $_ } | Sort-Object -Descending | Select-Object -First 1
        $rows += '("{0}" "{1}" "{2}" "{3}" {4} "{5}")' -f $t.Band, $t.Version.ToString(2), $tfm, $mvid, $latest.Minor, $contentId
        $range = [string]$t.Year
        $lastYear = $script:AcadReleaseYears["R$latest"]
        if ($lastYear -gt $t.Year) { $range += "–$lastYear" }
        if ($t.Major -eq 25 -and $R25Net10) {
            $range = if ($t.Year -eq 2025) { '2025.1.4+、2026.1.2+' } else { '2026.1.2+' }
            $range += '（仅更新后的宿主，请安装，不能拖入）'
        }
        $guide += @(
            "AutoCAD $range  /  $tfm"
            "  DLL 位置：$($t.Band)\$name.dll"
            "  命令：$($metadata.commands -join '、')"
        )
    }

    # 3. 引导只包含本次实际构建的档位。工具逐个列举，清单不包含自身。
    foreach ($file in $tools) {
        $src = Join-Path $toolsDir $file
        $dest = Join-Path $stage $file
        if ($file -eq $loader) {
            $text = [IO.File]::ReadAllText($src)
            if (-not $text.Contains('__BUILT_BANDS__') -or -not $text.Contains('__VERSION__') -or $text -match '[^\x00-\x7F]') {
                throw '引导模板缺少档位或版本占位符，或包含非 ASCII 字符。'
            }
            $text = $text.Replace('__VERSION__', $version).Replace('__BUILT_BANDS__', ($rows -join [Environment]::NewLine))
            [IO.File]::WriteAllText($dest, $text, $ascii)
        } else {
            [IO.File]::Copy($src, $dest)
        }
    }
    [IO.File]::WriteAllText((Join-Path $stage 'version.txt'), $version, $ascii)
    $readme = @(
        "$name $version"
        '以下范围按编译引用确定，各宿主的实测情况见发布说明。'
        ''
    ) + $guide + @(
        ''
        '将可信 ZIP 完整解压到新目录。保存工作并关闭相关 CAD，双击 Install.bat 安装或 Uninstall.bat 卸载。'
        $(if (!$R25Net10 -or @($targets).Count -gt 1) {
            "未安装时可临时试用（仅限支持拖入的版本）。双击 Verify.bat，通过后拖入 $loader，按提示从刚校验的目录选择 DLL。"
            '校验失败请停止加载。若策略阻止校验，请联系管理员。'
        })
        $(if (25 -in $targets.Major) { '同机混用不同更新的 AutoCAD 2025/2026 时，请统一安装 net8 通用包。' })
        '切换已加载的版本需要重启 CAD。排错时输入 __PREFIX__INFO。'
    )
    [IO.File]::WriteAllLines((Join-Path $stage '使用说明.txt'), $readme, [Text.UTF8Encoding]::new($true))
    $files = foreach ($file in Get-ChildItem -LiteralPath $stage -Recurse -File -Force) {
        [pscustomobject]@{
            path = $file.FullName.Substring($stage.Length + 1)
            sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        }
    }
    $manifest = [pscustomobject]@{ name = $name; version = $version; bands = $built; files = @($files) }
    $manifestPath = Join-Path $stage 'manifest.json'
    [IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($stage, $tmpZip)
    Assert-CadArchive $tmpZip (Join-Path $scratch 'check') $manifestPath $inspect

    # 4. 按字面路径替换。ZIP 替换失败时恢复上一次 dist。
    Assert-CadBuildPath $dist -Tree
    Assert-CadBuildPath $artifacts
    Assert-CadBuildPath $zip
    $null = [IO.Directory]::CreateDirectory($artifacts)
    if ([IO.Directory]::Exists($dist)) {
        foreach ($file in Get-ChildItem -LiteralPath $dist -File -Force -Recurse) {
            if (Test-FileLocked $file.FullName) { throw "dist 下文件不可替换：$($file.FullName)" }
        }
        [IO.Directory]::Move($dist, $backup)
    }
    $moved = $false
    try {
        [IO.Directory]::Move($stage, $dist)
        $moved = $true
        if ([IO.File]::Exists($zip)) { [IO.File]::Replace($tmpZip, $zip, (Join-Path $scratch 'previous.zip')) }
        else { [IO.File]::Move($tmpZip, $zip) }
    } catch {
        $preserve = $true
        if ($moved) { [IO.Directory]::Move($dist, $stage) }
        if ([IO.Directory]::Exists($backup)) { [IO.Directory]::Move($backup, $dist) }
        $preserve = $false
        throw
    }
} finally {
    if ($preserve) {
        Write-Warning "请从暂存目录检查和恢复原发布文件：$scratch"
    } else {
        # 仅删除本次创建的暂存目录。路径中可能有方括号，不能用通配符解析。
        Assert-CadBuildPath $objDir
        Assert-CadBuildPath $scratch -Tree
        if ((Resolve-Path -LiteralPath $scratch).ProviderPath -ne [IO.Path]::Combine($root, 'obj', "build-$id")) {
            throw "暂存目录身份异常：$scratch"
        }
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
Write-Host "已生成并校验 $zip" -ForegroundColor Green
Write-Host "ZIP SHA-256  $((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash)"
$guide | ForEach-Object { Write-Host $_ }

