using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>A newer version on GitHub, ready to download.</summary>
/// <param name="Notes">What's new, one line each.</param>
/// <param name="Sha256">Checksum GitHub worked out when the file was uploaded.</param>
public sealed record AppUpdate(string Version, IReadOnlyList<string> Notes, Uri Download, string FileName, string Sha256, long Size, Uri Page);

public enum UpdatePlatform { Mac, Windows }

/// <summary>Finds newer versions in GitHub's list of releases.</summary>
public static class Updates
{
    /// <summary>The newest releases (Mac and Windows have their own, so both are in the list).</summary>
    public static readonly Uri List = new("https://api.github.com/repos/hynemusic/hyne-asm/releases?per_page=30");
    public const string Downloads = "https://github.com/hynemusic/hyne-asm/releases/download/";

    sealed class Release : IJsonOnDeserialized
    {
        [JsonRequired, JsonPropertyName("tag_name")] public string Tag { get; set; } = "";
        [JsonRequired] public bool Draft { get; set; }
        [JsonRequired] public bool Prerelease { get; set; }
        public string? Body { get; set; }
        [JsonRequired, JsonPropertyName("html_url")] public string Page { get; set; } = "";
        [JsonRequired] public List<Asset> Assets { get; set; } = new();
        void IJsonOnDeserialized.OnDeserialized() { SwiftJson.RejectNull("release", Tag, Page, Assets); SwiftJson.RejectNullElements("release", Assets); }
    }

    sealed class Asset : IJsonOnDeserialized
    {
        [JsonRequired] public string Name { get; set; } = "";
        [JsonRequired] public long Size { get; set; }
        public string? Digest { get; set; }
        [JsonRequired, JsonPropertyName("browser_download_url")] public string Url { get; set; } = "";
        void IJsonOnDeserialized.OnDeserialized() => SwiftJson.RejectNull("asset", Name, Url);
    }

    /// <summary>Null when there is nothing newer. Releases without a checksum, from another address or named differently are
    /// skipped. Throws <see cref="JsonException"/> when the text isn't a list of releases.</summary>
    public static AppUpdate? Newest(string json, UpdatePlatform platform, string current)
    {
        AppUpdate? best = null;
        foreach (var r in SwiftJson.Deserialize<List<Release>>(json))
        {
            var prefix = platform == UpdatePlatform.Mac ? "v" : "win-v";
            if (r.Draft || r.Prerelease || !r.Tag.StartsWith(prefix, StringComparison.Ordinal)) continue;
            var version = r.Tag[prefix.Length..];
            var file = platform == UpdatePlatform.Mac ? $"HYNE-ASM-{version}.zip" : $"HYNE-ASM-Windows-Setup-{version}.exe";
            if (!IsNewer(version, best?.Version ?? current)) continue;
            if (r.Assets.FirstOrDefault(a => a.Name == file) is not { Digest: { } digest } asset || !digest.StartsWith("sha256:", StringComparison.Ordinal) ||
                asset.Url != Downloads + r.Tag + "/" + file || !Uri.TryCreate(r.Page, UriKind.Absolute, out var page)) continue;
            var sum = digest[7..].ToLowerInvariant();
            if (sum.Length != 64 || !sum.All(char.IsAsciiHexDigitLower)) continue;
            best = new AppUpdate(version, NotesIn(r.Body ?? ""), new Uri(asset.Url), file, sum, asset.Size, page);
        }
        return best;
    }

    /// <summary>"1.10.0" is newer than "1.9.9". False when one of them isn't a version.</summary>
    public static bool IsNewer(string a, string b) =>
        Numbers(a) is { } x && Numbers(b) is { } y && x.CompareTo(y) > 0;

    static (long, long, long)? Numbers(string version)
    {
        var parts = version.Split('.');
        if (parts.Length != 3 || !parts.All(p => p.Length > 0 && p.All(char.IsAsciiDigit))) return null;
        return long.TryParse(parts[0], out var a) && long.TryParse(parts[1], out var b) && long.TryParse(parts[2], out var c) ? (a, b, c) : null;
    }

    /// <summary>The list under "What's new" in the release's text.</summary>
    static List<string> NotesIn(string body)
    {
        var inside = false;
        var notes = new List<string>();
        foreach (var line in body.Split('\n').Select(l => l.Trim()))
        {
            if (line.StartsWith('#')) { inside = line.Contains("what's new", StringComparison.OrdinalIgnoreCase); continue; }
            if (inside && (line.StartsWith("- ", StringComparison.Ordinal) || line.StartsWith("* ", StringComparison.Ordinal))) notes.Add(line[2..]);
        }
        return notes;
    }

    public static string Sha256(Stream data) => Convert.ToHexString(SHA256.HashData(data)).ToLowerInvariant();
}

public sealed partial record LauncherConfig
{
    /// <summary>Look for updates once a day; on unless switched off (only then it is in the file).</summary>
    [JsonIgnore]
    public bool ChecksForUpdates { get => UpdateCheck ?? true; set => UpdateCheck = value ? null : false; }
}
