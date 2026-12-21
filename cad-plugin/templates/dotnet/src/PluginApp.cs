using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using ResultBuffer = Autodesk.AutoCAD.DatabaseServices.ResultBuffer;
using Autodesk.AutoCAD.Runtime;
using CoreApp = Autodesk.AutoCAD.ApplicationServices.Core.Application;

// 只声明入口。不要加 [assembly: CommandClass]：一旦加了，AutoCAD 只扫描列出的类，
// 新增的命令类会编译通过却注册不上。不加时会扫描所有 public 类里的 CommandMethod。
[assembly: ExtensionApplication(typeof(__NAME__.PluginApp))]

namespace __NAME__
{
    /// <summary>
    /// 插件入口。AutoCAD 加载 DLL 时调用 Initialize。
    /// 这里的异常会被 AutoCAD 吞掉，所以自己兜住并写日志。
    /// </summary>
    public sealed class PluginApp : IExtensionApplication
    {
        private static int _initializeCount;
        internal static int InitializeCount => Volatile.Read(ref _initializeCount);

        // 固定初始化时看到的档位标识。加载后替换资源或标记不应改变本会话的身份。
        internal static string ContentId { get; private set; }

        private static string ReadContentId()
        {
            try
            {
                var asm = typeof(PluginApp).Assembly;
                var marker = Path.Combine(Path.GetDirectoryName(asm.Location), "build-id.txt");
                var lines = File.ReadAllLines(marker);
                if (lines.Length == 3 && Guid.TryParse(lines[0], out var mvid) &&
                    mvid == asm.ManifestModule.ModuleVersionId && lines[2].Length == 64 &&
                    lines[2].All(Uri.IsHexDigit))
                    return lines[2];
            }
            catch (System.Exception) { /* 从 IDE 直接加载时可能没有发布标记。 */ }
            return null;
        }

        // 名称只依赖插件名，调整命令前缀后仍能检测同名插件。无图纸也可调用。
        // 只读程序集元数据和初始化时保存的内容标识。引导脚本遇到无法识别的结果会停止加载。
        [LispFunction("CADPLUGIN___NAME___IDENTITY")]
        public static string LoadedIdentity(ResultBuffer args)
        {
            try
            {
                var asm = typeof(PluginApp).Assembly;
                var tfm = asm.GetCustomAttributes<AssemblyMetadataAttribute>()
                    .FirstOrDefault(a => a.Key == "CadPlugin.TargetFramework")?.Value;
                if (string.IsNullOrEmpty(ContentId) || string.IsNullOrEmpty(tfm) || string.IsNullOrEmpty(asm.Location))
                    return "invalid";
                return $"{asm.ManifestModule.ModuleVersionId:D}|{tfm}|{ContentId}|{Path.GetFullPath(asm.Location)}";
            }
            catch (System.Exception)
            {
                return "invalid";
            }
        }

        public void Initialize()
        {
            // 若宿主对同一程序集多次调用 Initialize，避免重复订阅事件。
            if (Interlocked.Increment(ref _initializeCount) != 1) return;
            ContentId = ReadContentId();

            try
            {
                // 随 CAD 启动加载时可能还没有打开的图纸；加载成功与否以 __PREFIX__INFO 为准
                var doc = CoreApp.DocumentManager.MdiActiveDocument;
                doc?.Editor.WriteMessage("\n__NAME__ 已加载。输入 __PREFIX__INFO 查看版本。");
            }
            catch (System.Exception ex)
            {
                Log.Write("Initialize", ex);
            }
        }

        public void Terminate()
        {
        }
    }

    /// <summary>
    /// 写到 %APPDATA%\CadPlugins\__NAME__\logs，不写到用户的图纸目录。
    /// 发给别人排查前，先去掉里面的用户名、图名和项目路径。
    /// </summary>
    internal static class Log
    {
        public static void Write(string where, System.Exception ex)
        {
            try
            {
                var dir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                    "CadPlugins", "__NAME__", "logs");
                Directory.CreateDirectory(dir);
                File.AppendAllText(
                    Path.Combine(dir, DateTime.Now.ToString("yyyy-MM-dd") + ".log"),
                    $"{DateTime.UtcNow:O} [{where}] {ex}{Environment.NewLine}");
            }
            catch
            {
                // 日志失败不能再把 CAD 带崩
            }
        }
    }
}
