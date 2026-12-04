using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

internal sealed class PortableInstall
{
    internal const string SteamAppId = "5592220";
    private const string StockName = "Defilade.pck";
    private const string BackupPackName = "Defilade.original.pck";
    private const string GameExe = "Defilade.exe";
    private static readonly Regex VdfString = new Regex("\"((?:\\\\.|[^\"\\\\])*)\"");
    private static readonly string[] PatchFiles = {
        "project.binary", "project.godot", ".godot/extension_list.cfg",
        ".godot/global_script_class_cache.cfg", ".godot/uid_cache.bin",
        "addons/sentry/sentry.gdextension", "addons/godotsteam/godotsteam.gdextension",
        "Defilade-zh-CN/bootstrap.gd", "Defilade-zh-CN/localize.gd",
        "Defilade-zh-CN/zh_util.gd", "Defilade-zh-CN/zh.json", "Defilade-zh-CN/zh_extra.json",
        "Defilade-zh-CN/zh_combat.json", "Defilade-zh-CN/zh_updates.json", "Defilade-zh-CN/solo_assist.gd",
        "Defilade-zh-CN/lan_assist.gd", "Defilade-zh-CN/lan_cheats.gd", "Defilade-zh-CN/lan_battle.gd",
        "Defilade-zh-CN/resources.zip", "Defilade-zh-CN/hud_zh.zip",
        "Defilade-zh-CN/skirmish_catalog.json"
    };

    private readonly string payload;
    private readonly List<Profile> profiles = new List<Profile>();
    private readonly string profileError;
    private string examinedPatch;
    private bool installedPatch;

    internal string GameDirectory { get; set; }
    internal string SteamPath { get; set; }

    internal sealed class Profile
    {
        internal string Id;
        internal long Size;
        internal string Hash;
    }

    internal sealed class LaunchPlan
    {
        internal bool English;
        internal string PackPath;
        internal long PackSize;
        internal DateTime PackWriteTimeUtc;
        internal string PackHash;
        internal Profile Patch;
        internal bool Unverified;
        internal bool AlreadyInstalled;
    }

    private sealed class Change
    {
        internal string Target;
        internal string Staged;
        internal string Backup;
        internal bool Applied;
    }

    internal PortableInstall(string directory, bool findSteam)
    {
        payload = Path.Combine(directory, "payload");
        try
        {
            foreach (string line in File.ReadAllLines(Path.Combine(payload, "builds.txt")))
            {
                if (string.IsNullOrWhiteSpace(line))
                    continue;
                string[] fields = line.Split('|');
                if (fields.Length != 3 || !Regex.IsMatch(fields[0], @"^\d+$") ||
                    !Regex.IsMatch(fields[2], "^[0-9A-Fa-f]{64}$"))
                    throw new InvalidDataException("版本清单格式无效。");
                profiles.Add(new Profile {
                    Id = fields[0],
                    Size = long.Parse(fields[1], CultureInfo.InvariantCulture),
                    Hash = fields[2]
                });
            }
            if (profiles.Count == 0)
                throw new InvalidDataException("版本清单为空。");
            profiles.Sort((left, right) => long.Parse(right.Id, CultureInfo.InvariantCulture)
                .CompareTo(long.Parse(left.Id, CultureInfo.InvariantCulture)));
        }
        catch (Exception error)
        {
            profileError = error.Message;
        }
        if (findSteam)
        {
            SteamPath = FindSteam();
            GameDirectory = LocateGame(SteamPath);
        }
    }

    internal static bool IsGameDirectory(string directory)
    {
        return !string.IsNullOrWhiteSpace(directory) && File.Exists(Path.Combine(directory, GameExe));
    }

    internal bool GameIsRunning()
    {
        using (Process game = FindGameProcess(true))
            return game != null;
    }

    internal Process FindGameProcess(bool includeInaccessible = false)
    {
        if (!IsGameDirectory(GameDirectory))
            return null;
        string target = Path.GetFullPath(Path.Combine(GameDirectory, GameExe));
        Process found = null;
        foreach (Process game in Process.GetProcessesByName("Defilade"))
        {
            try
            {
                if (found == null && string.Equals(game.MainModule.FileName, target, StringComparison.OrdinalIgnoreCase))
                    found = game;
            }
            catch (InvalidOperationException)
            {
                // The process can exit between enumeration and inspection.
            }
            catch (System.ComponentModel.Win32Exception)
            {
                if (found == null && includeInaccessible)
                    found = game;
            }
            finally
            {
                if (game != found)
                    game.Dispose();
            }
        }
        return found;
    }

