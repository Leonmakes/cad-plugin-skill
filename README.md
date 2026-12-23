# cad-plugin

简体中文 | [English](README.en.md)

**用中文说出你想要的 CAD 功能，让 AI 帮你写成能用的 AutoCAD 插件。**

比如你对 AI 说：

> 选一批文字，把里面的“一层”换成“1F”。天正文字先别改，最后告诉我跳过了多少个。

它会写出一个 `.lsp` 文件，并告诉你怎么用：

> 把 `ReplaceText.lsp` 拖进绘图区，输入 `RTEXT`，框选文字后回车。只改普通文字，跳过天正对象并报告数量。不满意按一次 U 撤销。

（以上是示意，实际文件名和命令由 AI 按你的需求生成。）

[**下载 cad-plugin.zip**](https://github.com/Leonmakes/cad-plugin-skill/releases/latest/download/cad-plugin.zip)

## 这是什么

这是一个 **Skill**：一套写给 AI 助手看的 CAD 插件开发手册，附带工程模板和脚本。装上以后，AI 写 CAD 插件时会照着它做。

它**不是 CAD 插件**，不能直接拖进 AutoCAD。插件是装好它之后，AI 按你的需求做出来的。

**你说需求 → AI 查手册、写代码、打包 → 你在 CAD 里加载 → 输入命令使用**

直接让 AI 写 CAD 代码，常见的麻烦是：中文变乱码、一次操作要按很多次 U、只想改一个块却把同名块全改了、碰到天正对象就出错。这个 Skill 把这些问题的处理方法写了进去，来自一个真实 AutoCAD 插件项目的踩坑记录。

## 适合谁

- 经常重复同一种操作、想做个小工具的设计师，**不需要会编程**。
- 在天正里画图、担心插件弄坏天正对象的人。
- 已经在写 AutoLISP 或 C# 插件，想要现成模板和避坑资料的开发者。

需要 Windows x64 和完整版 AutoCAD。Mac 版和 AutoCAD LT 不在适用范围内。

## 三步开始

**1. 准备一个 AI 助手**

用你已有的就行，要能在你电脑上读写文件、运行命令。它用的是开放的 [Agent Skills](https://agentskills.io) 格式，不绑定某一家。

**2. 放入 Skill**

下载并解压 `cad-plugin.zip`，把里面的 `cad-plugin` 文件夹放到助手对应的目录：

| 厂商 | 助手 | 放到哪里 |
|---|---|---|
| OpenAI | [Codex](https://developers.openai.com/codex/skills) | `%USERPROFILE%\.agents\skills\` |
| Google | [Gemini CLI](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/skills.md)、[Antigravity](https://antigravity.google/docs/skills) | 同上 |
| xAI | [Grok Build](https://docs.grok.com/build/features/skills-plugins-marketplaces) | 同上 |
| DeepSeek | [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness/blob/HEAD/docs/subsystems/skills.md) | 同上 |
| 阿里 · 通义千问 | [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/skills.md) | 同上 |
| 月之暗面 · Kimi | [Kimi Code](https://moonshotai.github.io/kimi-code/en/customization/skills) | 同上 |
| Mistral AI | [Mistral Vibe](https://docs.mistral.ai/vibe/code/cli/skills) | 同上 |
| GitHub | [Copilot](https://docs.github.com/en/copilot/concepts/agents/about-agent-skills) | 同上 |
| Cursor | [Cursor](https://cursor.com/docs/skills) | 同上 |
| 开源 | [OpenCode](https://opencode.ai/docs/skills/) | 同上 |
| Anthropic | [Claude Code](https://code.claude.com/docs/en/skills) | `%USERPROFILE%\.claude\skills\` |
| 智谱 · GLM | [ZCode](https://zcode.z.ai/en/docs/skill) | `%USERPROFILE%\.zcode\skills\` |
| 字节跳动 | [TRAE](https://docs.trae.ai/ide/skills) | `%USERPROFILE%\.trae\skills\` |

把路径粘贴到文件资源管理器的地址栏就能打开；提示找不到时，先新建这个文件夹。放好后应该能看到 `skills\cad-plugin\SKILL.md`。

目录按各家官方文档整理（2026 年 12 月），没有逐个实测。助手没认出来时，以它的官方文档为准。

**3. 新开一个对话，说需求**

说清三件事，AI 就少猜一些：**选什么、改成什么、哪些不能动**。能告诉它 CAD 版本、是否用天正更好。

## 可以这样说

> 选中的设备块，按从左到右的顺序把编号改成 A01、A02、A03。其他同名块不要动。

> 统计框选范围内每种图块的数量，在命令行里列出来，不改图。

> 把选中的对象按类型分到不同图层：文字放“文字”层，标注放“标注”层。锁定图层上的跳过。

> 我有一个 LISP 文件，在 2020 里中文提示是乱码，帮我修好。

> 我的 DLL 用 NETLOAD 加载后，输入命令提示未知命令，帮我查原因。

## 你会拿到什么

| | 简单功能 | 复杂功能 |
|---|---|---|
| 例子 | 替换文字、改图层、编号、画几何图形 | 带界面、读写 Excel、处理大图 |
| 交付 | 一个 `.lsp` 文件 | C# 插件的 ZIP 包 |
| 怎么用 | 拖进绘图区，输入命令 | 解压、关闭 CAD、双击 `Install.bat`，再打开 CAD |
| 生效范围 | 通常是当前图纸，换图要重新拖入 | 每次启动 CAD 自动加载 |
| 额外准备 | 无 | 编译的电脑要装 [.NET SDK](https://dotnet.microsoft.com/download)，并有目标版本的 AutoCAD 或其引用文件 |

用哪一种由 AI 判断，你不用选。

## 第一次使用，请先在图纸副本上试

AI 写的代码可能出错。先复制一份图，加载后跑一遍，确认：

- 该改的改了，不该改的没动；
- 按一次 U 能恢复原样；
- 中途按 Esc，图里不留多余的东西。

没问题再用到正式图纸上。

## 和天正的关系

天正是运行在 AutoCAD 里的软件，所以同一个插件通常也能在天正里加载。但天正的墙、门窗、文字是它自己的对象，和普通 CAD 对象不一样，贸然改写可能让 CAD 崩溃。

因此这里的默认做法是：**跳过天正对象，并告诉你跳过了多少个**。需要改的，用天正自己的命令改。直接打开的 CAD 和从天正打开的 CAD，两边都要试一遍。

## 支持的版本

模板有 AutoCAD 2013–2027 的版本规则，会按你的目标版本选择编译方式。

| 内容 | 状态 |
|---|---|
| C# 模板按八个版本档编译（2013–2027） | 已通过；其中 2013 没有用它自己的引用单独编译 |
| 安装、升级、卸载脚本 | 已在隔离的测试注册表中通过 |
| 在各版本 AutoCAD 里实际运行 | **没有全部实测** |
| 天正环境、Civil 3D 等派生产品 | **没有完成实测** |

编译通过不等于运行正常。如果你在某个版本上试过，欢迎到 [Issues](https://github.com/Leonmakes/cad-plugin-skill/issues) 说明版本和结果。

## 常见问题

**我用的助手不在表里，怎么办？**
先看它的文档是否支持 Agent Skills 或 `SKILL.md`。不支持也能用：把 `cad-plugin` 文件夹放进你的项目，让 AI “先读 `cad-plugin/SKILL.md`，再按里面的流程做”。

**用哪个模型好？**
没有做过对比测试，不好推荐。Skill 只提供流程和资料，写得好不好还要看模型，所以每次都要在图纸副本上试。

**网页版 AI 能用吗？**
可以让它写 `.lsp`。编译 C# 插件要在装有 .NET SDK 的 Windows 电脑上进行，用能操作本机的助手更合适。

**加载时弹出安全提示怎么办？**
确认文件是自己生成的或来源可信，再选择加载。如果被公司策略直接阻止，请联系管理员，不要为此关闭 CAD 的安全设置。

**改了插件却没变化？**
C# 插件加载后会一直留在 CAD 里。先关闭所有 CAD，重新安装，再打开。

**怎么反馈问题？**
在 [Issues](https://github.com/Leonmakes/cad-plugin-skill/issues) 写明 CAD 版本、是否从天正启动、你说的需求和实际结果。请不要上传公司图纸或带有个人信息的日志。

## 给开发者

```text
cad-plugin/
├─ SKILL.md        AI 的入口，决定走哪条路线
├─ references/     按需查阅的开发资料
├─ scripts/        探测本机 CAD、生成插件工程、控制台测试
└─ templates/      AutoLISP 与 C# 模板
tests/             发布、部署和启动脚本的回归测试
```

| 想查什么 | 看这里 |
|---|---|
| 加载方式、安装包、自动加载 | [01 加载与分发](cad-plugin/references/01-loading-and-distribution.md) |
| 版本对应、目标框架、编译 | [02 版本与编译](cad-plugin/references/02-versions-and-build.md) |
| 事务、撤销、异常、性能 | [03 API 坑](cad-plugin/references/03-api-pitfalls.md) |
| 天正对象和双环境验收 | [04 天正](cad-plugin/references/04-tianzheng.md) |
| 加载失败、卡死、闪退 | [05 排错](cad-plugin/references/05-troubleshooting.md) |
| 隔离测试和验收 | [06 测试](cad-plugin/references/06-testing.md) |
| 中文编码和 LISP 写法 | [07 AutoLISP](cad-plugin/references/07-lisp.md) |
| 文字、块属性、BEDIT、REFEDIT | [08 编辑兼容性](cad-plugin/references/08-editing-compatibility.md) |
| 选择、坐标、拖动预览、视口 | [09 功能开发](cad-plugin/references/09-feature-development.md) |

不用 AI，也可以直接用模板。以 AutoCAD 2020 为例，在仓库根目录运行：

```powershell
.\cad-plugin\scripts\Find-AutoCAD.ps1
.\cad-plugin\scripts\New-CadPlugin.ps1 -Name MyTools -Prefix MT -OutDir .
Set-Location -LiteralPath .\MyTools
# 在 src\Commands.cs 的 Debug 示例区外添加业务命令
.\build.ps1 -AcadDir 'C:\Program Files\Autodesk\AutoCAD 2020'
```

空白模板只带诊断命令 `MTINFO`。想试统计和画圆示例，构建时加 `-Configuration Debug`。生成 LISP 工程用 `-Kind lisp`。

改动模板或脚本后，运行回归测试。它们不启动 CAD，部署测试只写自建的 HKCU 测试树：

```powershell
$acad = 'C:\Program Files\Autodesk\AutoCAD 2020'
.\tests\Test-Release.ps1 -AcadDir $acad
.\tests\Test-Deployment.ps1 -AcadDir $acad
.\tests\Test-Launchers.ps1
```

## 许可

[MIT](LICENSE)，可以自由使用、修改和分发。

本项目与 Autodesk、天正公司没有关联。AutoCAD 是 Autodesk 的商标，天正是其权利人的商标。
