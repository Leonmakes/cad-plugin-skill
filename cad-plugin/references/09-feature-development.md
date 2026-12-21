# 常见功能怎么实现和验收

按需求选读。用自建小图写清哪些对象应该变、哪些必须保持原样。替换、编号、自动标注等功能先约定重复执行时累加、覆盖、跳过还是更新已有对象。连续执行两次，核对内容和数量。

## 1. 选择与识别

- **先选后执行**。C# 在命令上加 `CommandFlags.UsePickSet`，在 `PICKFIRST=1` 时用 [SelectImplied](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-DevGuide-Managed/files/GUID-D4987D00-1164-4217-A82E-B8B49FFB7A29.htm) 取预选。LISP 用 `(ssget "_I")`。没有预选再提示，别改用户的 `PICKFIRST`。预选和手选用相同的类型和范围过滤。选了但全不适用就说明原因，取消立即结束，不退回全图。
- **夹点还在，预选可能已空**。若插件真的需要接管拖动，在操作交接前记下源文档、对象 ID 和基点。交给后续命令时复核原文档及对象，用明确的对象集。切图或对象失效就停止。
- **框选与自动识别分开做**。[窗口选择](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-AutoLISP-Reference/files/GUID-0F37CC5E-1559-4011-B8CF-A3BA0973B2C3.htm) 要求完全在内，交叉选择也包含相交对象。块跨界时先分清统计整块还是只统计框内子件。离屏小区域用编辑器框选可能漏选，返回 OK 也可能只有边框。自动提取文字要排除预览标记，核实正文可读。要求完整结果时按指定空间遍历，再按区域精确筛选。
- **补写前先确认空白**。查找已有目标时，区分未命中、读取失败、多个候选和已确认空白。前三种报告原因，不自动补字。用户要求补空时，已有唯一可写的空属性就原位填。需要新建文字时，先完整检查指定区域，确认留空。
- **按实例计数**。动态块用 [DynamicBlockTableRecord](https://help.autodesk.com/view/OARX/2027/ENU/?guid=OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_BlockReference_DynamicBlockTableRecord) 找原定义，用当前插入的 `BlockTableRecord`、沿途各级 `Entity.Visible` 和图层状态初筛可见内容。点选内层对象时用 `GetNestedEntity` 取对象，`GetContainers()` 保留容器路径。遍历时只对当前路径防循环。同一定义再次插入仍须统计。写回前按 [08](08-editing-compatibility.md) 核对归属并合并共享目标。外参按需求区分直接、嵌套和不可读，识别不等于允许改源文件。
- **只识别可见对象时**，逐层检查块和外参的 [XCLIP](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-Core/files/GUID-104EDB9F-F025-4F67-B5C9-B3F174CFE2F3.htm)。普通裁剪隐藏边界外，反向裁剪隐藏边界内。嵌套时统一坐标系，对上一层留下的部分继续裁剪。各层分别有交点，仍可能没有共同可见部分。不能仅凭包围盒或 `Entity.Visible` 下结论。无法确认时跳过并说明。

**验收**　画一条穿过选框的长线，窗口选不中，交叉能选中。同一动态块插入两次，各显示不同子块。预选和手选应得到同样的两个实例，各自只统计可见子块。再把待提取的区域移出屏幕，读取结果应相同。只剩框线时报告未找到正文，遇到不可读文字时不叠加新字。另测父块普通裁剪、子块反向裁剪，任一级隐藏的子件都不计入。

## 2. 几何与坐标

- **先标明输入和输出坐标系**。LISP 的 `getpoint` 返回 UCS 点，用 [`(trans p 1 0)`](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-AutoLISP-Reference/files/GUID-1A316343-0B68-4DBE-8F49-B4D601CB8FCC.htm) 转 WCS。位移向量用 `(trans v 1 0 T)`，不带原点平移。C# 按具体 API 确认来源，已是 WCS 的点不要再乘 UCS 矩阵。回车取默认点和重新点选都要测。变换失败就停写，别拿原数值继续。
- **让组合图形共面**。例如矩形加对角线，先确定工作平面，在同一平面计算全部角点。二维 [LWPOLYLINE](https://help.autodesk.com/cloudhelp/2024/ENU/AutoCAD-DXF/files/GUID-748FC305-F3F2-4F74-825A-61F04D757A50.htm) 顶点是 OCS 的 XY，标高和法线另存。按局部 XY 建图时设置 `Polyline.Elevation`，再将矩形和两条线一起变换。倾斜平面检查点到平面的距离。
- **嵌套块用完整矩阵**。块内几何到外层依次应用 [BlockTransform](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_BlockReference_BlockTransform.html)。若已使用嵌套拾取返回的 [Transform](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_EditorInput_PromptNestedEntityResult_Transform.html)，不要再乘一遍容器矩阵。手动遍历时，从 `AttributeCollection` 单独读取已有属性引用。其位置[已应用所属插入的变换](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_AttributeReference_SetAttributeFromBlock_AttributeDefinition_Matrix3d.html)，只补祖先变换。
- **等比判断**。单次插入可比较各轴比例的绝对值，实际变换保留镜像符号。多层累计矩阵要在容差内检查基向量非零、等长且[互相正交](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_Geometry_Matrix3d_IsUniscaledOrtho_Tolerance.html)，求逆前确认可逆。只判断圆形是否保持时，取圆平面内一对正交单位向量，变换后做同样的检查。算法只支持圆时跳过变成椭圆的对象。

**验收**　UCS 原点 `(100,200,10)`，绕世界 Z 轴逆时针转 90°。局部 `(10,20,5)` 应到 `(80,210,15)`，同一局部高度的矩形和对角线所有端点世界 Z 都应为 15。另取基点为零的块，先按 `(2,-2,2)` 缩放，再同向转 90°、平移 `(100,200,0)`，局部 `(3,4,0)` 应到 `(108,206,0)`。

另测嵌套块。内层绕 Z 轴转 45°，外层按 `(7,1,5)` 缩放。累计矩阵三轴等长却不正交，XY 平面单位圆应变成半轴长为 7 和 1 的椭圆。

## 3. 鼠标、拖动预览与连续命令

- 单次取点用普通提示，跟随鼠标连续预览时优先用 C# 的 `DrawJig`。首帧光标位置不代表确认，也不要无条件丢掉第一次有效输入。
- 连续绘制先约定单击、回车、关键字和 Esc 的含义。Jig 接受空回车时，在 `JigPromptPointOptions.UserInputControls` 中加入 [`UserInputControls.NullResponseAccepted`](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_EditorInput_UserInputControls.html)。若用 `SamplerStatus.Cancel` 结束采样，先记下回车（`PromptStatus.None`）、Esc、关键字或自动闭合等原因，再由外层处理。模式只切换一次。
- **跟随鼠标的 [DrawJig](https://help.autodesk.com/cloudhelp/2024/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_EditorInput_Jig.html)**。绘制期间可能再次采样，`lock` 挡不住同线程重入。`Sampler` 只记最新点和变化序号，预览内容有变化时返回 `SamplerStatus.OK` 请求刷新，确实没有变化才用 `NoChange`。只在最外层 `WorldDraw` 进入时更新临时图元，绘制中不重建、不释放。记录本帧实际用的序号，期间到达的新点留给下帧。对自由手绘则要保留轨迹，不能只存末点。
- 预览和落图共用计算逻辑。确认时用最终有效输入创建实体，即使最后一帧还没画出来。取消和异常也要在退出拖动后释放自建预览、撤掉临时监听，按约定保留或回滚已确认段。输入法和原生编辑见 [08](08-editing-compatibility.md)。

**验收**　原地单击、快移即点都核对落点。分别测回车完成、Esc 放弃当前预览、关键字只切换一次，重新运行不留预览、不重复响应。排查重入时，在更新属性或绘制期间模拟新点到达，验证本帧保持不变、下一帧采用新点。窗口版未触发重入就注明未覆盖。

## 4. 图层、布局、视口与注释比例

- **可见和可写分开判断**。锁层对象仍可能可见，独立修改可按策略跳过并计数。改共享块基点若要补偿全部插入，先核实每个引用及属性都可写，否则整组不动。临时改层前分别记录开关、冻结、锁定状态，退出时只恢复自己改过的项。不能拿“全部打开”代替恢复。
- **确认画在哪里**。布局里也可能正通过视口编辑模型。跟随用户时读 [CurrentSpaceId](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_Database_CurrentSpaceId.html)，指定图纸空间时找目标布局的 `BlockTableRecordId`。只统计视口所见时，除全局关层、冻结外，还要用 `Viewport.IsLayerFrozenInViewport(layerId)` 查[该视口的冻结层](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_Viewport_IsLayerFrozenInViewport_ObjectId.html)，再检查视口裁剪边界和第 1 节的块、外参裁剪。
- **区分筛选范围和修改范围**。两个[布局视口](https://help.autodesk.com/cloudhelp/2024/ENU/AutoCAD-Core/files/GUID-2B5D404A-DCAB-4AF6-A5C1-51593B38F519.htm)可能显示同一条模型文字。按 A 所见筛选后直接改内容，B 也会显示新值。若只允许 A 改变，先找能按视口覆盖的属性。正文或[共享块定义](08-editing-compatibility.md)无法单独改时，跳过并说明原因。
- **注释比例**。创建注释性实体时核实目标比例已关联。排查标注消失时检查[注释比例上下文](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-DidYouKnow/files/GUID-C33D5B68-5A3F-4AF6-9AFB-F74DAB8B6722.htm)及 `ANNOALLVISIBLE`。1:50 的 [`AnnotationScale.Scale`](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_AnnotationScale_Scale.html) 为 0.02。宿主已按样式缩放的字高别再乘 50。
- **出图间距**。布局按 1:1 出图、纸面与图形单位一致时，目标视口的 [`Viewport.CustomScale`](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_Viewport_CustomScale.html) 决定模型到纸面的缩放。`模型间距 = 纸面间距 / CustomScale`。注释比例可能与视口比例不同。纸空间直接按纸面尺寸布置。
- **普通标注**保留 [`DIMSCALE`](https://help.autodesk.com/cloudhelp/2026/ENU/AutoCAD-Core/files/GUID-AEA309F0-B831-4432-8085-FB6CD49CDC78.htm) 的正值，包括 1 和 0.5。值为 0 时，浮动视口内按模型与纸面比例换算，模型选项卡或纸空间按 1。注释性标注则由注释比例控制。

**验收**　A、B 两个视口共用一条模型文字，把第二条放到单独的层，仅在 A 冻结该层。要求只改 A 的显示时，B 的文字要保持原样。只在 B 可见的文字及锁层对象不被写入。取消后原冻结层仍冻结。

另测布局按 1:1 出图，注释比例固定 1:50，目标纸面间距 4。视口 1:50 时模型间距应为 200，视口 1:100 时应为 400。检查布局出图效果和保存重开结果。

## 5. 大图性能与稳定性

- **先量再改**。分别记录候选数、范围计算次数、耗时属性读取次数、首批和总耗时。结束时汇总，避免每次鼠标移动都写盘。比较优化前后的对象清单和字段值，数量相同也可能选错。
- **先缩小范围，再读属性**。先过滤空间、类型和范围，再读文字或 COM 属性。[GeometricExtents](https://help.autodesk.com/cloudhelp/2026/ENU/OARX-ManagedRefGuide/files/OARX-ManagedRefGuide-Autodesk_AutoCAD_DatabaseServices_Entity_GeometricExtents.html) 是轴对齐包围盒，适合粗筛，命中后按业务几何复核。范围取不到要单独处理。C# 的 `FirstNonEmpty(ReadA(), ReadB())` 会先执行两次读取，改为首项有效就返回。
- **缓存限制在一次任务内**。分批扫描重复块时跨批复用定义的局部几何，按实例变换和状态判断。缓存几何数值或 ID，不跨事务持有打开的对象。子块变化后父块范围及已算结果也可能过期，依赖不清就重算受影响批次或重启扫描。撤销重做可能跳过对象事件，继续分批扫描前也要复核旧结果。
- **减少事件回调里的工作**。只标记相关变化，过滤自身写回，撤销重做期间按 [08](08-editing-compatibility.md) 在读取事件对象前返回。退出、取消、关图时退订任务监听。只把已提取的普通数据交给后台计算，回 CAD 文档上下文复核再写。崩溃时保留最小复现和调用栈，最后一条日志只能定位调查范围。

**验收**　同一批嵌套块分别整扫和分批扫，结果逐项一致。区域外不读 COM，首项有效不读第二项。批间改一处子块，再取消重开，旧结果和监听都不能残留。
