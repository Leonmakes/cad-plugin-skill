# AutoLISP 要点

适合几十到几百行的小工具：不用编译、不用 .NET SDK，目标版本和天正环境要分别验收。

## 加载与作用范围

- 拖进**绘图区**、`APPLOAD`、`(load "C:/path/x.lsp")`（路径用正斜杠或双反斜杠）。
- 这样加载的 LISP **通常只对当前图纸生效**，打开别的图要重新加载。要每张图都可用：用 `APPLOAD` →“启动组”→ 添加；或者在支持路径里的 `acaddoc.lsp` 里追加一行 `(load ...)`（不要覆盖用户或天正已有的 `acaddoc.lsp`）。
- 想隐藏源码可以编译成 `.fas` / `.vlx`。注意，不同 `LISPSYS` 下的编译格式不同，要在目标环境里实测。

## 编码（中文乱码的根源）

源文件、编译产物、程序读写的数据文件，是三件不同的事，要分开考虑：

- **源文件**：
  - 旧引擎（AutoCAD 2020 及以下，或 2021+ 且 `LISPSYS=0`）按**系统代码页**读取：简体中文 Windows 常见为 936，以目标电脑实际代码页为准。
  - 2021+ 且 `LISPSYS=1` 或 `2` 时，支持 Unicode（UTF-8）。
- `New-CadPlugin.ps1 -Kind lisp` 默认用构建机的 Windows ANSI 代码页。另有目标电脑时用 `-CodePage 936` 等明确指定。`-LispEncoding utf8` 直接写 UTF-8，不与 `-CodePage` 同用。生成器写文件前会逐个做编码回读，不能无损表示就停止。改完代码再核对编码。
- 要同时支持新旧引擎：可用全部 ASCII 的源文件，或分别准备两份文件，标明编码。中文注释也要能按所选编码保存。
- **数据文件**：2021+ 的 `open` 可以指定编码；旧引擎下 `write-line` 写出的是系统代码页的文本。
- 用 VS Code 编辑时，先看右下角的编码。

## 写法

以下示例适用于支持 ActiveX 的 Windows 版 AutoCAD。调用 `vlax-*` 或 `vla-*` 前先[加载扩展函数](https://help.autodesk.com/cloudhelp/2025/ENU/AutoCAD-AutoLISP/files/GUID-597C2B69-7389-4BF7-B780-25B7D77FCFA0.htm)。

```lisp
(vl-load-com)

(defun c:MYCMD (/ *error* app doc old)    ; 局部变量都写在 / 后面，否则会污染全局
  (if (setq app (vlax-get-acad-object))
    (setq doc (vla-get-ActiveDocument app)))
  (defun *error* (msg)                     ; Esc 或出错时恢复现场
    (if old (setvar "OSMODE" old))
    (if doc (vla-EndUndoMark doc))
    (princ))
  (if doc (vla-StartUndoMark doc))         ; 将本次写入编组，实测 U 的结果
  (setq old (getvar "OSMODE"))
  ;; ...
  (if doc (vla-EndUndoMark doc))
  (setvar "OSMODE" old)
  (princ))                                 ; 静默结束
```

- **用 `entmake` / `entmod` / `vla-*` 创建和修改对象，少用 `(command "LINE" ...)`**：`command` 会受对象捕捉、命令重定义（天正、acad.pgp）、版本提示差异的影响。必须用时，加 `_.` 前缀，并临时关掉 OSMODE（用完恢复）。
- **局部 `*error*` 里不要调用 `(command ...)`**（AutoCAD 2015+ 不允许），用 `command-s` 或 COM。全局错误处理器有 `*push-error-using-command*` 这种受限用法，但拿不到原来的局部变量，小工具不需要。
- **写入和刷新分开检查**。`entmake` 和 [`entmod`](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-AutoLISP-Reference/files/GUID-C7D27797-247E-49B9-937C-0D8C58F4C832.htm) 返回 `nil` 表示失败，按实际成功数报告。同一插入的属性改完后，对所属 `INSERT` 调一次 [`entupd`](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-AutoLISP-Reference/files/GUID-78313F48-676D-49D7-842A-288DD347A783.htm)。获准改块定义后要[刷新全部引用](https://help.autodesk.com/cloudhelp/2024/ENU/AutoCAD-AutoLISP/files/GUID-34D3F07F-B93F-4316-B683-6D42E3436E27.htm)，统一执行 `REGEN`。刷新失败先回读，别重复写入。
- `StartUndoMark` / [`EndUndoMark`](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-ActiveX-Reference/files/GUID-EAC301EA-ABF7-42DE-AC8B-CD77BC77873F.htm) 只把操作编成一组供撤销。出错或按 Esc 时，结束编组不会自动回滚。要求整批回滚时，写前校验并准备还原原值，或用 .NET 事务。
- `initget` 限制输入：`(initget 7)` = 不允许空回车、0、负数；允许空回车时用 6。
- 坐标：`getpoint` 返回 UCS 坐标。平面对象（CIRCLE 等）的组码 10 是 OCS 坐标，要同时给组码 210（法线）：`(setq z (trans '(0 0 1) 1 0 T))`，圆心用 `(trans pt 1 z)`。
- 反应器回调里不能用 `command`。
- 统计图块时，动态块按原块名合并，`MINSERT` 按行数 × 列数计，只数最外层的块。外部参照、天正对象和未知代理不计入总数，在末尾分别报个数。
- `entmake` 新建图层要带全子类标记：`(100 . "AcDbSymbolTableRecord") (100 . "AcDbLayerTableRecord")`。
- 全局函数和变量名加前缀（如 `MYTOOL:xxx`），避免覆盖天正或其他插件的同名函数。
- AutoLISP 的 `and` / `or` 只返回 `T` 或 `nil`，**不返回最后一个值**。要取值时写成 `(and x (setq p (f x)))`，再用 `p`。
- `(setenv "名字" "值")` 写的是 AutoCAD 的配置注册表（`FixedProfile\General`），不是进程环境变量。
- **不要对天正对象用 `entmod`**（见 [04](04-tianzheng.md)）。

## 何时改用 .NET

需要以下能力时就换 .NET：对话框或面板、读写 Excel、数据库或 JSON、处理上万个对象且要求速度、调用 Windows API，或者要给很多人长期使用和维护。
