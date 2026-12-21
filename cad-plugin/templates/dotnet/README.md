# __NAME__

使用可信的完整 ZIP，解压到新的空目录。命令和适用版本见包内 `使用说明.txt`。

- 长期使用时保存工作、关闭相关 AutoCAD，双击 `Install.bat`，再打开 CAD。卸载时同样关闭 CAD 并运行 `Uninstall.bat`。
- 仅试用且尚未安装时，先双击 `Verify.bat`。校验通过后把 `DragIntoCAD-__NAME__.lsp` 拖入绘图区，按提示从刚校验的目录选择 `__NAME__.dll`。R25 的 .NET 10 专包仅支持安装。
- 同一插件不要混用两种加载方式。已有安装时通过安装程序更新。遇到策略限制请联系管理员。排错时输入 `__PREFIX__INFO` 查看实际加载位置。

## 开发

在 Windows x64 上安装 [.NET SDK](https://dotnet.microsoft.com/download)。在 `src\Commands.cs` 的 `#if DEBUG` 外添加业务命令，然后用目标引用目录构建。

```powershell
.\build.ps1 -AcadDir 'C:\Program Files\Autodesk\AutoCAD 2020'
```

默认 Release 不含 HELLO 和 CIRCLE 教学示例，调试示例时加 `-Configuration Debug`。发布前核对 `artifacts` 里的 ZIP 和业务命令。2025–2026 优先用早期 2025 的 .NET 8 引用。只服务更新后的宿主时才用相应引用加 `-R25Net10`。

升级前核对覆盖范围。安装中断时保留恢复目录，从完整解压包对同一目标重试。不要手工删除安装清单或本地安装记录。
