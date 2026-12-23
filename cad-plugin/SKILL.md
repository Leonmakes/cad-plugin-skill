---
name: cad-plugin
description: 为 Windows 版 AutoCAD 或基于 AutoCAD 的天正开发、修改命令或插件，排查文字编辑、块编辑（BEDIT、REFEDIT）等兼容性问题，或编译、打包、排查加载问题时使用。根据中文需求交付 AutoLISP 文件或 C# 插件包。
---

# CAD 插件开发

先弄清选什么、做什么、如何撤销。由助手选择实现方式，只追问影响结果的条件。涉及批量删除、跨图修改或天正写回时，先确认范围和失败策略。

## 1. 只走适用的一条路线

修已有插件时先复现问题，沿用原工程，跳过生成步骤。写功能前只查相关章节，选一个能暴露错误的例子验收。

- [08 编辑兼容性](references/08-editing-compatibility.md) 适用于文字、块属性、BEDIT、REFEDIT，以及可能干扰原生编辑的面板、快捷键和自动联动。改块前分清单个实例与共享定义。
- [09 功能开发](references/09-feature-development.md) 按需查选择与识别、几何与坐标、鼠标与拖动预览、图层与布局视口、注释比例、大图性能与稳定性。

**优先用 AutoLISP** 处理简单文字替换、分图层、属性修改和几何操作。需要复杂界面、编辑状态跟踪、外部依赖或大图性能优化时选 C#。涉及天正先读 [04 天正](references/04-tianzheng.md)，默认跳过不支持的实体和未知代理，分别计数。自定义实体和天正内部写回应先核实厂商接口。

### AutoLISP

1. 读 [07 LISP 要点](references/07-lisp.md)。只确认目标引擎和中文编码，无需 .NET SDK。
2. 运行 `.\scripts\New-CadPlugin.ps1 -Name QuickText -Prefix QT -Kind lisp -OutDir .`，用业务命令替换示例和加载提示。默认采用本机 Windows 代码页。为其他电脑交付时，旧引擎按目标代码页加 `-CodePage 936` 等参数，2021+ 且 LISPSYS 为 1 或 2 时用 `-LispEncoding utf8`。
3. 改完再核对编码。知道 CAD 版本时交付单个 LSP。不知道时交付两份编码，各写明适用版本。说明拖入绘图区后输入哪个命令。通常只在当前图纸生效，确需每张图都用时再介绍 APPLOAD 启动组。

### C# 插件

1. 运行 `.\scripts\Find-AutoCAD.ps1` 只读探测环境。用目标电脑的版本和启动方式做决定，多个版本无法判断时再问。
2. 运行 `.\scripts\New-CadPlugin.ps1 -Name LayerTools -Prefix LT -OutDir .`。名称以字母开头，前缀用 2～5 个英文字母，避免撞名。读 [03 API 注意事项](references/03-api-pitfalls.md)，在 `#if DEBUG` 外实现业务命令，保留 INFO 和身份探针。
3. 在新工程中用 `.\build.ps1 -AcadDir '目标引用目录'` 构建。默认只做用户需要的版本。多版本分发或涉及 2025/2026 的更新差异时，按 [02 版本与编译](references/02-versions-and-build.md) 选引用。
4. 核对最终 ZIP 中有业务命令、所需依赖和资源。按 [01 加载与分发](references/01-loading-and-distribution.md) 为用户选一种用法。日常使用让用户保存工作、退出相关 CAD 后双击 `Install.bat`。未安装时可先运行 `Verify.bat`，通过后拖入引导，从刚校验的目录选择提示的 DLL。R25 的 net10 专包只支持安装。公开分发时另附 ZIP 的 SHA-256。

## 2. 保护图纸

- 先决定整批回滚还是允许部分成功。Esc 停止后续写入，回滚未提交操作，报告实际成功、失败和跳过数。区分 OK、Keyword、None 和 Cancel。
- 一次 U 应撤销整次写入。只读命令以只读方式打开对象，C# 加 `CommandFlags.NoUndoMarker`。确认目标文档，按上下文加锁，正确转换 UCS、WCS、OCS 和法线。
- 优先用 API。`SendStringToExecute` 异步排队，超时后先核对实际状态。仅对重复执行也安全的操作重发。大图避免重复全图扫描。

## 3. 验收与交付

**不连接用户正在使用的 CAD，不修改原图，不写真实 AutoCAD 注册表做测试。** 只用专用测试进程和副本。按 [06 测试](references/06-testing.md) 验证本次命令的结果、取消、撤销和中文提示。只在改动部署工具时跑安装回归，安装和卸载都传临时 `-InstallDir` 和成对私有 `-RegistryRoot`、`-MachineRoot`。

先给文件、加载步骤和命令，再说明作用范围、撤销及已测环境。分清编译、控制台、窗口版和天正验证。未实测的如实标明。加载失败见 [05 排错](references/05-troubleshooting.md)，不要降低安全设置。
