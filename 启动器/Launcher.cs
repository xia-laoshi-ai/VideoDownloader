using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    static void Main()
    {
        string folder = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "脚本");
        string script = Path.Combine(folder, "视频下载器.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("请将“脚本”文件夹与视频下载器放在同一目录。", "视频下载器");
            return;
        }
        try
        {
            var info = new ProcessStartInfo {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + script + "\"",
                WorkingDirectory = folder,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using (var app = Process.Start(info))
            {
                app.WaitForExit();
                if (app.ExitCode != 0)
                    MessageBox.Show("程序异常退出。可从“脚本”运行原启动脚本查看错误。", "视频下载器");
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "视频下载器启动失败");
        }
    }
}
