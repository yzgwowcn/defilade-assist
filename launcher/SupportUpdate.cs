using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

internal sealed class SupportUpdate
{
    internal static readonly Version BundledVersion = new Version(3, 4, 1);
    private const string Repository = "yzgwowcn/defilade-assist";
    private const string ReleasePath = "/" + Repository + "/releases";
    private const string ReleaseSite = "https://github.com" + ReleasePath;
    private const int DownloadLimit = 32 * 1024 * 1024;
    private const int ExtractLimit = 96 * 1024 * 1024;
    private const int FileLimit = 500;
    private static readonly Regex AssetName = new Regex(
        @"^Defilade-Assist-V\d+(?:\.\d+){1,3}[-.a-zA-Z0-9]*\.zip$",
        RegexOptions.CultureInvariant | RegexOptions.IgnoreCase);
    private static readonly Regex FileComponent = new Regex(
        @"^[a-zA-Z0-9._-]+$", RegexOptions.CultureInvariant);
    private static readonly Regex ReleaseTag = new Regex(@"^v[0-9]+(?:\.[0-9]+){1,3}$", RegexOptions.CultureInvariant);
    private static readonly Regex Digest = new Regex(@"^sha256:[0-9a-fA-F]{64}$", RegexOptions.CultureInvariant);
    private readonly string bundledRoot;
    private readonly string cache;

    private enum Endpoint { Api, Page, Asset }

