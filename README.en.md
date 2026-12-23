# cad-plugin

[简体中文](README.md) | English

**Describe the CAD feature you want, and let your AI assistant build it as a working AutoCAD plugin.**

For example, you tell the AI:

> Select a batch of text and replace "Level 1" with "L1". Leave Tianzheng text alone, and tell me how many objects were skipped.

It writes a `.lsp` file and explains how to use it:

> Drag `ReplaceText.lsp` into the drawing area, type `RTEXT`, select the text and press Enter. Only regular text is changed; Tianzheng objects are skipped and counted. Press U once to undo.

(This is an illustration. The actual file and command names depend on your request.)

[**Download cad-plugin.zip**](https://github.com/Leonmakes/cad-plugin-skill/releases/latest/download/cad-plugin.zip)

## What is this?

This is a **Skill**: a CAD plugin development handbook written for AI assistants, with project templates and scripts. Once installed, your assistant follows it when writing CAD plugins.

It is **not a CAD plugin itself**, so you cannot drag it into AutoCAD. The plugins are what your AI builds after you install it.

**You describe it → the AI reads the handbook, writes the code and packages it → you load it in CAD → you type the command**

When you ask an AI for CAD code directly, some problems come up often: garbled non-English text, one operation that takes many U presses to undo, changing every copy of a block when you meant only one, or errors on third-party objects. This Skill records how to handle them, based on problems met in a real AutoCAD plugin project.

The handbook, code comments and template messages are **written in Chinese**. AI assistants can read them, and you can make requests in English. Ask for English prompts and messages if you want them in your plugin.

## Who is it for?

- Designers who repeat the same operation and want a small tool. **No programming needed.**
- People who draw in Tianzheng (天正) and worry about plugins damaging its objects.
- Developers already writing AutoLISP or C# plugins who want templates and notes on known pitfalls.

You need Windows x64 and full AutoCAD. AutoCAD for Mac and AutoCAD LT are out of scope.

## Get started in three steps

**1. Have an AI assistant ready**

Use the one you already have, as long as it can read and write files and run commands on your computer. This Skill uses the open [Agent Skills](https://agentskills.io) format and is not tied to one vendor.

**2. Add the Skill**

Download and unzip `cad-plugin.zip`, then put the `cad-plugin` folder where your assistant looks for skills:

| Vendor | Assistant | Folder |
|---|---|---|
| OpenAI | [Codex](https://developers.openai.com/codex/skills) | `%USERPROFILE%\.agents\skills\` |
| Google | [Gemini CLI](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/skills.md), [Antigravity](https://antigravity.google/docs/skills) | Same as above |
| xAI | [Grok Build](https://docs.grok.com/build/features/skills-plugins-marketplaces) | Same as above |
| DeepSeek | [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness/blob/HEAD/docs/subsystems/skills.md) | Same as above |
| Alibaba (Qwen) | [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/skills.md) | Same as above |
| Moonshot AI (Kimi) | [Kimi Code](https://moonshotai.github.io/kimi-code/en/customization/skills) | Same as above |
| Mistral AI | [Mistral Vibe](https://docs.mistral.ai/vibe/code/cli/skills) | Same as above |
| GitHub | [Copilot](https://docs.github.com/en/copilot/concepts/agents/about-agent-skills) | Same as above |
| Cursor | [Cursor](https://cursor.com/docs/skills) | Same as above |
| Open source | [OpenCode](https://opencode.ai/docs/skills/) | Same as above |
| Anthropic | [Claude Code](https://code.claude.com/docs/en/skills) | `%USERPROFILE%\.claude\skills\` |
| Zhipu (GLM) | [ZCode](https://zcode.z.ai/en/docs/skill) | `%USERPROFILE%\.zcode\skills\` |
| ByteDance | [TRAE](https://docs.trae.ai/ide/skills) | `%USERPROFILE%\.trae\skills\` |

Paste the path into the File Explorer address bar to open it. If Windows cannot find it, create the folder first. When you are done, you should see `skills\cad-plugin\SKILL.md`.

These folders come from each vendor's documentation (December 2026). We have not tested every assistant. If yours does not pick up the Skill, follow its own documentation.

**3. Start a new chat and describe what you need**

Cover three things so the AI has less to guess: **what to select, what to change it to, and what must not change**. It also helps to mention your AutoCAD version and whether you use Tianzheng.

## Things you can ask for

> Renumber the selected equipment blocks from left to right as A01, A02, A03. Leave other blocks with the same name alone.

> Count each type of block inside my selection and list the totals on the command line. Don't change the drawing.

> Sort the selected objects onto layers by type: text to "Text", dimensions to "Dimensions". Skip anything on a locked layer.

> I have a LISP file whose Chinese prompts are garbled in AutoCAD 2020. Please fix it.

> I loaded my DLL with NETLOAD, but the command is reported as unknown. Help me find out why.

## What you get

| | Simple features | Complex features |
|---|---|---|
| Examples | Replacing text, changing layers, numbering, drawing geometry | User interfaces, reading and writing Excel, large drawings |
| Delivered as | One `.lsp` file | A ZIP package with a C# plugin |
| How to use it | Drag it into the drawing area and type the command | Unzip, close CAD, double-click `Install.bat`, reopen CAD |
| Where it works | Usually the current drawing only; drag it in again for another one | Loads every time CAD starts |
| Also required | Nothing | The [.NET SDK](https://dotnet.microsoft.com/download) and the target AutoCAD version, or its reference files, on the computer that builds it |

The AI decides which one fits. You don't have to choose.

## Try it on a copy of your drawing first

AI-written code can be wrong. Copy a drawing, load the plugin, run it once and check that:

- everything that should change did, and nothing else changed;
- pressing U once restores the drawing;
- pressing Esc midway leaves nothing behind.

Use it on real drawings only after that.

## About Tianzheng

Tianzheng (天正, also known as TArch or T20) is a family of building design software widely used in China. It runs inside AutoCAD, so the same plugin can usually be loaded there too. Its walls, doors, windows and text are its own object types, though, and careless edits to them can crash CAD.

The default here is to **skip Tianzheng objects and tell you how many were skipped**. Change those with Tianzheng's own commands. Test your plugin both in AutoCAD started directly and in AutoCAD started through Tianzheng.

If you don't use Tianzheng, you can ignore this section.

## Supported versions

The templates have version rules for AutoCAD 2013–2027 and choose build settings for your target version.

| Item | Status |
|---|---|
| Building the C# template for eight version groups (2013–2027) | Passed; 2013 was not built separately against its own references |
| Install, upgrade and uninstall scripts | Passed in an isolated test registry |
| Running inside each AutoCAD version | **Not fully tested** |
| Tianzheng, Civil 3D and other AutoCAD-based products | **Testing not completed** |

A successful build does not mean it runs correctly. If you try it on a particular version, please share the version and result in [Issues](https://github.com/Leonmakes/cad-plugin-skill/issues).

## FAQ

**My assistant is not in the table. What can I do?**
Check whether its documentation mentions Agent Skills or `SKILL.md`. If not, you can still use this: put the `cad-plugin` folder in your project and tell the AI to "read `cad-plugin/SKILL.md` first, then follow its workflow".

**Which model works best?**
We have not compared models, so we can't recommend one. The Skill provides a workflow and reference material; the quality of the result still depends on the model. Always test on a copy of your drawing.

**Can I use a web-based AI?**
It can write `.lsp` files for you. C# plugins must be built on a Windows computer with the .NET SDK, so an assistant that can work on your computer is a better fit.

**CAD shows a security warning when loading. What should I do?**
Load the file only if you generated it yourself or trust its source. If company policy blocks it, contact your administrator. Don't turn off CAD's security settings for this.

**I changed the plugin, but nothing is different.**
Once loaded, a C# plugin stays in CAD until CAD exits. Close all CAD windows, install again, then reopen CAD.

**How do I report a problem?**
Open an [issue](https://github.com/Leonmakes/cad-plugin-skill/issues) with your CAD version, whether it was started through Tianzheng, what you asked for and what happened. Please don't upload company drawings or logs containing personal information.

## For developers

```text
cad-plugin/
├─ SKILL.md        Entry point for the AI; decides which route to take
├─ references/     Development notes, read as needed
├─ scripts/        Detect installed CAD versions, generate plugin projects, run console tests
└─ templates/      AutoLISP and C# templates
tests/             Regression tests for release, deployment and launch scripts
```

The reference documents are in Chinese.

| Topic | Document |
|---|---|
| Loading methods, installers, auto-loading | [01 Loading and distribution](cad-plugin/references/01-loading-and-distribution.md) |
| Version mapping, target frameworks, building | [02 Versions and build](cad-plugin/references/02-versions-and-build.md) |
| Transactions, undo, exceptions, performance | [03 API pitfalls](cad-plugin/references/03-api-pitfalls.md) |
| Tianzheng objects and testing in both environments | [04 Tianzheng](cad-plugin/references/04-tianzheng.md) |
| Load failures, hangs, crashes | [05 Troubleshooting](cad-plugin/references/05-troubleshooting.md) |
| Isolated testing and acceptance | [06 Testing](cad-plugin/references/06-testing.md) |
| File encoding and writing LISP | [07 AutoLISP](cad-plugin/references/07-lisp.md) |
| Text, block attributes, BEDIT, REFEDIT | [08 Editing compatibility](cad-plugin/references/08-editing-compatibility.md) |
| Selection, coordinates, drag previews, viewports | [09 Feature development](cad-plugin/references/09-feature-development.md) |

You can also use the templates without an AI. For AutoCAD 2020, run this from the repository root:

```powershell
.\cad-plugin\scripts\Find-AutoCAD.ps1
.\cad-plugin\scripts\New-CadPlugin.ps1 -Name MyTools -Prefix MT -OutDir .
Set-Location -LiteralPath .\MyTools
# Add your commands in src\Commands.cs, outside the Debug sample region
.\build.ps1 -AcadDir 'C:\Program Files\Autodesk\AutoCAD 2020'
```

The blank template contains only the diagnostic command `MTINFO`. To try the counting and circle samples, build with `-Configuration Debug`. To generate a LISP project, use `-Kind lisp`.

The LISP template contains Chinese messages, so on a Windows system without a Chinese code page the generator stops with an encoding error. For AutoCAD 2021 or later with `LISPSYS` set to 1 or 2, add `-LispEncoding utf8`. For older versions, ask your AI to write the `.lsp` with English messages instead.

After changing the templates or scripts, run the regression tests. They do not start CAD, and the deployment test writes only to its own HKCU test tree:

```powershell
$acad = 'C:\Program Files\Autodesk\AutoCAD 2020'
.\tests\Test-Release.ps1 -AcadDir $acad
.\tests\Test-Deployment.ps1 -AcadDir $acad
.\tests\Test-Launchers.ps1
```

## License

[MIT](LICENSE). You are free to use, modify and distribute it.

This project is not affiliated with Autodesk or Tianzheng. AutoCAD is a trademark of Autodesk, and Tianzheng is a trademark of its owner.
