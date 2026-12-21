# cad-plugin · 用中文描述 AutoCAD 插件需求

给 AI 编程助手使用的 Skill。设计师说清楚选什么、改什么、如何撤销，助手生成插件并说明用法。适用于 Windows x64 上的 AutoCAD 完整版，包括通过天正启动的会话。

## 开始使用

把 `cad-plugin` 文件夹放进助手的 Skills 目录，例如 Claude Code 使用 `%USERPROFILE%\.claude\skills\cad-plugin\`。然后直接说需求。

> 选一批文字，把里面的“一层”换成“1F”。天正文字先别改，最后告诉我跳过了多少个。

示例交付说明

> 将 `ReplaceText.lsp` 拖进绘图区，输入 `RTEXT`，框选要修改的文字后回车。只改选中的普通文字，跳过天正对象并报告数量。按一次 U 撤销本次替换。

这是用法示例。助手根据实际需求生成文件和命令，并说明在哪些环境做过验证。

- 简单工具优先使用 AutoLISP，不需要 .NET SDK。
- 需要界面、外部依赖或复杂计算时，助手会为指定的 CAD 版本生成 C# 插件包，按试用或长期使用给出加载步骤。编译需要 [.NET SDK](https://dotnet.microsoft.com/download) 和目标 AutoCAD 引用。
- 多人使用不同版本时再打多档包。模板有 2013–2027 的版本规则，实际支持范围取决于引用、业务代码和宿主验证。

## 直接使用模板

在仓库根目录运行 PowerShell。示例以 AutoCAD 2020 为目标，按实际情况替换目录。已有同名工程时生成器会停止。

```powershell
.\cad-plugin\scripts\Find-AutoCAD.ps1
.\cad-plugin\scripts\New-CadPlugin.ps1 -Name MyTools -Prefix MT -OutDir .
Set-Location -LiteralPath .\MyTools
# 在 src\Commands.cs 的 Debug 示例区外添加业务命令
.\build.ps1 -AcadDir 'C:\Program Files\Autodesk\AutoCAD 2020'
```

空白模板默认只含诊断命令 `MTINFO`。要试用统计和画圆示例，构建时加 `-Configuration Debug`。分发前重新构建 Release，并确认使用说明中列出了业务命令。详见[版本与编译](cad-plugin/references/02-versions-and-build.md)和[加载与分发](cad-plugin/references/01-loading-and-distribution.md)。

## 维护与验证

[SKILL.md](cad-plugin/SKILL.md) 是助手入口。`references` 按场景查阅，`scripts` 探测环境并生成工程，`templates` 提供 LISP 和 C# 示例。

改动工具后，在仓库根目录运行以下回归。前两项使用隔离的临时工程，部署只写自建的 HKCU 测试树。批处理测试用替身模拟安装和卸载。

```powershell
$acad = 'C:\Program Files\Autodesk\AutoCAD 2020'
.\tests\Test-Release.ps1 -AcadDir $acad
.\tests\Test-Deployment.ps1 -AcadDir $acad
.\tests\Test-Launchers.ps1
```

这些脚本不启动 CAD。实际加载、跨图、撤销、天正和派生产品仍须按[测试清单](cad-plugin/references/06-testing.md)在隔离宿主中验收。

## 许可

MIT
