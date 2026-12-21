# 版本与编译

## 分档（每个 R 主版本最多一个 DLL，实际最低版本见清单）

| 档 | AutoCAD | R 版本 | 插件目标框架 | 说明 |
|---|---|---|---|---|
| `2013-2014` | 2013、2014 | R19 | net472 | 宿主是 CLR 4；用户机器要装 .NET Framework 4.7.2+ |
| `2015-2016` | 2015、2016 | R20 | net472 | 同上 |
| `2017` | 2017 | R21 | net472 | |
| `2018` | 2018 | R22 | net472 | |
| `2019-2020` | 2019、2020 | R23 | net472 | |
| `2021-2024` | 2021～2024 | R24 | net472 | 宿主是 .NET Framework 4.8 |
| `2025-2026` | 2025、2026 | R25 | net8.0-windows / net10.0-windows | 见下 |
| `2027` | 2027 | R26 | net10.0-windows | 与 2025/2026 不二进制兼容，要单独编译 |

仅支持上表中的 Windows x64 目标。详细对应关系见 [Autodesk SDK 兼容表](https://help.autodesk.com/cloudhelp/2027/ENU/AutoCAD-Customization/files/GUID-A6C680F2-DE2E-418A-A182-E4884073338A.htm)。同一档目录名表示家族范围，实际覆盖还取决于最低引用、运行时和依赖。例如用 R24.3 编译的输出不能据目录名宣称支持 2021。

## 选引用和目标框架

优先用 `.\build.ps1 -AcadDir 'C:\Program Files\Autodesk\AutoCAD 2020'`，换成目标版本的实际引用目录。省略参数时只自动使用唯一的安装目录，发现多个目录就提示指定。需要多档分发时传入目录数组，例如 `.\build.ps1 -AcadDir 'D:\refs\2014','D:\refs\2020'`。选一个目录只限制编译引用，安装时仍会登记包覆盖的所有兼容产品。

自动探测与 `-AcadDir` 都检查 acdbmgd 和 accoremgd 的程序集标识、版本和配对关系。自动探测只接受已知 Release、产品语言键及匹配的安装目录。对指定的目录，缺文件、版本不配套或未知版本应先纠正，避免缺档发布。工程和引用路径中避免使用 `%27` 这类 MSBuild 会解码的转义序列，遇到这类路径会在构建前停止。选择满足目标要求的最早引用，按文件版本数值比较。构建后的引导、清单、使用说明和安装脚本使用相同的档位信息。

### R25 的两种交付方式

[AutoCAD 2025.1.4](https://help.autodesk.com/cloudhelp/2025/ENU/OARX-DevGuide-Managed/files/GUID-E4C5C858-787F-4D35-B7FC-1F2CBA3D4966.htm) 和 [2026.1.2](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-DevGuide-Managed/files/GUID-E4C5C858-787F-4D35-B7FC-1F2CBA3D4966.htm) 起转到 .NET 10。只比较 25.0 与 25.1 无法确定运行时，脚本还会读取引用程序集的 System.Runtime 版本。

- **默认通用包**　用更新前的 2025 引用编译 net8。混有更新版时优先筛选这组基线。只有更新后的 2025 或早期 2026 引用时缺少基线，应补齐引用后再编。[Autodesk 更新说明](https://blog.autodesk.io/autodesk-desktop-products-2025-2026-net-10-updates/)指出既有插件通常可继续使用。实际依赖、运行时行为仍要在 2025 和 2026 更新前后分别验证。
- **更新版专包**　只有明确只支持 .NET 10 宿主才用 `.\build.ps1 -R25Net10`，需要相应更新版引用。若只用 2026 的引用，最低版本仍为 2026。安装脚本核对目标运行时。引导无法仅凭 ACADVER 判断补丁，R25 专包不走拖入加载。专包 ZIP 的文件名带 `-R25-net10` 后缀，通用包保留原名。`dist` 仅保留最近一次构建。通用包和专包共用安装目录，同机存在未更新的宿主时优先共用通用包。
- **编译失败时**　CS1705 也可能来自其他程序集版本冲突。保留诊断，核对依赖和引用，不依据错误号自动升级框架。2027 独立编译 net10。

### 从 NuGet 取得早期 2025 引用

在独立空目录运行下面的命令，需要 .NET 8 或更新 SDK 和 nuget.org。示例锁定 [AutoCAD.NET 25.0.1](https://www.nuget.org/packages/AutoCAD.NET/25.0.1)，还原它依赖的 Core 和 Model。将两个 DLL 从对应的 lib 目录取到同一个空引用目录，各取一份。引用只用于编译，勿随插件分发。

```powershell
'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net8.0-windows</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="AutoCAD.NET" Version="[25.0.1]" /></ItemGroup></Project>' | Set-Content -Encoding UTF8 .\CadRefs.csproj
dotnet restore .\CadRefs.csproj --packages .\packages
Get-ChildItem .\packages\autocad.net.core,.\packages\autocad.net.model -Recurse -File |
    Where-Object Name -in 'accoremgd.dll','acdbmgd.dll' | Select-Object FullName
# 回到插件工程后，以实际的引用目录为准
.\build.ps1 -AcadDir 'D:\refs\acad-2025'
```

## 工程设置（模板已做好）

- AutoCAD 自己的程序集一律 `Private=false`，不随包拷贝。默认只引用 `accoremgd` 和 `acdbmgd`，命令也能在无界面的 accoreconsole 里运行；用到 PaletteSet、Ribbon 等界面 API 时再加 `acmgd`（`AdWindows`、`AcWindows` 同样处理）。
- 第三方 NuGet 包要随包拷贝：`CopyLocalLockFileAssemblies=true`；.NET 8/10 还要设 `EnableDynamicLoading`，并保留 `.deps.json`。真实教训：AutoCAD 2020 自带 Newtonsoft.Json 12，插件引用 13 却设成了不拷贝，结果 NETLOAD 毫无反应。
- 2025+ 要加 `<FrameworkReference Include="Microsoft.WindowsDesktop.App" />`，否则会有 WindowsBase、System.Drawing 等引用警告。
- 目标框架通过 `-p:AcadTfm=...` 传入，**不要直接传 `-p:TargetFramework`**：NuGet 还原时会丢掉这个全局属性，结果还原和编译用的是两个不同的框架。
- 每档用独立的 `obj\R<版本>\` 中间目录。仅主工程输出到打包目录，辅助工程在自己的目录构建。嵌套在主工程下的子工程用 `ProjectReference` 引用，模板从主工程的默认编译项、资源和 XAML 中排除含子 csproj 的目录树。若自行显式添加文件，需另查是否重复。
- 每次构建都在空的暂存目录里进行。`tools/**` 只复制白名单内的工具。构建、预检和安装使用相同的清单路径规则。避免短文件名歧义（如 `rules~1.json`）和 Unicode 规范化后重名的路径。ZIP 解压自验通过后才替换 `dist` 和发布包。
- 工程内保留项目根的 `PathMap`，链接外部源码时追加源码根映射，例如 `<PathMap>$(PathMap),D:\Shared=/_/shared</PathMap>`。按实际位置替换示例目录。各工程已有的映射会保留，未设置时默认映射项目根。`CallerFilePath` 可能把绝对路径写进 DLL。发布会检查最终 PE 的调试路径、嵌入式 PDB 文档名和托管用户字符串中的 Windows 源码绝对路径（.cs、.vb、.fs）。业务常量、资源及日志仍需人工检查。
- 业务命令写在 `#if DEBUG` 外。默认 Release 不包含 HELLO 和 CIRCLE。调试示例时加 `-Configuration Debug`，ZIP 名带 `-debug`。`使用说明.txt` 列出编译得到的公开无参 void 命令。各档都要保留 INFO 和可调用的 `LispFunction` 身份探针。若显式使用 `CommandClass`，同时登记 `Commands`、`PluginApp` 和业务命令类。
- `build-id.txt` 三行依次为主 DLL 的 MVID、目标框架和档位内容标识。第三行由该档主 DLL、依赖及业务资源的相对路径和 SHA-256 计算，排除标记文件本身。调整资源、签名或依赖后重新构建整包。公开分发时另行提供脚本输出的 ZIP SHA-256。
- 老式（非 SDK 风格）的 csproj，每个 `.cs` 都要写 `<Compile Include>`，漏写了编译照样成功，功能静默不存在。带 WPF XAML 的老式工程要用 Visual Studio 的 MSBuild 编译。

## 常见编译差异

- 同时用 WinForms/WPF 和 AutoCAD 时，`Application` 会重名，给 AutoCAD 的起个别名：`using CoreApp = Autodesk.AutoCAD.ApplicationServices.Core.Application;`。
- `Exception` 会和 `Autodesk.AutoCAD.Runtime.Exception` 重名，写 `System.Exception`。
- 举例：2020 的 SDK 没有 `LayerTableRecord.IsCurrentLayer`，改用 `ltr.ObjectId == db.Clayer`；`Autodesk.AutoCAD.Windows.ColorDialog` 不实现 `IDisposable`。
- 同一份代码要按档区分时，在 csproj 里按 `AcadMajor` 定义编译常量，代码里用 `#if`。

## 编译环境

- .NET SDK：只编 net472 和 net8 时，8 或更新即可；要编 net10（2025/2026 更新后的版本、2027），需要 SDK 10。
- 第一次编译 net472 要能访问 nuget.org（下载引用程序集包）。
- 不要直接从 `dist` 或 `bin` 加载 DLL 来测试，否则文件会被锁住，下次编译失败。在隔离测试环境使用完整解压副本。
