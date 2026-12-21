# 文字编辑与块编辑兼容性

先分清两种需求。**主动改图**要确定改哪个对象、会影响哪些插入。**常驻功能**还要保证用户不用插件命令时，照常双击、输入、保存和撤销。一次性命令只需在操作时判断范围，无需加常驻监听。

## 从一个编号判断写入范围

同一设备块插入两次，编号分别为 A01、A02，块内还有固定文字“水泵”。用户说“把第一个编号改成 A10”，只改第一个插入的编号。用户说“把块里的水泵改成循环泵”，先说明[修改块定义](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-AutoLISP-Reference/files/GUID-C7D27797-247E-49B9-937C-0D8C58F4C832.htm)里的文字会影响该定义的所有插入。范围不清时只问“只改选中的这个，还是所有用这个块的地方一起改？”

| 实际对象 | 实现要点 |
|---|---|
| 块属性 `ATTRIB` | 先按下文核实归属，再从 `BlockReference.AttributeCollection` 按 `Tag` 匹配唯一可编辑的 `AttributeReference`。单行无字段时改 `TextString`。缺失、重名、常量或目标不明就报告，别改 `ATTDEF` 兜底。多行属性先看 [IsMTextAttribute 和 MTextAttribute](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-DevGuide-Managed/files/GUID-BA69D85A-2AED-43C2-B5B7-73022B5F28F8.htm)。 |
| 普通单行 `TEXT` | C# 先分流 `AttributeReference` 和 `AttributeDefinition`，两者都继承 `DBText`。原位改内容，保持样式、旋转和对齐方式。改长短后检查居中点、右对齐点，别把定位点重置到左端。 |
| 多行 `MTEXT` | [MText.Text](https://help.autodesk.com/view/OARX/2027/ENU/?guid=OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_MText_Text) 已去格式，别把纯文本整段写回 `Contents`。只替换能识别的正文，保留 `\P`、局部格式、堆叠和转义。LISP 处理[长文本](https://help.autodesk.com/cloudhelp/2020/ENU/AutoCAD-DXF/files/GUID-5E5DB93B-F8D3-4433-ADF7-E92E250D2BAB.htm)要按顺序读组码 3 和末尾的 1，不能只改 `(assoc 1 …)`。 |
| 块内固定字、嵌套块 | 点到内层文字仍可能改到共享定义。只改一个实例却没有独立属性时，说明影响范围并停写。可提议单独建块，征得同意后再做。不自动炸块或同步全部属性。动态块还要核对可见性状态。 |

**只改一个实例**。普通绘图时核对 `ATTRIB → 所属 INSERT → 目标模型或布局空间`。在 .NET 中逐级检查 `OwnerId`。若子插入属于父块定义，两个父块实例可能共用同一属性，即使 `Tag` 唯一也要跳过。归属不明同样停写。

**批改共享内容**。先查清[直接及间接引用](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_BlockTableRecord_GetBlockReferenceIds__MarshalAsUnmanagedType_U1__bool__MarshalAsUnmanagedType_U1__bool.html)是否都在授权范围内。按实例识别，用原值算出目标值，再按数据库和 `ObjectId` 合并。同一对象的相同目标值只写一次。范围不明、含未授权实例或同一对象要求不同值时，写入前停止该组操作。

LISP 常规 `ssget` 选到的是主实体。仅当 [INSERT 的组码 66 为 1](https://help.autodesk.com/cloudhelp/2024/ENU/AutoCAD-DXF/files/GUID-28FA4CFB-9D5E-4880-9F11-36C97578252F.htm) 时才用 `entnext` 遍历随附属性，按组码 2 匹配标签，到 `SEQEND` 停止。遇到异常序列就停止处理该块，避免读到下一个插入。写完按 [07](07-lisp.md) 检查结果并刷新。

先检查锁层、[字段](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_DBObject_HasFields.html)和[天正或代理对象](04-tianzheng.md)。普通替换默认跳过字段，别把计算结果写成死文字。无法保留格式或确认归属时，跳过并按原因计数。简单单行替换用 LISP 即可，需要解析复杂对象或验证工作集时优先考虑 .NET。

## 在哪里编辑

写入前在目标文档读系统变量（LISP `getvar`、.NET `Application.GetSystemVariable`）。先判断编辑环境，再核对每个对象的归属。不要凭启动命令已结束、块名相同或对象可见就放行。

| 现场 | 允许的范围 |
|---|---|
| [BLOCKEDITOR](https://help.autodesk.com/view/ACD/2026/ENU/index.html?guid=GUID-171545A1-72C9-4BD0-97CC-BC06C694C3E9) 为 1 | `BEDIT` 正在编辑块定义。专门支持它的工具只处理当前编辑定义内明确选中的对象，别固定写模型空间、追进嵌套定义或拿旧选集继续。 |
| [REFEDITNAME](https://help.autodesk.com/cloudhelp/2023/ENU/AutoCAD-Core/files/GUID-5B6E3917-5EA0-49A1-869E-2C4E18FCDA50.htm) 非空 | [REFEDIT](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-Core/files/GUID-2DF3CF4E-63AC-45DF-8E8E-E6912215EEFF.htm) 在位编辑块或外参。只改用户选中且属于本次工作集的对象，不自动 `REFSET`。外参保存可能改源 DWG，需要明确授权。 |
| 分别为 0、空串 | 仅排除上面两种环境。仍要核对当前空间、原生文字编辑状态和实际写入目标。 |

只支持普通绘图的 .NET 命令可用 [CommandFlags.NoBlockEditor](https://help.autodesk.com/cloudhelp/2024/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_Runtime_CommandFlags.html) 限制 `BEDIT` 内调用。`REFEDIT` 和面板回调仍需单独检查。

例如在已确认的 `REFEDIT` 会话里，用当前文档 `doc` 和事务 `tr` 检查直接选中的实体 `id`。示例引用 `Autodesk.AutoCAD.ApplicationServices` 和 `Autodesk.AutoCAD.DatabaseServices`。传入同库、有效且未删除的 `ObjectId`，核对[工作集成员](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_LongTransaction_WorkSetHas_ObjectId__MarshalAsUnmanagedType_U1__bool.html)后再考虑升级为写。这个判断不授予外参写权限。

```csharp
static bool InRefEditSet(Document doc, Transaction tr, ObjectId id)
{
    var manager = Autodesk.AutoCAD.ApplicationServices.Core.Application.LongTransactionManager;
    var key = manager.CurrentLongTransactionFor(doc);
    if (key.IsNull) return false;
    var edit = tr.GetObject(key, OpenMode.ForRead) as LongTransaction;
    return edit != null && edit.WorkSetHas(id, false);
}
```

读不到状态、状态矛盾、检查异常或功能不支持当前环境时，停止这次写入，提示用户结束编辑后重选。由用户决定 [BCLOSE](https://help.autodesk.com/view/ACD/2026/ENU/index.html?guid=GUID-C63C7855-B666-4B99-B371-F58786E1E5A8) 或 [REFCLOSE](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-Core/files/GUID-F75E70EF-31EB-4F69-9FB9-9BBA1EC41EEF.htm) 时保存还是放弃。保存失败保留原提示和编辑现场，别代发 Esc、强制关闭或覆盖原图。

## 面板、快捷键与自动联动

- 用户双击文字、用 `EATTEDIT` 编辑属性或在块里进入 `TEXTEDIT`、`DDEDIT` 或 `MTEDIT` 时，让原生编辑器接收输入。只处理插件自己拥有的输入，别抢焦点、切走中文输入法或吞掉退格、空格、回车和 Esc。窗口标题或单个命令名不足以判断焦点，无法确认时放行。
- 已监听命令时，按图纸在 `CommandWillStart` 记录进入的命令。在[结束、取消、失败](https://help.autodesk.com/view/OARX/2026/ENU/?guid=GUID-F432E285-8B94-4ACD-A186-89E1218DEC07)三条路径（`CommandEnded`、`CommandCancelled`、`CommandFailed`）只清理对应的一层。比如在块里改字，`MTEDIT` 结束后再查 `BLOCKEDITOR` 和 `REFEDITNAME`，不能直接恢复全图联动。`Idle` 只是重新检查的时机。
- 面板预览和执行共用一份修改计划。确认时复核原图、编辑会话、目标对象和旧值。切图、关图、进出块编辑或数据已变时，作废旧计划，重新预览确认，不向当前活动图补写。
- 自动联动在原生编辑期间暂停。按数据库跟踪 `U/UNDO/REDO/MREDO`，撤销重做时，`ObjectModified`、`ObjectErased` 在读取 `e.DBObject`、XData 或开启事务前就返回。不入队，`Idle` 也不派发写入。结束、取消或失败后解除对应的暂停，作废同库已过时的待办，不重放写入。

## 窗口版抽测

只挑功能涉及的行，在专用会话和测试副本操作。常驻功能先做未加载对照，再加载插件但不调用它，最后才测插件功能。只测过控制台时，把焦点、输入法和编辑会话列为待验证。

| 操作 | 要看的结果 |
|---|---|
| 双击原生文字输入中文、退格、确认或取消。在块编辑里再试一次 | 字符不串到命令行，输入法和焦点正常。取消后无插件补写，退出内层编辑后外层状态正确。 |
| 把 A01 改为 A10，混选右对齐文字、分段多行文字和字段 | A02 和共享文字不变。核对锚点、换行、格式、字段及跳过数。一次 U 恢复原值，紧接 REDO 恢复写后值，中间不插入其他命令。 |
| 父块插入两次，定义里只有一个带编号的子块 | 只改一处时应拒写。另测获准统一加前缀，两处都只多一个前缀。若分别指定不同编号，两处均不改。 |
| 分别用 `BEDIT` 和 `REFEDIT` 编辑共享文字，各用新副本测试保存与放弃 | 支持编辑时，保存后两处显示预期内容，放弃后两处保持原样。未支持时插件应拒绝写入，原生操作仍可继续。工作集外无关对象不变。若支持外参，只引用专用源副本，重开源副本核对。 |
| 进入 `REFEDIT` 前预置一条集外文字。工作集内另有两条，只选第一条加前缀 | 只有第一条加一次。再把已知集外对象的 ID 单独传给工作集检查，须返回 `false` 且不写入，避免[宿主锁定](https://help.autodesk.com/cloudhelp/2023/ENU/AutoCAD-Core/files/GUID-FD66291F-A997-4D0A-B84C-07C9B8EFB150.htm)提前过滤而误判通过。 |
| 预览后切图或进出块编辑，再点确认 | 旧预览不写入任一张图。重新选择后可正常使用。 |
