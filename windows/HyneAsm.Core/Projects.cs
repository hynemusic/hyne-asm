using System.Text.Json.Serialization;
using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>Searching Live sets from the quick search. Stored as an optional block in the config.</summary>
public sealed record ProjectSettings : IJsonOnDeserialized
{
    /// <summary>Subfolders are included.</summary>
    public List<string> Folders { get; set; } = new();
    /// <summary>What to type in the empty quick search to switch to projects; empty = off.</summary>
    public string Trigger { get; set; } = "  ";
    public bool ShowBackups { get; set; }
    /// <summary>Opens the quick search right in the projects; empty = off (the default).</summary>
    public List<KeyCombo> Keys { get; set; } = new();

    void IJsonOnDeserialized.OnDeserialized()
    {
        Folders ??= new();
        Trigger ??= "  ";
        Keys ??= new();
        SwiftJson.RejectNullElements(nameof(ProjectSettings), Folders);
        SwiftJson.RejectNullElements(nameof(ProjectSettings), Keys);
    }

    /// <summary>The trigger with its spaces made visible.</summary>
    [JsonIgnore] public string TriggerLabel => Trigger.Replace(' ', '␣');

    /// <summary>Only letters or digits: plugins that start with them can't be typed any more.</summary>
    [JsonIgnore] public bool TriggerHidesPlugins => Trigger.Length > 0 && Text.Characters(Trigger).All(Text.IsLetterOrNumber);

    public bool Equals(ProjectSettings? o) => o is not null && ValueEquality.Lists(Folders, o.Folders) && Trigger == o.Trigger &&
        ShowBackups == o.ShowBackups && ValueEquality.Lists(Keys, o.Keys);
    public override int GetHashCode() => HashCode.Combine(ValueEquality.Hash(Folders), Trigger, ShowBackups, ValueEquality.Hash(Keys));
}

/// <summary>One set file (.als) in the user's project folders. <paramref name="Name"/>: file name without ".als";
/// <paramref name="IsBackup"/>: in one of the "Backup" folders Live makes.</summary>
public sealed record LiveSet(string Path, string Name, string Project, DateTime Changed, bool IsBackup);

/// <summary>Whether a folder can be added to the list; the texts are entries of the list.</summary>
public abstract record FolderCheck
{
    public sealed record New : FolderCheck;
    public sealed record AlreadyIn(string Folder) : FolderCheck;
    /// <summary>The new folder is around these.</summary>
    public sealed record Contains(IReadOnlyList<string> Folders) : FolderCheck;
}

public static class Projects
{
    static readonly StringComparison PathCase = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;

    public static FolderCheck Check(string folder, IReadOnlyList<string> folders)
    {
        var path = Real(folder);
        var known = folders.Select(f => (Entry: f, Path: Real(f))).ToList();
        foreach (var k in known) if (IsInside(path, k.Path)) return new FolderCheck.AlreadyIn(k.Entry);
        var inside = known.Where(k => IsInside(k.Path, path)).Select(k => k.Entry).ToList();
        return inside.Count == 0 ? new FolderCheck.New() : new FolderCheck.Contains(inside);
    }

    /// <summary>Every set in the folders, each file once, plus the folders that can't be read right now (drive not
    /// connected). Hidden files and folders are skipped, links inside the folders aren't followed.</summary>
    public static (List<LiveSet> Sets, List<string> Unreachable) Scan(IReadOnlyList<string> folders)
    {
        var sets = new List<LiveSet>();
        var unreachable = new List<string>();
        var seen = new HashSet<string>(StringComparer.FromComparison(PathCase));
        foreach (var folder in folders)
        {
            var root = new DirectoryInfo(Real(folder));
            if (Entries(root) is not { } first) { unreachable.Add(folder); continue; }
            var open = new Stack<(FileSystemInfo[] Entries, DirectoryInfo Folder, string[] Inner)>();
            open.Push((first, root, Array.Empty<string>()));
            while (open.Count > 0)
            {
                var (entries, at, inner) = open.Pop();
                foreach (var e in entries)
                {
                    if (e.Name.StartsWith('.') || e.Attributes.HasFlag(FileAttributes.Hidden) || IsLink(e)) continue;
                    if (e is DirectoryInfo d)
                    {
                        if (Entries(d) is { } more) open.Push((more, d, inner.Append(d.Name).ToArray()));
                        continue;
                    }
                    if (!e.Extension.Equals(".als", StringComparison.OrdinalIgnoreCase) || !seen.Add(e.FullName)) continue;
                    // Folders below the one in the list; a folder the user picked themself is never "a backup".
                    var project = inner.LastOrDefault(f => f.EndsWith(" project", StringComparison.OrdinalIgnoreCase));
                    for (var f = at; project == null && f != null; f = f.Parent) if (!IsBackup(f.Name)) project = f.Name;
                    sets.Add(new LiveSet(e.FullName, Path.GetFileNameWithoutExtension(e.Name), project ?? "", e.LastWriteTimeUtc, inner.Any(IsBackup)));
                }
            }
        }
        return (sets, unreachable);
    }

