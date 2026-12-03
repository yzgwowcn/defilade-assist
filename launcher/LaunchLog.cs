using System;
using System.Globalization;
using System.IO;
using System.Text;

internal sealed class LaunchLog
{
    private const int TailBytes = 128 * 1024;
    private const string ReportName = "launcher.log";

    internal readonly string ReportPath;
    internal readonly string GamePath;

    internal LaunchLog(string baseDirectory)
    {
        string name = DateTime.UtcNow.ToString("yyyyMMdd-HHmmss-fff", CultureInfo.InvariantCulture)
            + "-" + Guid.NewGuid().ToString("N").Substring(0, 8);
        string directory = Path.Combine(baseDirectory, "logs", name);
        Directory.CreateDirectory(directory);
        ReportPath = Path.Combine(directory, ReportName);
        GamePath = Path.Combine(directory, "game.log");
        File.WriteAllText(ReportPath, "Defilade Demo 启动诊断" + Environment.NewLine, Encoding.UTF8);
        Write("游戏原始日志：" + GamePath);
    }

    internal void Write(string message)
    {
        Append(DateTimeOffset.Now.ToString("yyyy-MM-dd HH:mm:ss.fff zzz", CultureInfo.InvariantCulture)
            + "  " + message + Environment.NewLine);
    }

    internal void RecordGameTail()
    {
        string tail = ReadGameTail();
        Append(Environment.NewLine + "游戏日志末尾（最多 128 KiB）" + Environment.NewLine
            + (tail.Length == 0 ? "游戏尚未写出可读取的日志。" : tail)
            + Environment.NewLine);
    }

    internal string ReadGameTail()
    {
        try
        {
            using (var stream = new FileStream(GamePath, FileMode.Open, FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete))
            {
                bool truncated = stream.Length > TailBytes;
                if (truncated)
                    stream.Seek(-TailBytes, SeekOrigin.End);
                using (var reader = new StreamReader(stream, Encoding.UTF8))
                {
                    if (truncated)
                        reader.ReadLine();
                    return reader.ReadToEnd();
                }
            }
        }
        catch (IOException) { return string.Empty; }
        catch (UnauthorizedAccessException) { return string.Empty; }
    }

    internal bool GameLogIsQuiet()
    {
        return File.Exists(GamePath) &&
            (DateTime.UtcNow - File.GetLastWriteTimeUtc(GamePath)).TotalSeconds >= 2;
    }

    internal static string FindLatest(string directory)
    {
        try
        {
            string root = Path.Combine(directory, "logs");
            if (Directory.Exists(root))
            {
                string[] sessions = Directory.GetDirectories(root);
                Array.Sort(sessions, StringComparer.Ordinal);
                for (int index = sessions.Length - 1; index >= 0; index--)
                {
                    string report = Path.Combine(sessions[index], ReportName);
                    if (File.Exists(report))
                        return report;
                }
            }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return Path.Combine(directory, "assist-launch.log");
    }

    private void Append(string message)
    {
        try { File.AppendAllText(ReportPath, message, Encoding.UTF8); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
