# AutoCAD .NET API 坑

下面各条来自一个真实插件项目里的故障，大多在单元测试和新建的空白图里测不出来，要到真实 CAD 和真实图纸里才暴露。文中的耗时数字都是某个样本上的观察，不能当作通用阈值。

## 入口与加载

- `IExtensionApplication.Initialize` 里的异常可能没有可见提示。入口要 try/catch 并写日志（模板已做）。
- 随 CAD 启动加载时，`MdiActiveDocument` 可能为 null，这时入口打印不出消息。是否加载成功，以 `<前缀>INFO` 为准。
- `Initialize` 里不要做耗时的事；确实要做，就延后到第一次 `Application.Idle`，并且只执行一次。
- 新模板默认不加 [`CommandClass`](https://help.autodesk.com/cloudhelp/2024/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_Runtime_CommandClassAttribute.html)，AutoCAD 会扫描导出的类型。已有工程若显式登记了命令类，就只扫描登记的类。保留原登记，把新增命令类也列入，加载后直接输入新命令验证。

## 提示与取消

- 处理 `Editor.Get*` 返回值时，分别识别 `OK`、`Keyword`（关键字）、`None`（支持时用 `AllowNone` 接收空回车）和 `Cancel`（Esc）。其他错误立即停止当前操作，避免使用无效输入。Jig 取点见 [09 第 3 节](09-feature-development.md)。
- 尽量在写入前收齐输入。此时按 Esc 直接退出。写入途中取消，按事先约定的失败策略处理，并在退出时恢复临时修改的系统变量。

## 事务、锁、撤销

**一次 U 撤回这次修改**是验收目标。先移动一个对象，再执行插件命令。第一次 U 应只撤回插件的改动，第二次 U 才撤回移动。只读命令之后第一次 U 就应撤回移动。

- **事务**管理数据库改动的提交与回滚。同一命令可用多个[事务或嵌套事务](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-DevGuide-Managed/files/GUID-50FD6118-B2D1-4313-A7D6-830794DFDEFA.htm)。`StartOpenCloseTransaction()` 也能写，不能靠事务类型保证只读或推断撤销步数。
- **只读命令**加 `CommandFlags.NoUndoMarker`，对象用 `OpenMode.ForRead` 打开。不要给可能写图的命令加这个标志。
- **文档锁**控制访问权限。在无模式面板等应用上下文中写图，先核对目标文档，再用 `using (doc.LockDocument(DocumentLockMode.Write, "MYCMD", "我的操作", true))` 限定锁范围。需要显式读锁时使用 `DocumentLockMode.Read`。避免为读图反复调用无参 `LockDocument()`，也不要再随意套 COM 的 `StartUndoMark/EndUndoMark`。曾观察到多余的空撤销步，需在目标宿主验证。
- 在 AutoCAD 允许的主线程上下文里调用 API，后台只处理脱离宿主的数据。

### 失败策略要单独设计

曾有批量命令写入第一个属性后，第二个属性抛错，最后却报告“处理 0、跳过 1”。先确定哪些修改应一起保留或撤回。

- **整批回滚**。用外层事务覆盖整批写入。全部成功才提交。异常或取消则中止外层事务，已经提交的嵌套子事务也会随外层回滚。
- **允许部分成功**。逐项校验，按对象划定事务边界。当前项失败或取消时回滚该项。已独立提交的修改不会随 Esc 自动消失。若用了外层事务，等它提交成功后再计入保留数量。
- 分别测试第二项失败、图层锁定、中途按 Esc。核对图上结果、成功／跳过／失败数和未处理数。用不同副本分别验证存盘重开、一次 U 后的状态。文件输出等外部副作用另行处理。

## 命令串与同步执行

- `Editor.Command(...)`（2015+）：在合适的命令上下文里**同步**执行一条参数完整的命令。
- `SendStringToExecute`：**异步**排队，曾观察到以下时序问题。
  - 双击编辑多行文字（MTEDIT）结束时，刚排队的命令串可能丢失。
  - AutoCAD 主窗口不在前台时，排队的命令可能暂未启动。
  - 外部 COM 调用可能抢在它前面执行。
- COM `SendCommand`：通常同步，但遇到交互提示或在事件处理器里调用时，可能变成异步。
- **等待超时不能证明命令没执行**。要重发，先核对图纸状态（对象在不在、属性对不对），并且只重发重复执行也不会出错的操作。“看门狗”只重试一次就永久放弃的设计，连续被吞两次就会永久失效。
- 必须发命令时，用 `_.` 前缀（`_` 表示英文命令名，`.` 表示内置命令），绕开天正或 acad.pgp 的重定义。

## 对象身份

- `Document.Database`、`ObjectId.Database`、`HostApplicationServices.WorkingDatabase`、数据库事件的 sender，可能是不同的托管包装对象，不能只靠 `ReferenceEquals` 判定。判断是否同一张图，用 `==`（两边都声明为 `Database` 类型）或者比较 `UnmanagedObject`。
- `SaveAs` 之后重新获取 `Document.Database`，发命令前再核对目标文档和完整路径。
- **Handle 只在同一张图里唯一**。比较同一张图另存前后的版本时，可以用 Handle 对应对象（按块名比较不可靠，另存会给匿名块重新编号）；两张互相独立的图，Handle 没有对应关系。跨图复制时，保留克隆返回的 IdMapping。

## 读属性会抛异常

- `Entity.Transparency.IsClear` / `IsSolid`：透明度是“随层/随块”时抛 `eInvalidKey`。先判断 `IsByAlpha`。
- `MText.BackgroundFillColor` / `BackgroundScaleFactor` / `BackgroundTransparency`：`BackgroundFill == false` 时抛 `eNotApplicable`。
- 批量读取时，每个属性先判断状态再读；单个对象失败就跳过并计数，不要让整批中止。
- 不确定某个属性在宿主里能不能读，就写一个只读探针 DLL，在测试用的 CAD 里逐个 try 着读一遍。

## 代理与第三方对象

- 没装对象所属的程序时，`ObjectId.ObjectClass.DxfName` 只能拿到代理类型；原始类型要打开对象，转成 `ProxyEntity` 后读 `OriginalDxfName`（模板的 HELLO 命令就是这样做的）。
- 天正对象见 [04](04-tianzheng.md)。

## 反应器与变更检测

- `Database.ObjectModified` 不只在用户编辑时触发：在一个样本里，关联网络（`AcDbAssocNetwork`）每条命令结束都会被修改一次；天正的反应器也会修改对象。“读取期间图纸有任何修改就作废”的设计在这类图上会一直失败。变更检测只看自己关心的对象。
- 反应器回调里不要直接改库。命令结束或 `Idle` 时仍可能处于[文字或块编辑](08-editing-compatibility.md)。延后处理前重新核对文档、编辑状态和目标。先检查事件来源数据库是否正在撤销或重做，若是，在读取事件对象前返回。

## 拖动预览与大图性能

- [09 功能开发](09-feature-development.md) 第 3、5 节讲 `DrawJig` 的采样与重入、分批扫描和缓存失效。`WorldDraw` 出错时记下异常类型和调用栈，调试日志避免逐帧刷盘。
- 有过 AutoCAD 2014 预览未入库 `MLeader` 时崩溃的案例。遇到类似问题，先用 `Line` 和 `DBText` 做对照预览，确认落点后再创建正式引线。同时检查预览对象是否在绘制中被释放。
- 别在循环里对每个小区域反复调用 `SelectCrossingWindow`。批量识别可先按空间筛选候选，复用范围计算，保留原本的几何命中规则。只查可见对象时先排除隐藏对象，避免异常大的隐藏文字干扰判断。
- 界面频繁刷新时，重复解析网络路径也可能拖慢响应。在实际宿主里分段计时，确认瓶颈后再按输入复用路径计算结果。

## 界面

- acad.exe 是**系统级 DPI 感知**（已查 2014、2020 的清单）。坐标统一取 UI 线程的消息坐标或 `GetCursorPos`，再转成 WPF 单位；不要和低级钩子的物理坐标混用。
- 无模式面板里改图要锁文档（见上）。对话框需要用户回到图上选点时：记录意图 → 关闭对话框 → 在命令里执行。
- 恢复保存的窗口位置前，检查它还在当前屏幕范围内。模态窗口开到屏幕外时，用户看到的就是“CAD 卡死了”。
- WPF 窗口最小化时 `Height` 会被改写，在 `StateChanged` 里保存尺寸会存成最小化时的值。
- 界面只放必要的控件和文字，靠布局表达。

## 字体与文字

- 中文 Windows 上 `TextStyle.Font.TypeFace` 读回的是本地化名称（写入 SimHei，读回“黑体”）。
- 新建 TrueType 文字发虚或空心，可先试一次 `Editor.Regen()`。仍异常就对比屏幕与打印预览，检查字体替换、视图显示模式及[打印填充设置](https://www.autodesk.com/support/technical/article/caas/sfdcarticles/sfdcarticles/Fill-not-displayed.html)（`TEXTFILL`）。不要自动改用户设置。
- `TEXT` 的 `IsDefaultAlignment` 不可靠，判断对齐方式直接看 `Justify`。

## 文件与数据

- 插件自己的配置、日志、缓存写到 `%APPDATA%\<插件名>`，**不在用户的图纸目录或交付目录里留文件**。日志发给别人前，去掉用户名、图名、项目路径。
- 图纸锁文件 `.dwl2` 可能包含登录账号名、机器名等信息，不随包分发。
- 动态块：`UpdateAnonymousBlocks` 会新建一整套 `*U` 副本，旧副本在存盘时清掉。
- 自建数据库与宿主文档的撤销环境可能不同。回滚和撤销都要在专用 CAD 会话中用打开的图纸副本验证。
