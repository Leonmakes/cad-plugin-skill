# 测试与验收

普通插件只验目标环境中的业务命令、取消、撤销和交付文件。修改模板、发布或部署工具时，再执行相应的工具回归。

## 先隔离

- **不连接、不操作用户正在使用的 CAD，不改用户图纸或真实 AutoCAD 注册表。** 优先用自建小图，真实样本只用获准的副本。每次测试使用独立临时目录和专用测试环境。
- 测试部署工具时，在解压目录运行 `install.ps1` 和 `uninstall.ps1`。两者都传相同的 `-InstallDir <临时目录\插件名> -RegistryRoot <用户测试根> -MachineRoot <机器测试根>`。两个根用自建私有 HKCU 树的不同子键模拟。不要双击 Install.bat 或 Uninstall.bat 测试部署。测试后仅清理核实过的自建测试树。
- 图纸副本和临时 APPDATA **不能保证配置隔离**。先核对目标版本对 [Core Console 的 /isolate](https://help.autodesk.com/cloudhelp/2025/ENU/AutoCAD-Core-Console/files/AUTOCAD_CORE_CONSOLE.html) 的支持，并确认专用测试环境能隔离涉及的用户配置、注册表和自动加载项。不能确认时跳过相应用例，或用测试替身。禁止向真实配置写入 `setenv` 再删除。隔离测试范围已有值也要记录并原样恢复。
- 仅在授权范围内清理自己启动、身份已确认的专用测试进程。报告按产品、年份、更新级别、启动方式和实际完成的测试分开写。没跑过就写“未验证”。

## 第 1 级　构建与部署脚本

C# 只编译指定目标。将最终 ZIP 解压到空目录，运行 `Verify.bat`，核对实际业务命令、依赖和资源。公开发布时比对独立提供的 ZIP 摘要。编译通过只说明能用这套引用构建。

维护部署脚本时，在私有树验证安装、升级和卸载。分别模拟无目标、同名冲突、只读源、文件占用、第二个产品登记失败、产品两端移除和仅一端缺失。事先保存文件哈希和键值快照。失败后核对原文件、日志和无关数据，验证中断恢复与重试。

## 第 2 级　无界面运行

`accoreconsole.exe` 适合验证核心 API、命令和命令级撤销。以下用 `-Configuration Debug` 的画圆示例演示断言。实际验收时换成发布包的业务命令和预期结果。只在隔离已确认、目标版本支持 `/isolate` 的环境中运行。

### 图纸和脚本

在临时目录准备专用副本 `case.dwg`。打开时位于模型选项卡，采用世界坐标系，标高为零，关闭对象捕捉，当前层可写，撤销已开启。模型空间只放一条直线，不放圆。模板 HELLO 统计模型空间，CIRCLE 写当前空间。布局测试需另备副本，按同一空间核对结果。

保存下面的 `case.scr`。替换示例 DLL 路径和命令前缀。每个表达式占一行，末尾保留一个换行，不额外插入空行。脚本记录原直线、圆的实体名与几何，只有检查成立才打印独立标记行。

```text
(vl-load-com)
(progn (princ (strcat "\nQC_HOST=" (vlax-machine-product-key) "|" (getvar "LOCALE") "\n")) (princ))
_.NETLOAD "C:/Example/MyPlugin.dll"
(progn (princ "\nQC_INFO_BEGIN\n") (princ))
MYINFO
(progn (princ "\nQC_INFO_END\n") (princ))
(defun qc:sel (k) (ssget "_X" (list (cons 0 k) '(410 . "Model"))))
(defun qc:line-ok () (and qc:old (equal qc:old (entget qc:line))))
(if (and (= 1 (getvar "TILEMODE")) (setq qc:ls (qc:sel "LINE")) (= 1 (sslength qc:ls)) (setq qc:line (ssname qc:ls 0)) (setq qc:old (entget qc:line)) (not (qc:sel "CIRCLE"))) (princ "\nQC_BEFORE\n"))
MYCIRCLE 0,0 5
(setq qc:cs (qc:sel "CIRCLE"))
(if (and qc:cs (= 1 (sslength qc:cs))) (setq qc:id (ssname qc:cs 0) qc:d (entget qc:id)))
(defun qc:val (n) (cdr (assoc n qc:d)))
(if (and (qc:line-ok) qc:d (equal (qc:val 10) '(0.0 0.0 0.0) 1e-8) (equal (qc:val 40) 5.0 1e-8) (equal (qc:val 210) '(0.0 0.0 1.0) 1e-8)) (princ "\nQC_CREATED\n"))
_.U
(if (and (qc:line-ok) qc:id (not (entget qc:id)) (not (qc:sel "CIRCLE"))) (princ "\nQC_UNDONE\n"))
_.QUIT _Y
```

### 启动与判定

将下方示例保存为带 BOM 的 UTF-8 PowerShell 脚本。先从测试计划和已核验的发布包取得预期值。

- `ConsoleExe` 指向专用控制台，`CaseDir` 是本次临时目录。`ExpectedDll` 使用实际要测试的 DLL 完整路径，`ExpectedMvid` 取该档 `build-id.txt` 第一行的 GUID。
- 确认目标版本支持[控制台启动开关](https://help.autodesk.com/cloudhelp/2025/ENU/AutoCAD-Core-Console/files/AUTOCAD_CORE_CONSOLE.html)，按实际安装指定 `Product` 和 `Language`，例如 `ACAD` 和 `en-US`。
- `ExpectedHost` 采用“[机器产品键](https://help.autodesk.com/cloudhelp/2020/ENU/AutoCAD-AutoLISP-Reference/files/GUID-2EB68815-FDF9-4235-918B-025FB9A42220.htm)路径|LOCALE”格式，例如 `'Software\Autodesk\AutoCAD\R23.1\ACAD-3001:409|en'`。使用事先核实的目标值。[LOCALE 的格式随版本变化](https://help.autodesk.com/cloudhelp/2025/ENU/AutoCAD-Customization/files/GUID-31FD1A96-C002-434E-8684-63D50BE0CF94.htm)，可能和 `/l` 参数不同。

```powershell
param(
    [Parameter(Mandatory)][string]$ConsoleExe,
    [Parameter(Mandatory)][string]$CaseDir,
    [Parameter(Mandatory)][string]$ExpectedDll,
    [Parameter(Mandatory)][guid]$ExpectedMvid,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Product,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9-]+$')][string]$Language,
    [Parameter(Mandatory)][ValidatePattern('^[^|\r\n]+\|[a-zA-Z-]+$')][string]$ExpectedHost
)
$ErrorActionPreference = 'Stop'
$exe = (Get-Item -LiteralPath $ConsoleExe).FullName
if ([IO.Path]::GetFileName($exe) -ne 'accoreconsole.exe') { throw '需要专用控制台' }
$dir = (Get-Item -LiteralPath $CaseDir).FullName
$dwg = (Get-Item -LiteralPath (Join-Path $dir 'case.dwg')).FullName
$scr = (Get-Item -LiteralPath (Join-Path $dir 'case.scr')).FullName
$dll = (Get-Item -LiteralPath $ExpectedDll).FullName
$id = 'QC' + [guid]::NewGuid().ToString('N')
$data = [IO.Directory]::CreateDirectory((Join-Path $dir $id)).FullName
$log = Join-Path $dir "$id.out"
$err = Join-Path $dir "$id.err"
$cli = '/isolate {0} "{1}" /i "{2}" /s "{3}" /product {4} /l {5}' -f $id, $data, $dwg, $scr, $Product, $Language
@($exe, $cli, $ExpectedHost, $dll, $ExpectedMvid) | Set-Content -LiteralPath "$log.plan" -Encoding UTF8
$p = Start-Process -FilePath $exe -WorkingDirectory $dir -ArgumentList $cli -PassThru -NoNewWindow `
     -RedirectStandardOutput $log -RedirectStandardError $err
$null = $p.Handle
if (-not $p.WaitForExit(120000)) {
    if (-not $p.HasExited) { $p.Kill() }
    if (-not $p.WaitForExit(10000)) { throw "超时且未确认退出，保留现场 $dir" }
    throw "控制台超时，检查 $log 和 $err"
}
$p.WaitForExit()
if ($p.ExitCode -ne 0) { throw "退出码 $($p.ExitCode)，检查 $log 和 $err" }
$text = [IO.File]::ReadAllText($log, [Text.Encoding]::Unicode)
# 只采集独立标记和 INFO 的两个字段，保留重复项并按顺序逐行比较。
$actual = @($text -split '[\r\n]+' | ForEach-Object { $_.Trim() } |
    Where-Object { $_ -match '^(QC_HOST=|QC_(INFO_BEGIN|INFO_END|BEFORE|CREATED|UNDONE)$|(文件|构建标识)\s*[:：])' })
$expected = @("QC_HOST=$ExpectedHost", 'QC_INFO_BEGIN', "文件：$dll", "构建标识：$ExpectedMvid",
              'QC_INFO_END', 'QC_BEFORE', 'QC_CREATED', 'QC_UNDONE')
if ($actual.Count -ne $expected.Count) { throw "输出缺失或重复，检查 $log" }
for ($i = 0; $i -lt $expected.Count; $i++) {
    if (![string]::Equals($actual[$i], $expected[$i], [StringComparison]::OrdinalIgnoreCase)) {
        throw "期望 $($expected[$i])，实际 $($actual[$i])，检查 $log"
    }
}
```

[终止进程后仍需等待退出](https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.kill?view=netframework-4.8.1)。即使所有标记都出现，退出超时也判失败，单独注明是否卡在退出阶段。示例按 UTF-16 读取标准输出，换宿主时先确认编码。保留启动记录、输出和错误日志，核对运行时与异常。`ACADVER` 只能辅助识别版本。若控制台无法回读产品键或无法据此区分派生产品，该产品记为未验证，另在专用窗口会话确认。

### 控制台的边界

- 对话框、真实拖放和天正交互留给窗口版。控制台里曾观察到 `getfiled`、`vlax-get-acad-object` 返回 nil，部分交互命令不可用。
- 在 AutoCAD 2020 的一个控制台样本中，脚本里的 UNDO 编组没有正确闭合，编组行为需在目标窗口版重测。某台机器上的 2014 控制台执行脚本会退出或挂起，其他环境仍需验证。
- 注意同名依赖已由其他插件加载的情况。核对实际路径、版本及构建标识，测试探针使用独立名称。存盘测试另存到新路径。

## 第 3 级　专用窗口版会话

只有获准且隔离有保障时才做。每个声明支持的目标版本至少验证加载及实际命令，覆盖宣称支持的更新级别。若同时支持更新前后两类 2025、2026 宿主，四种组合都测试同一份通用包。

| 项目 | 验收方法 |
|---|---|
| 启动加载与拖入 | 自启后先查 INFO，拖同包再查。核对实际路径、MVID、框架、内容标识、初始化和事件次数。另测跨图、同版本不同构建、缺档和失败后重试。 |
| 手选与配置 | 测试取消、选错档、中文及带空格的路径。两包用相同 DLL 和不同规则，拖入 B 却选择 A 时应停止。选对后核对实际结果。 |
| 已安装与换包 | 分别验证默认和自定义安装目录，以及 APPDATA 为空但仍有活动登记的情况。已有同名登记时不应再手选加载。R25 专包仅安装，不临时混用通用包。 |
| 命令与取消 | 正常运行每条命令。在各提示按 Esc，核对系统变量、保留的修改和报告数量是否符合[失败策略](03-api-pitfalls.md)。另测第二个对象出错和图层锁定。 |
| 文字、块与常驻工具 | 按[编辑兼容性用例](08-editing-compatibility.md)选测原生输入、单个属性和共享定义、BEDIT 和 REFEDIT 的保存与放弃。 |
| 撤销 | MOVE → 插件写入 → U 只撤插件 → 再 U 撤 MOVE。另测 MOVE → 只读命令 → U 应撤 MOVE。 |
| 存盘与坐标 | 另存后重开，核对实体及属性。倾斜 UCS 下检查位置、法线。 |
| 天正与规模 | 复测[两种启动方式及原生对照](04-tianzheng.md)，混入天正对象。按实际图纸规模验证耗时、进度、取消和撤销。 |

## COM 自动化的边界

`GetActiveObject` 可能取到用户的会话。仅在专用环境中确认只剩本次启动的测试进程，核实 PID、主窗口句柄和版本之后才连接。连接后再次确认身份，每次发送前核对文档完整路径。任一项无法确认就停止。

- [SendCommand](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-ActiveX-Reference/files/GUID-E13A580D-04CA-46C1-B807-95BB461A0A57.htm) 通常同步，进入用户交互或在事件处理器中调用时可能异步。缺少参数可能使 CAD 等待输入，后续调用可能被拒。空格或单个回车均能结束输入，额外回车可能重复上一条命令。
- 给等待设置超时。超时后先核对对象状态，只重发可安全重复执行的操作。验证关联更新优先用原生 `_.MOVE`。U 和 REDO 之间不要插入命令。