    internal string Validate(bool english, out bool unverifiedSize)
    {
        unverifiedSize = false;
        string problem = CheckInstallation(english);
        if (problem != null || english)
            return problem;
        Profile profile;
        try
        {
            profile = ProfileForSize(new FileInfo(CurrentPack()).Length);
        }
        catch (IOException)
        {
            return "游戏资源包正在更新。请等待 Steam 更新完成。";
        }
        catch (ArgumentNullException)
        {
            return "游戏资源包正在移动。请稍后重试。";
        }
        unverifiedSize = profile == null;
        return CheckPayload(profile ?? profiles[0]);
    }

    private string CheckInstallation(bool english)
    {
        if (!File.Exists(SteamPath))
            return "找不到 Steam。请先安装并打开 Steam 客户端。";
        if (!IsGameDirectory(GameDirectory))
            return "找不到 Defilade Demo。请点「浏览」选择包含 Defilade.exe 的文件夹。";
        if (CurrentPack() == null)
            return "找不到游戏资源包。请在 Steam 中验证游戏文件完整性。";
        if (!english && profileError != null)
            return "安装包不完整，请完整解压。";
        return null;
    }

    private string CheckPayload(Profile profile)
    {
        foreach (string relative in PatchFiles)
            if (!File.Exists(PayloadFile(profile, relative)))
                return "安装包缺少 " + Path.GetFileName(relative) + "，请完整解压。";
        return null;
    }

    internal string CheckCompletePayload()
    {
        if (profileError != null || profiles.Count == 0)
            return profileError ?? "缺少支持文件清单。";
        foreach (Profile profile in profiles)
        {
            string problem = CheckPayload(profile);
            if (problem != null)
                return problem;
        }
        return null;
    }

    internal LaunchPlan PrepareEdition(bool english)
    {
        string problem = CheckInstallation(english);
        if (problem != null)
            throw new InvalidOperationException(problem);
        EnsureClosed();
        string current = CurrentPack();
        if (current == null)
            throw new IOException("游戏资源包正在移动。请稍后重试。");
        var file = new FileInfo(current);
        var plan = new LaunchPlan {
            English = english,
            PackPath = current,
            PackSize = file.Length,
            PackWriteTimeUtc = file.LastWriteTimeUtc
        };
        if (!english)
        {
            Profile installed = InstalledProfile();
            if (installed != null && CheckInstalledFiles(installed, true))
            {
                plan.Patch = installed;
                plan.AlreadyInstalled = true;
                EnsurePackUnchanged(plan);
                return plan;
            }
            plan.PackHash = Hash(current);
            plan.Patch = profiles.Find(profile => profile.Size == plan.PackSize &&
                string.Equals(profile.Hash, plan.PackHash, StringComparison.OrdinalIgnoreCase));
            plan.Unverified = plan.Patch == null;
            if (plan.Unverified)
                plan.Patch = profiles[0];
            problem = CheckPayload(plan.Patch);
            if (problem != null)
                throw new InvalidOperationException(problem);
        }
        EnsurePackUnchanged(plan);
        return plan;
    }

    internal void ApplyEdition(LaunchPlan plan, bool acceptedUnverified)
    {
        if (plan.Unverified && !acceptedUnverified)
            throw new InvalidOperationException("当前游戏资源尚未验证，请先确认兼容启动提示。");
        EnsureClosed();
        EnsurePackUnchanged(plan);
        string stock = Path.Combine(GameDirectory, StockName);
        string relocated = Path.Combine(GameDirectory, BackupPackName);
        if (plan.English)
        {
            if (!File.Exists(stock))
                File.Move(relocated, stock);
            return;
        }
        if (plan.AlreadyInstalled)
        {
            if (File.Exists(stock) || !CheckInstalledFiles(plan.Patch, true))
                throw new IOException("已安装的补丁文件发生变化，请重新点击启动。");
            return;
        }
        InstallFiles(plan, stock, relocated);
    }