    internal SupportUpdate(string bundledRoot)
        : this(bundledRoot, Path.Combine(Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData), "DefiladeAssist", "support"))
    {
    }

    internal SupportUpdate(string bundledRoot, string cache)
    {
        this.bundledRoot = bundledRoot;
        this.cache = cache;
    }

    internal sealed class Active
    {
        internal string Root;
        internal Version Version;
    }

    public sealed class Release
    {
        public string tag_name { get; set; }
        public Asset[] assets { get; set; }
    }

    public sealed class Asset
    {
        public string name { get; set; }
        public string browser_download_url { get; set; }
        public string digest { get; set; }
        public long? size { get; set; }
    }

    internal Active Current()
    {
        var best = new Active { Root = bundledRoot, Version = BundledVersion };
        try
        {
            if (!Directory.Exists(cache))
                return best;
            foreach (string folder in Directory.GetDirectories(cache))
            {
                Version version;
                if (Version.TryParse(Path.GetFileName(folder), out version) && version > best.Version
                    && IsUsable(folder))
                    best = new Active { Root = folder, Version = version };
            }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return best;
    }

    internal Active Download(Version current, Action<string> status)
    {
        // Use a GitHub-compatible protocol with the launcher's legacy Framework target.
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        status("正在检查 GitHub Release…");
        Release release = ReadApiRelease();
        if (release == null)
        {
            status("GitHub 接口暂不可用，正在检查公开发布页…");
            release = ReadWebsiteRelease(current);
        }
        Version next = GetVersion(release.tag_name);
        if (next <= current)
            return null;

        Asset asset = (release.assets ?? new Asset[0]).FirstOrDefault(item =>
            item != null && AssetName.IsMatch(item.name ?? ""));
        if (asset == null || (asset.size.HasValue && (asset.size.Value <= 0 || asset.size.Value > DownloadLimit))
            || !Digest.IsMatch(asset.digest ?? ""))
            throw new InvalidDataException("GitHub 发布缺少有效的安装包或 SHA-256 校验值。");

        var expected = new Uri(ReleaseSite + "/download/" + release.tag_name + "/" + asset.name);
        if (asset.browser_download_url != expected.AbsoluteUri)
            throw new InvalidDataException("安装包下载地址与官方发布不一致。");

        status("正在下载 V" + next + " 支持文件…");
        using (HttpWebResponse response = Open(expected, Endpoint.Asset))
        using (Stream stream = response.GetResponseStream())
        using (var zip = new MemoryStream())
        {
            CopyLimited(stream, zip, DownloadLimit);
            zip.Position = 0;
            using (var sha = SHA256.Create())
            {
                string digest = "sha256:" + BitConverter.ToString(sha.ComputeHash(zip)).Replace("-", "");
                if ((asset.size.HasValue && zip.Length != asset.size.Value)
                    || !string.Equals(digest, asset.digest, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("安装包校验失败。");
            }
            status("正在校验并保存支持文件…");
            zip.Position = 0;
            return InstallArchive(zip, next);
        }
    }

    private static Release ReadApiRelease()
    {
        var api = new Uri("https://api.github.com/repos/" + Repository + "/releases/latest");
        try
        {
            string json = ReadMetadata(api, Endpoint.Api);
            Release release = new JavaScriptSerializer().Deserialize<Release>(json);
            if (release == null)
                throw new InvalidDataException("GitHub 发布信息为空。");
            return release;
        }
        catch (WebException error)
        {
            var response = error.Response as HttpWebResponse;
            if (response == null)
                throw;
            using (response)
            {
                if (response.StatusCode == HttpStatusCode.Forbidden || (int)response.StatusCode == 429)
                    return null;
            }
            throw;
        }
    }

    private static Release ReadWebsiteRelease(Version current)
    {
        string tag;
        using (HttpWebResponse page = Open(new Uri(ReleaseSite + "/latest"), Endpoint.Page))
        {
            string path = page.ResponseUri.AbsolutePath;
            string prefix = ReleasePath + "/tag/";
            if (!path.StartsWith(prefix, StringComparison.Ordinal))
                throw new InvalidDataException("GitHub 发布页未指向明确的版本。");
            tag = path.Substring(prefix.Length);
        }
        var release = new Release { tag_name = tag };
        if (GetVersion(tag) <= current)
            return release;

        string html = ReadMetadata(new Uri(ReleaseSite + "/expanded_assets/" + tag), Endpoint.Page);
        string linkPrefix = ReleasePath + "/download/" + tag + "/";
        var assets = new List<Asset>();
        foreach (Match row in Regex.Matches(html, @"<li(?:\s[^>]*)?>([\s\S]*?)</li>", RegexOptions.IgnoreCase))
        {
            Match link = Regex.Match(row.Value, @"\bhref=""" + Regex.Escape(linkPrefix) + @"([^""]+)""");
            Match checksum = Regex.Match(row.Value, @"\bvalue=""(sha256:[0-9a-fA-F]{64})""");
            if (link.Success && checksum.Success && AssetName.IsMatch(link.Groups[1].Value))
            {
                assets.Add(new Asset {
                    name = link.Groups[1].Value,
                    browser_download_url = "https://github.com" + linkPrefix + link.Groups[1].Value,
                    digest = checksum.Groups[1].Value
                });
            }
        }
        release.assets = assets.ToArray();
        return release;
    }

    private static Version GetVersion(string tag)
    {
        Version version;
        if (!ReleaseTag.IsMatch(tag ?? "") || !Version.TryParse(tag.Substring(1), out version))
            throw new InvalidDataException("GitHub 发布版本号无法识别。");
        return version;
    }

    private static string ReadMetadata(Uri uri, Endpoint endpoint)
    {
        using (HttpWebResponse response = Open(uri, endpoint))
        using (Stream data = response.GetResponseStream())
        using (var info = new MemoryStream())
        {
            CopyLimited(data, info, 1024 * 1024);
            return System.Text.Encoding.UTF8.GetString(info.ToArray());
        }
    }

    internal Active InstallArchive(Stream zip, Version version)
    {
        Directory.CreateDirectory(cache);
        string final = Path.Combine(cache, version.ToString());
        if (IsUsable(final))
            return new Active { Root = final, Version = version };
        string staging = Path.Combine(cache, "stage-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(staging);
        try
        {
            long total = 0;
            var extracted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            using (var archive = new ZipArchive(zip, ZipArchiveMode.Read, true))
            {
                if (archive.Entries.Count > FileLimit)
                    throw new InvalidDataException("安装包文件数量超限。");
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string[] parts = entry.FullName.Split('/');
                    int offset = parts[0] == "payload" ? 0 :
                        parts.Length > 1 && parts[1] == "payload" ? 1 : -1;
                    if (offset < 0 || string.IsNullOrEmpty(entry.Name))
                        continue;
                    string[] relative = parts.Skip(offset).ToArray();
                    if (relative.Length < 2 || relative.Any(part => !IsFileComponent(part)))
                        throw new InvalidDataException("安装包含有无效的支持文件路径。");
                    if (entry.Length > ExtractLimit - total || !extracted.Add(string.Join("/", relative)))
                        throw new InvalidDataException("安装包大小超限或包含重复文件。");
                    string output = Path.Combine(staging, Path.Combine(relative));
                    Directory.CreateDirectory(Path.GetDirectoryName(output));
                    using (Stream source = entry.Open())
                    using (var destination = new FileStream(output, FileMode.CreateNew, FileAccess.Write))
                    {
                        CopyLimited(source, destination, entry.Length);
                        if (destination.Length != entry.Length)
                            throw new InvalidDataException("安装包文件未完整解压。");
                    }
                    total += entry.Length;
                }
            }
            if (!IsUsable(staging))
                throw new InvalidDataException("下载的支持文件不完整，或需要更新启动器。");
            try
            {
                if (Directory.Exists(final) && !IsUsable(final))
                    Directory.Move(final, Path.Combine(cache, "unusable-" + Guid.NewGuid().ToString("N")));
                Directory.Move(staging, final);
            }
            catch (IOException)
            {
                if (!IsUsable(final))
                    throw;
            }
            return new Active { Root = final, Version = version };
        }
        finally
        {
            if (Directory.Exists(staging))
                Directory.Delete(staging, true);
        }
    }

    private static bool IsFileComponent(string value)
    {
        if (!FileComponent.IsMatch(value) || value.EndsWith(".", StringComparison.Ordinal))
            return false;
        string stem = value.Split('.')[0];
        return !Regex.IsMatch(stem, @"^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    }

    private static bool IsUsable(string root)
    {
        try
        {
            string format = Path.Combine(root, "payload", "update-format.txt");
            return File.Exists(format) && new FileInfo(format).Length < 32
                && File.ReadAllText(format).Trim() == "1"
                && new PortableInstall(root, false).CheckCompletePayload() == null;
        }
        catch (IOException) { return false; }
        catch (UnauthorizedAccessException) { return false; }
    }

    private static HttpWebResponse Open(Uri uri, Endpoint endpoint)
    {
        for (int redirects = 0; redirects < 5; redirects++)
        {
            string host = uri.Host.ToLowerInvariant();
            bool allowed = endpoint == Endpoint.Api ? host == "api.github.com" : host == "github.com";
            if (endpoint == Endpoint.Asset)
                allowed = allowed || host == "release-assets.githubusercontent.com" || host == "objects.githubusercontent.com";
            if (uri.Scheme != "https" || !uri.IsDefaultPort || !string.IsNullOrEmpty(uri.UserInfo) || !allowed)
                throw new InvalidDataException("GitHub 返回了无法识别的下载地址。");
            var request = (HttpWebRequest)WebRequest.Create(uri);
            request.AllowAutoRedirect = false;
            request.UserAgent = "DefiladeAssist";
            request.Accept = endpoint == Endpoint.Api ? "application/vnd.github+json" :
                endpoint == Endpoint.Page ? "text/html" : "application/octet-stream";
            request.Timeout = 12000;
            request.ReadWriteTimeout = 12000;
            var response = (HttpWebResponse)request.GetResponse();
            int code = (int)response.StatusCode;
            if (code < 300 || code >= 400)
                return response;
            using (response)
            {
                string location = response.Headers["Location"];
                if (string.IsNullOrEmpty(location) || !Uri.TryCreate(uri, location, out uri))
                    throw new InvalidDataException("GitHub 下载地址无效。");
            }
        }
        throw new IOException("GitHub 下载重定向次数过多。");
    }

    private static void CopyLimited(Stream source, Stream output, long limit)
    {
        byte[] buffer = new byte[32768];
        long bytes = 0;
        int count;
        while ((count = source.Read(buffer, 0, buffer.Length)) != 0)
        {
            bytes += count;
            if (bytes > limit)
                throw new InvalidDataException("下载或解压超过大小限制。");
            output.Write(buffer, 0, count);
        }
    }
}
