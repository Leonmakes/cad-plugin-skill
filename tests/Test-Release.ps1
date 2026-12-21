<#
.SYNOPSIS
  用真实编译结果验证工具隔离、命令列表、依赖调试路径和加载探针。
  仅使用临时工程，不启动 CAD 或写注册表。
#>
param([Parameter(Mandatory)][string]$AcadDir, [switch]$R25Net10)
$ErrorActionPreference = 'Stop'
$skill = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..\cad-plugin')).FullName
. "$skill\templates\dotnet\tools\acad-common.ps1"
$ref = Get-AcadRefInfo $AcadDir
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$work = Join-Path $temp ('CadRelease-' + [guid]::NewGuid().ToString('N'))
$project = "$work\ReleaseTest"
$package = "$work\package"
function Assert-Release($Condition, [string]$Message) {
    if (!$Condition) { throw $Message }
}

if (Test-Path -LiteralPath $work) { throw '测试目录已存在' }
$null = New-Item -ItemType Directory -Path $work
try {
    & "$skill\scripts\New-CadPlugin.ps1" -Name ReleaseTest -Prefix RX -OutDir $work
    $null = [IO.Directory]::CreateDirectory("$work\local")
    [IO.File]::WriteAllText("$work\local\LocalLib.csproj",
        '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>netstandard2.0</TargetFramework></PropertyGroup></Project>')
    [IO.File]::WriteAllText("$work\local\Example.cs", 'public class Example {}')
    # 嵌套的引用必须独立编译，第二次构建还会留下该子工程的 obj 目录。
    $child = "$project\src\Components"
    $null = [IO.Directory]::CreateDirectory($child)
    [IO.File]::Copy("$work\local\LocalLib.csproj","$child\Components.csproj")
    [IO.File]::WriteAllText("$child\Component.cs",'public class NestedComponentOnly {}')
    # 只参与构建的工具与样本不得进入插件 ZIP。
    $tool = "$project\src\DesignCheck"
    $null = [IO.Directory]::CreateDirectory($tool)
    [IO.File]::WriteAllText("$tool\DesignCheck.csproj",'<Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup><TargetFramework>$(AcadTfm)</TargetFramework><OutputType>Exe</OutputType></PropertyGroup>
      <ItemGroup><None Update="internal-test.txt" CopyToOutputDirectory="Always" /></ItemGroup></Project>')
    [IO.File]::WriteAllText("$tool\Program.cs",'class DesignCheck { static void Main() {} }')
    [IO.File]::WriteAllText("$tool\internal-test.txt",'build only')
    # 外部链接文件通过 CallerFilePath 写入用户字符串，自定义映射不可丢失。
    $shared = "$work\shared"
    $null = [IO.Directory]::CreateDirectory($shared)
    [IO.File]::WriteAllText("$shared\Caller.cs",'using System.Runtime.CompilerServices;
public static class LogSite {
    public static string Here() => File();
    static string File([CallerFilePath] string path = "") => path;
}')
    $proj = "$project\ReleaseTest.csproj"
    $map = ',' + [Security.SecurityElement]::Escape($shared) + '=/_/shared'
    $text = [IO.File]::ReadAllText($proj).Replace('</PathMap>', $map + '</PathMap>').Replace('</Project>',
        '<ItemGroup>
           <None Update="rules~v1.json" CopyToOutputDirectory="Always" />
           <ProjectReference Include="..\local\LocalLib.csproj" />
           <ProjectReference Include="src\DesignCheck\DesignCheck.csproj" ReferenceOutputAssembly="false" Private="false" />
           <ProjectReference Include="src\Components\Components.csproj" />
           <Compile Include="..\shared\Caller.cs" Link="Shared\Caller.cs" />
         </ItemGroup></Project>')
    [IO.File]::WriteAllText($proj,$text)
    # 若默认编译或嵌入资源仍包含 tools，编译会直接失败。
    [IO.File]::WriteAllText("$project\tools\Scratch.cs",'#error tools must not be compiled')
    [IO.File]::WriteAllText("$project\tools\Draft.resx",'invalid resource')
    $usings = "using Autodesk.AutoCAD.Runtime;" + [Environment]::NewLine
    $types = 'internal class Hidden { [CommandMethod("NOTEXPORTED")] public void H(){} }
public class Visible {
    [CommandMethod("RXGROUP", "REALONE", CommandFlags.Modal)] public static void Demo(){}
    [CommandMethod("NOTPUBLIC")] private void Hidden(){}
    [CommandMethod("BADARG")] public void Wrong(int n){}
}'
    [IO.File]::WriteAllText("$project\src\More.cs",$usings + $types)
    # 只改随包业务资源，保留编译输入和版本。
    $rules = "$project\rules~v1.json"
    [IO.File]::WriteAllText($rules,'{"size":10}')
    & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $first = "$work\first"
    $initial = (Get-ChildItem -LiteralPath "$project\artifacts" -File -Filter '*.zip').FullName
    [IO.Compression.ZipFile]::ExtractToDirectory($initial,$first)
    & "$first\Verify.ps1"
    [IO.File]::WriteAllText($rules,'{"size":20}')
    & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10
    $zip = @(Get-ChildItem -LiteralPath "$project\artifacts" -File -Filter '*.zip')
    Assert-Release ($zip.Count -eq 1) '发布包数量不符'
    [IO.Compression.ZipFile]::ExtractToDirectory($zip[0].FullName,$package)
    & "$package\Verify.ps1"
    $guide = [IO.File]::ReadAllText("$package\使用说明.txt")
    Assert-Release ($guide -match 'REALONE' -and $guide -match 'RXINFO' -and
        $guide -notmatch 'RXHELLO|RXCIRCLE|RXGROUP|NOTEXPORTED|NOTPUBLIC|BADARG') '命令发现范围有误'
    $folder = "$package\$($ref.Band)"
    Assert-Release (!(Get-ChildItem -LiteralPath $package -File -Recurse |
        Where-Object { $_.Name -like 'DesignCheck*' -or $_.Name -eq 'internal-test.txt' })) '私有构建工具或样本进入 ZIP'
    $dll = "$folder\ReleaseTest.dll"
    foreach ($file in $dll,"$folder\LocalLib.dll","$folder\Components.dll") {
        $raw = [IO.File]::ReadAllBytes($file)
        $utf8 = [Text.Encoding]::UTF8.GetString($raw)
        # 元数据中的 UTF-16 字符串可能起始于奇数偏移。
        $utf16 = ([Text.Encoding]::Unicode.GetString($raw) +
            [Text.Encoding]::Unicode.GetString($raw,1,$raw.Length-1)).Replace('\','/')
        Assert-Release (!($utf8+$utf16).Replace('\','/').Contains($work.Replace('\','/'))) 'DLL 含临时目录路径'
        if ($file -eq $dll) {
            Assert-Release (!$utf8.Contains('NestedComponentOnly')) '主 DLL 重复编入了子工程源文件'
            Assert-Release ($utf16.Contains('/_/shared/Caller.cs')) '自定义共享源码映射未生效'
        }
    }
    $loader = [IO.File]::ReadAllText("$package\DragIntoCAD-ReleaseTest.lsp")
    $row = [regex]::Match($loader,'\("([^"]+)" "[^"]+" "([^"]+)" "([0-9a-f-]+)" \d+ "([0-9a-f]{64})"\)')
    Assert-Release $row.Success '无法读取引导的档位信息'
    $g = $row.Groups
    $id = [IO.File]::ReadAllLines("$folder\build-id.txt")
    Assert-Release ($g[1].Value -eq $ref.Band -and $g[2].Value -eq $id[1] -and
        $g[3].Value -eq $id[0] -and $g[4].Value -ceq $id[2]) '引导与档位标识不符'
    $firstFolder = "$first\$($ref.Band)"
    $oldId = [IO.File]::ReadAllLines("$firstFolder\build-id.txt")
    $oldLoader = [IO.File]::ReadAllText("$first\DragIntoCAD-ReleaseTest.lsp")
    Assert-Release ((Get-FileHash -LiteralPath "$firstFolder\ReleaseTest.dll").Hash -eq
        (Get-FileHash -LiteralPath $dll).Hash -and $oldId[0] -eq $id[0] -and
        [IO.File]::ReadAllText("$first\version.txt") -eq [IO.File]::ReadAllText("$package\version.txt")) '资源变化干扰了 DLL 或版本对照'
    Assert-Release ($oldId[2] -cne $id[2] -and $oldLoader.Contains($oldId[2]) -and
        !$loader.Contains($oldId[2]) -and [IO.File]::ReadAllText("$folder\rules~v1.json") -eq '{"size":20}') '引导未区分两份资源'
    # 单个文件和它的哈希一起更新，但档位标识仍是旧值，预检须识别不一致。
    $entry = "$firstFolder\rules~v1.json"
    $json = "$first\manifest.json"
    $manifest = [IO.File]::ReadAllText($json) | ConvertFrom-Json
    $item = $manifest.files | Where-Object { $_.path -eq "$($ref.Band)\rules~v1.json" }
    [IO.File]::Copy($rules,$entry,$true)
    $item.sha256 = (Get-FileHash -LiteralPath $entry).Hash
    [IO.File]::WriteAllText($json,($manifest | ConvertTo-Json -Depth 6))
    $failure = ''
    try { & "$first\Verify.ps1" } catch { $failure = $_.Exception.Message }
    Assert-Release ($failure -match '档位内容标识') '预检未复核档位内容标识'
    # DLL 出现单字节变化也要被整包校验拦截。
    $bytes = [IO.File]::ReadAllBytes($dll)
    $bytes[0] = $bytes[0] -bxor 1
    [IO.File]::WriteAllBytes($dll,$bytes)
    $failure = ''
    try { & "$package\Verify.ps1" } catch { $failure = $_.Exception.Message }
    Assert-Release ($failure -match 'ReleaseTest\.dll') '未拦截 DLL 内容变化'

    # 拒绝短文件名歧义、缺失源码映射和缺失 INFO，保留原 ZIP。
    $previous = (Get-FileHash -LiteralPath $zip[0].FullName).Hash
    [IO.File]::WriteAllText($proj,$text.Replace('rules~v1.json','rules~1.json'))
    [IO.File]::Copy($rules,"$project\rules~1.json")
    $failure = ''
    try { & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10 }
    catch { $failure = $_.Exception.Message }
    finally { [IO.File]::WriteAllText($proj,$text) }
    Assert-Release ($failure -match '清单路径无效' -and $failure.Contains('rules~1.json')) '未在构建阶段拦截短文件名歧义'
    Assert-Release ($previous -eq (Get-FileHash -LiteralPath $zip[0].FullName).Hash) '路径检查失败时覆盖了原 ZIP'

    [IO.File]::WriteAllText($proj,$text.Replace($map,''))
    $failure = ''
    try { & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10 *> "$work\source-path.log" }
    catch { $failure = $_.Exception.Message }
    finally { [IO.File]::WriteAllText($proj,$text) }
    Assert-Release ($failure -and [IO.File]::ReadAllText("$work\source-path.log").Contains('Unmapped source path')) '未拦截共享源码绝对路径'
    Assert-Release ($previous -eq (Get-FileHash -LiteralPath $zip[0].FullName).Hash) '失败时覆盖了原 ZIP'

    # 缺少探针或显式登记遗漏任一模板类时，保留原 ZIP。
    function Assert-Rejected([string]$Reason) {
        $failure = ''
        try { & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10 }
        catch { $failure = $_.Exception.Message }
        Assert-Release ($failure -match $Reason) "未阻止缺少 $Reason 的发布。$failure"
        Assert-Release ($previous -eq (Get-FileHash -LiteralPath $zip[0].FullName).Hash) '失败时覆盖了原 ZIP'
    }
    $appFile = "$project\src\PluginApp.cs"
    $entry = [IO.File]::ReadAllText($appFile)
    [IO.File]::WriteAllText($appFile,$entry.Replace('[LispFunction("CADPLUGIN_ReleaseTest_IDENTITY")]',''))
    Assert-Rejected 'LispFunction'
    [IO.File]::WriteAllText($appFile,$entry)
    $classes = $usings + '[assembly:CommandClass(typeof(Visible))]'
    [IO.File]::WriteAllText("$project\src\More.cs",$classes + $types)
    Assert-Rejected 'RXINFO'
    $classes += '[assembly:CommandClass(typeof(ReleaseTest.Commands))]'
    [IO.File]::WriteAllText("$project\src\More.cs",$classes + $types)
    Assert-Rejected 'PluginApp'
    $classes += '[assembly:CommandClass(typeof(ReleaseTest.PluginApp))]'
    [IO.File]::WriteAllText("$project\src\More.cs",$classes + $types)
    & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10
    $guide = [IO.File]::ReadAllText("$project\dist\使用说明.txt")
    Assert-Release ($guide -match 'REALONE' -and $guide -match '命令：[^\r\n]*RXINFO' -and
        $guide -notmatch 'NOTPUBLIC|BADARG') 'CommandClass 未保留诊断命令或错误收录了无效方法'
    Write-Host 'PASS 源码与资源隔离、连续构建、子工程、共享源码映射、命令发现、资源名、档位内容标识、身份探针及整包预检'
} finally {
    $actual = (Resolve-Path -LiteralPath $work).ProviderPath
    if ($actual -ne $work -or [IO.Path]::GetDirectoryName($actual) -ne $temp -or
        [IO.Path]::GetFileName($actual) -notmatch '^CadRelease-[a-f0-9]{32}$' -or
        ((Get-Item -LiteralPath $actual -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-ChildItem -LiteralPath $actual -Recurse -Force -Attributes ReparsePoint)) { throw '测试目录异常，请检查' }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