    internal bool HasCurrentPatch()
    {
        try
        {
            Profile profile = InstalledProfile();
            return profile != null && CheckInstalledFiles(profile, false);
        }
        catch (IOException) { return false; }
        catch (UnauthorizedAccessException) { return false; }
    }

    private Profile InstalledProfile()
    {
        if (profileError != null || !IsGameDirectory(GameDirectory) ||
            File.Exists(Path.Combine(GameDirectory, StockName)))
            return null;
        var original = new FileInfo(Path.Combine(GameDirectory, BackupPackName));
        if (!original.Exists)
            return null;
        Profile profile = null;
        foreach (Profile candidate in profiles)
        {
            if (candidate.Size != original.Length)
                continue;
            if (profile != null)
                return null;
            profile = candidate;
        }
        return profile;
    }

    private bool CheckInstalledFiles(Profile profile, bool recheck)
    {
        var fingerprints = new StringBuilder(GameDirectory).Append('|').Append(profile.Id);
        foreach (string relative in PatchFiles)
        {
            var source = new FileInfo(PayloadFile(profile, relative));
            var target = new FileInfo(Path.Combine(GameDirectory, relative));
            if (!source.Exists || !target.Exists || source.Length != target.Length)
                return false;
            fingerprints.Append('|').Append(source.Length).Append(':').Append(source.LastWriteTimeUtc.Ticks)
                .Append(':').Append(target.LastWriteTimeUtc.Ticks);
        }
        string signature = fingerprints.ToString();
        if (!recheck && signature == examinedPatch)
            return installedPatch;
        bool matches = true;
        foreach (string relative in PatchFiles)
        {
            if (Hash(PayloadFile(profile, relative)) == Hash(Path.Combine(GameDirectory, relative)))
                continue;
            matches = false;
            break;
        }
        examinedPatch = signature;
        installedPatch = matches;
        return matches;
    }

    private void EnsurePackUnchanged(LaunchPlan plan)
    {
        string current = CurrentPack();
        if (!string.Equals(current, plan.PackPath, StringComparison.OrdinalIgnoreCase))
            throw new IOException("Steam 游戏资源已变化，请重新点击启动。");
        var file = new FileInfo(current);
        if (!file.Exists || file.Length != plan.PackSize || file.LastWriteTimeUtc != plan.PackWriteTimeUtc)
            throw new IOException("Steam 游戏资源已变化，请重新点击启动。");
    }

    private string CurrentPack()
    {
        string stock = Path.Combine(GameDirectory, StockName);
        if (File.Exists(stock))
            return stock;
        string relocated = Path.Combine(GameDirectory, BackupPackName);
        return File.Exists(relocated) ? relocated : null;
    }

    private Profile ProfileForSize(long size)
    {
        return profiles.Find(profile => profile.Size == size);
    }

    private string PayloadFile(Profile profile, string relative)
    {
        string overrideFile = Path.Combine(payload, profile.Id, relative);
        return File.Exists(overrideFile) ? overrideFile : Path.Combine(payload, "common", relative);
    }

    private static string Hash(string file)
    {
        using (var digest = SHA256.Create())
        using (var stream = File.OpenRead(file))
            return BitConverter.ToString(digest.ComputeHash(stream)).Replace("-", "");
    }

    private void EnsureClosed()
    {
        if (GameIsRunning())
            throw new InvalidOperationException("请先退出 Defilade Demo。");
    }