    static FileSystemInfo[]? Entries(DirectoryInfo folder)
    {
        try { return folder.GetFileSystemInfos(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException) { return null; }
    }

    /// <summary>A link or junction. Files kept in the cloud also carry the flag, but lead nowhere else.</summary>
    static bool IsLink(FileSystemInfo e) => e.Attributes.HasFlag(FileAttributes.ReparsePoint) && e.LinkTarget != null;

    static bool IsBackup(string folder) => folder.Equals("backup", StringComparison.OrdinalIgnoreCase);

    static bool IsInside(string path, string folder) =>
        path.Equals(folder, PathCase) || path.StartsWith(Path.EndsInDirectorySeparator(folder) ? folder : folder + Path.DirectorySeparatorChar, PathCase);

    /// <summary>The path without links, ".." and a trailing slash. Every part can be a link, not only the last,
    /// and a link can lead behind another one (<paramref name="depth"/> ends circles).</summary>
    static string Real(string path, int depth = 0)
    {
        try
        {
            var full = Path.GetFullPath(path);
            var at = Path.GetPathRoot(full) ?? "";
            foreach (var part in full[at.Length..].Split(new[] { Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar }, StringSplitOptions.RemoveEmptyEntries))
            {
                at = Path.Combine(at, part);
                try { if (depth < 8 && new DirectoryInfo(at).ResolveLinkTarget(returnFinalTarget: true)?.FullName is { } target) at = Real(target, depth + 1); }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            }
            return Path.TrimEndingDirectorySeparator(at);
        }
        catch (Exception e) when (e is ArgumentException or NotSupportedException or PathTooLongException) { return path; }
    }
}

/// <summary>The sets prepared for searching (built once per reading, then used for every typed letter).</summary>
public sealed class ProjectIndex
{
    public const int MaxResults = 30;

    /// <summary>Newest first.</summary>
    public IReadOnlyList<LiveSet> Sets { get; }
    readonly SearchMatcher.Prepared[] names;
    /// <summary>Name and project folder together, for words from both.</summary>
    readonly SearchMatcher.Prepared[] both;
    readonly HashSet<string> repeated;

    public ProjectIndex(IEnumerable<LiveSet>? sets = null)
    {
        Sets = (sets ?? Array.Empty<LiveSet>()).OrderByDescending(s => s.Changed).ThenBy(s => s.Path, StringComparer.Ordinal).ToList();
        names = Sets.Select(s => new SearchMatcher.Prepared(s.Name)).ToArray();
        both = Sets.Select(s => new SearchMatcher.Prepared(s.Name + " " + s.Project)).ToArray();
        repeated = Sets.GroupBy(s => Text.Normalize(s.Name)).Where(g => g.Count() > 1).Select(g => g.Key).ToHashSet();
    }

    /// <summary>Hits in the name first, then in the project folder; equal ones newest first.</summary>
    public List<LiveSet> Search(string text, bool showBackups)
    {
        var shown = Enumerable.Range(0, Sets.Count).Where(i => showBackups || !Sets[i].IsBackup);
        if (string.IsNullOrWhiteSpace(text)) return shown.Take(MaxResults).Select(i => Sets[i]).ToList();
        var query = new SearchMatcher.Prepared(text);
        return shown.Select(i => (Index: i, Score: SearchMatcher.Score(names[i], query) is { } s ? 1000 + s : SearchMatcher.Score(both[i], query)))
            .Where(h => h.Score != null).OrderByDescending(h => h.Score).ThenBy(h => h.Index)
            .Take(MaxResults).Select(h => Sets[h.Index]).ToList();
    }

    /// <summary>Another set has the same name: show where this one is.</summary>
    public bool NeedsPath(LiveSet set) => repeated.Contains(Text.Normalize(set.Name));
}

public sealed partial record LauncherConfig
{
    /// <summary><see cref="Projects"/> with its defaults filled in: a copy when nothing is stored, so assign it back after a change.</summary>
    [JsonIgnore]
    public ProjectSettings ProjectSettings
    {
        get => Projects ?? new ProjectSettings();
        set => Projects = value == new ProjectSettings() ? null : value;
    }

    public bool IsSearchProjectsShortcut(ushort keyCode, ModifierSet modifiers) => ProjectSettings.Keys.Contains(new KeyCombo(keyCode, modifiers));
}
