using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using Autodesk.AutoCAD.DatabaseServices;
using Autodesk.AutoCAD.EditorInput;
using Autodesk.AutoCAD.Runtime;
using CoreApp = Autodesk.AutoCAD.ApplicationServices.Core.Application;

namespace __NAME__
{
    /// <summary>
    /// 命令统一加前缀 __PREFIX__，避免和 AutoCAD、天正（T 开头）或别的插件撞名。
    /// 保留 INFO 供诊断。发布时 build.ps1 从编译结果生成命令列表。
    /// </summary>
    public sealed class Commands
    {
        /// <summary>显示实际加载的是哪一份 DLL。排查“改了没生效”“加载的是旧版”时先跑它。</summary>
        [CommandMethod("__PREFIX__INFO", CommandFlags.NoUndoMarker)]
        public void Info()
        {
            var ed = CoreApp.DocumentManager.MdiActiveDocument?.Editor;
            if (ed == null) return;
            var asm = typeof(Commands).Assembly;
            var version = asm.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
            var tfm = asm.GetCustomAttribute<TargetFrameworkAttribute>()?.FrameworkName;
            ed.WriteMessage($"\n__NAME__ {version}" +
                            $"\n  文件：{asm.Location}" +
                            $"\n  构建标识：{asm.ManifestModule.ModuleVersionId}" +
                            $"\n  档位内容标识：{PluginApp.ContentId ?? "未确认"}" +
                            $"\n  本程序集 Initialize 次数：{PluginApp.InitializeCount}" +
                            $"\n  目标框架：{tfm}" +
                            $"\n  运行时：{RuntimeInformation.FrameworkDescription}" +
                            $"\n  AutoCAD：{CoreApp.GetSystemVariable("ACADVER")}");
        }

        // 在这里添加业务命令。下方两个教学示例只在 Debug 构建中启用。

#if DEBUG
        /// <summary>只读示例：统计模型空间里每种对象各有多少个。</summary>
        /// <remarks>NoUndoMarker：只读命令不占撤销步，用户按 U 撤的仍是上一次真正的修改。</remarks>
        [CommandMethod("__PREFIX__HELLO", CommandFlags.NoUndoMarker)]
        public void Hello()
        {
            var doc = CoreApp.DocumentManager.MdiActiveDocument;
            if (doc == null) return;
            var ed = doc.Editor;
            var db = doc.Database;

            // 只读命令用 NoUndoMarker，对象按 ForRead 打开
            using (var tr = db.TransactionManager.StartOpenCloseTransaction())
            {
                var ms = (BlockTableRecord)tr.GetObject(
                    SymbolUtilityServices.GetBlockModelSpaceId(db), OpenMode.ForRead);

                var groups = ms.Cast<ObjectId>()
                    .Select(id => DxfName(tr, id))
                    .GroupBy(n => n)
                    .OrderByDescending(g => g.Count());

                ed.WriteMessage("\n模型空间对象：");
                foreach (var g in groups)
                    ed.WriteMessage($"\n  {g.Key,-24}{g.Count()}");
                tr.Commit();
            }
        }

        /// <summary>
        /// 天正等第三方对象：装了对应程序时 DXF 名是 TCH_TEXT 之类；
        /// 没装时是代理对象，原始类型要从 ProxyEntity.OriginalDxfName 读。
        /// </summary>
        private static string DxfName(Transaction tr, ObjectId id)
        {
            var name = id.ObjectClass.DxfName;
            if (name == "ACAD_PROXY_ENTITY" && tr.GetObject(id, OpenMode.ForRead) is ProxyEntity proxy)
                return proxy.OriginalDxfName + "（代理）";
            return name;
        }

        /// <summary>写入示例：选点画圆，画在当前 UCS 平面上，整个命令是一个撤销步骤。</summary>
        [CommandMethod("__PREFIX__CIRCLE", CommandFlags.Modal)]
        public void DrawCircle()
        {
            var doc = CoreApp.DocumentManager.MdiActiveDocument;
            if (doc == null) return;
            var ed = doc.Editor;
            var db = doc.Database;

            var pt = ed.GetPoint("\n指定圆心: ");
            if (pt.Status != PromptStatus.OK) return;            // Esc 或空回车：直接退出，什么都不改

            var r = ed.GetDistance(new PromptDistanceOptions("\n半径: ")
            {
                BasePoint = pt.Value,
                UseBasePoint = true,
                AllowNegative = false,
                AllowZero = false,
            });
            if (r.Status != PromptStatus.OK) return;

            // GetPoint 返回 UCS 坐标；写数据库要 WCS 坐标和当前 UCS 的法线
            var ucs = ed.CurrentUserCoordinateSystem;
            var center = pt.Value.TransformBy(ucs);
            var normal = ucs.CoordinateSystem3d.Zaxis;

            using (var tr = db.TransactionManager.StartTransaction())
            {
                var space = (BlockTableRecord)tr.GetObject(db.CurrentSpaceId, OpenMode.ForWrite);
                var circle = new Circle(center, normal, r.Value);
                circle.SetDatabaseDefaults(db);                  // 当前图层、颜色、线型
                space.AppendEntity(circle);
                tr.AddNewlyCreatedDBObject(circle, true);
                tr.Commit();
            }
            ed.WriteMessage("\n已画 1 个圆。");
        }
#endif
    }
}