    private void InstallFiles(LaunchPlan plan, string stock, string relocated)
    {
        var changes = new List<Change>();
        string stamp = Guid.NewGuid().ToString("N");
        string backupRoot = Path.Combine(GameDirectory, ".defilade-assist-backup",
            DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture) + "-" + stamp.Substring(0, 8));
        string archivedPack = null;
        try
        {
            foreach (string relative in PatchFiles)
            {
                string source = PayloadFile(plan.Patch, relative);
                string target = Path.Combine(GameDirectory, relative);
                bool exists = File.Exists(target);
                if (exists && new FileInfo(source).Length == new FileInfo(target).Length && Hash(source) == Hash(target))
                    continue;
                var change = new Change {
                    Target = target,
                    Staged = target + "." + stamp + ".tmp",
                    Backup = exists ? Path.Combine(backupRoot, relative) : null
                };
                changes.Add(change);
                Directory.CreateDirectory(Path.GetDirectoryName(target));
                File.Copy(source, change.Staged);
                if (change.Backup != null)
                    Directory.CreateDirectory(Path.GetDirectoryName(change.Backup));
            }
            EnsureClosed();
            EnsurePackUnchanged(plan);
            foreach (Change change in changes)
            {
                if (change.Backup == null)
                    File.Move(change.Staged, change.Target);
                else
                    File.Replace(change.Staged, change.Target, change.Backup);
                change.Applied = true;
            }
            if (File.Exists(stock))
            {
                if (File.Exists(relocated))
                {
                    Directory.CreateDirectory(backupRoot);
                    string archiveTarget = Path.Combine(backupRoot, BackupPackName);
                    File.Move(relocated, archiveTarget);
                    archivedPack = archiveTarget;
                }
                File.Move(stock, relocated);
            }
        }
        catch
        {
            if (archivedPack != null && !File.Exists(relocated))
                File.Move(archivedPack, relocated);
            for (int index = changes.Count - 1; index >= 0; --index)
            {
                Change change = changes[index];
                if (!change.Applied)
                    continue;
                if (change.Backup == null)
                    File.Delete(change.Target);
                else
                    File.Replace(change.Backup, change.Target, null);
            }
            throw;
        }
        finally
        {
            foreach (Change change in changes)
                if (File.Exists(change.Staged))
                    File.Delete(change.Staged);
        }
    }

    private static string FindSteam()
    {
        foreach (Process steam in Process.GetProcessesByName("steam"))
        {
            using (steam)
            {
                try
                {
                    string file = steam.MainModule.FileName;
                    if (File.Exists(file))
                        return file;
                }
                catch (InvalidOperationException)
                {
                }
                catch (System.ComponentModel.Win32Exception)
                {
                }
            }
        }
        using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
        {
            if (key != null)
            {
                string file = key.GetValue("SteamExe") as string;
                if (File.Exists(file))
                    return Path.GetFullPath(file);
                string root = key.GetValue("SteamPath") as string;
                if (!string.IsNullOrEmpty(root) && File.Exists(Path.Combine(root, "steam.exe")))
                    return Path.Combine(root, "steam.exe");
            }
        }
        foreach (string root in new[] { Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles) })
        {
            string file = Path.Combine(root, "Steam", "steam.exe");
            if (File.Exists(file))
                return file;
        }
        return null;
    }

    internal static string LocateGame(string steamPath)
    {
        if (string.IsNullOrWhiteSpace(steamPath))
            return null;
        string root = Path.GetDirectoryName(steamPath);
        var libraries = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { root };
        string vdf = Path.Combine(root, "steamapps", "libraryfolders.vdf");
        if (File.Exists(vdf))
            foreach (string line in File.ReadLines(vdf))
            {
                MatchCollection fields = VdfString.Matches(line);
                if (fields.Count < 2)
                    continue;
                string key = fields[0].Groups[1].Value;
                string value = DecodeVdf(fields[1].Groups[1].Value);
                if ((key == "path" || Regex.IsMatch(key, @"^\d+$")) && Path.IsPathRooted(value))
                    libraries.Add(value);
            }
        foreach (string library in libraries)
        {
            string apps = Path.Combine(library, "steamapps");
            string manifest = Path.Combine(apps, "appmanifest_" + SteamAppId + ".acf");
            if (!File.Exists(manifest))
                continue;
            foreach (string line in File.ReadLines(manifest))
            {
                MatchCollection fields = VdfString.Matches(line);
                if (fields.Count < 2 || fields[0].Groups[1].Value != "installdir")
                    continue;
                string name = DecodeVdf(fields[1].Groups[1].Value);
                if (name != Path.GetFileName(name) || name == "." || name == "..")
                    continue;
                string directory = Path.Combine(apps, "common", name);
                if (IsGameDirectory(directory))
                    return directory;
            }
        }
        return null;
    }

    private static string DecodeVdf(string value)
    {
        return value.Replace("\\\\", "\\").Replace("\\\"", "\"");
    }
}
