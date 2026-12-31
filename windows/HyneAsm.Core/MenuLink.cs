using System.IO.Compression;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>A menu somebody shared, read from a link.</summary>
public sealed record SharedMenu(string Name, List<Category> Categories)
{
    /// <summary>Names of plugins and presets that aren't installed here, each once.</summary>
    public List<string> Missing(EntryResolver.Index items)
    {
        var seen = new HashSet<string>(Text.Canonical);
        return Categories.SelectMany(c => c.Entries).SelectMany(e => e.Children ?? new List<Entry> { e })
            .SelectMany(e => e.Chain?.Select(s => new Entry(s)).ToList() ?? new List<Entry> { e })
            .Where(e => IsMissing(e, items) && seen.Add(e.Name)).Select(e => e.Name).ToList();
    }

    public static bool IsMissing(Entry e, EntryResolver.Index items) =>
        e.Chain is { } chain ? chain.Any(s => items.Resolve(new Entry(s)) == null)
        : !e.IsFolder && !e.IsSeparator && e.Action == null && items.Resolve(e) == null;

    /// <summary>The categories with the plugins of this computer, and ids of their own.</summary>
    public List<Category> Resolved(EntryResolver.Index items)
    {
        Entry Own(Entry source)
        {
            var e = SwiftJson.Clone(source);
            e.Id = Guid.NewGuid();
            e.Children = source.Children?.Select(Own).ToList();
            e.Chain = source.Chain?.Select(s => items.Resolve(new Entry(s)) ?? s).ToList();
            if (e.IsFolder || e.IsSeparator || e.Chain != null || e.Action != null || items.Resolve(e) is not { } item) return e;
            e.Uri = item.Uri;
            e.Path = item.Path.ToList();
            return e;
        }
        return Categories.Select(c => c with { Id = Guid.NewGuid(), Entries = c.Entries.Select(Own).ToList(), TrackTypes = c.TrackTypes?.ToList() }).ToList();
    }
}

/// <summary>Not a (complete) menu link.</summary>
public sealed class NotAMenuLinkException : Exception
{
    public override string Message => Loc.T("Das ist kein vollständiger HYNE-ASM-Menülink. Kopiere ihn noch einmal ganz.",
        "This isn't a complete HYNE ASM menu link. Copy the whole link again.");
}

/// <summary>A menu inside a link. Nothing is uploaded: the page behind the link only sees what is after "#" in the browser
/// and hands it to the app. The content is short-keyed JSON, deflated, in URL-safe Base64.</summary>
public static class MenuLink
{
    public const string Page = "https://hynemusic.github.io/hyne-asm/menu/";
    /// <summary>Discord cuts longer messages.</summary>
    public const int ComfortableLength = 2000;
    const int MaxRead = 60_000;

    public static string Url(string name, IReadOnlyList<Category> categories)
    {
        using var packed = new MemoryStream();
        using (var deflate = new DeflateStream(packed, CompressionLevel.SmallestSize, leaveOpen: true))
            deflate.Write(Encoding.UTF8.GetBytes(Payload(name, categories)));
        return Page + "#" + Convert.ToBase64String(packed.ToArray()).Replace('+', '-').Replace('/', '_').TrimEnd('=');
    }

    /// <summary>Reads the web link, the app's own link, or just the data in them.</summary>
    public static SharedMenu Read(string text)
    {
        var data = text.Trim().Trim('<', '>').Trim();
        foreach (var mark in new[] { "#", "?d=" })
            if (data.IndexOf(mark, StringComparison.Ordinal) is var at and >= 0) data = data[(at + mark.Length)..];
        if (data.Length is 0 or > MaxRead || !data.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_' or '+' or '/')) throw new NotAMenuLinkException();
        data = data.Replace('-', '+').Replace('_', '/');
        try
        {
            using var deflate = new DeflateStream(new MemoryStream(Convert.FromBase64String(data.PadRight((data.Length + 3) / 4 * 4, '='))), CompressionMode.Decompress);
            using var json = new MemoryStream();
            deflate.CopyTo(json);
            var menu = SwiftJson.Deserialize<Packed>(SwiftJson.DecodeUtf8(json.ToArray()));
            if (menu.V != 1 || menu.C.Count == 0) throw new NotAMenuLinkException();
            return new SharedMenu(menu.N, menu.C.Select(c => c.ToCategory()).ToList());
        }
        catch (Exception e) when (e is FormatException or InvalidDataException or JsonException or DecoderFallbackException or ArgumentException)
        {
            throw new NotAMenuLinkException();
        }
    }

    internal static string Payload(string name, IReadOnlyList<Category> categories) =>
        SwiftJson.Serialize(new Packed { V = 1, N = name, C = categories.Select(PackedCategory.Of).ToList() }).Replace("\\/", "/");

    // MARK: Short form (what is empty or the default is left out). Properties in alphabetical order, as Swift writes them.

    sealed class Packed : IJsonOnDeserialized
    {
        [JsonRequired] public List<PackedCategory> C { get; set; } = new();
        [JsonRequired] public string N { get; set; } = "";
        [JsonRequired] public int V { get; set; }
        void IJsonOnDeserialized.OnDeserialized() { SwiftJson.RejectNull("menu", C, N); SwiftJson.RejectNullElements("menu", C); }
    }

    sealed class PackedCategory : IJsonOnDeserialized
    {
        public string? C { get; set; }
        [JsonRequired] public List<PackedEntry> E { get; set; } = new();
        public bool? F { get; set; }
        public string? I { get; set; }
        [JsonRequired] public string N { get; set; } = "";
        public List<TrackType>? T { get; set; }
        void IJsonOnDeserialized.OnDeserialized() { SwiftJson.RejectNull("category", E, N); SwiftJson.RejectNullElements("category", E); }

        public static PackedCategory Of(Category c) => new()
        {
            N = c.Name, E = c.Entries.Select(PackedEntry.Of).ToList(), F = c.IsFavorites ? true : null, I = Icon(c.IconID), C = Color(c.ColorID), T = c.TrackTypes,
        };

        public Category ToCategory() => new(N, F == true, E.Select(e => e.ToEntry()).ToList()) { IconID = Icon(I), ColorID = Color(C), TrackTypes = T };
    }

    sealed class PackedItem : IJsonOnDeserialized
    {
        [JsonRequired] public string N { get; set; } = "";
        public List<string>? P { get; set; }
        public ItemSource? S { get; set; }
        public string? X { get; set; }
        void IJsonOnDeserialized.OnDeserialized() { SwiftJson.RejectNull("item", N); SwiftJson.RejectNullElements("item", P); }

        public static PackedItem Of(string name, ItemSource source, IReadOnlyList<string> path, string? format = null) => new()
        {
            N = name, S = source == ItemSource.Plugins ? null : source,
            // The folders of own presets are nobody else's business.
            P = path.Count == 0 || source is ItemSource.UserLibrary or ItemSource.UserFolders ? null : path.ToList(), X = format,
        };

        public PluginItem ToItem() => new("", N, S ?? ItemSource.Plugins, P ?? new List<string>(), X);
    }

    sealed class PackedEntry : IJsonOnDeserialized
    {
        public LiveAction? A { get; set; }
        public string? C { get; set; }
        public string? D { get; set; }
        /// <summary>Chain.</summary>
        public List<PackedItem>? H { get; set; }
        public string? I { get; set; }
        /// <summary>Folder contents.</summary>
        public List<PackedEntry>? K { get; set; }
        /// <summary>Separator line.</summary>
        public bool? L { get; set; }
        [JsonRequired] public string N { get; set; } = "";
        public List<string>? P { get; set; }
        public ItemSource? S { get; set; }
        public TrackTemplate? T { get; set; }
        void IJsonOnDeserialized.OnDeserialized() { SwiftJson.RejectNull("entry", N); SwiftJson.RejectNullElements("entry", H, K, P); }

        public static PackedEntry Of(Entry e)
        {
            var item = PackedItem.Of(e.Name, e.Source, e.Path);
            return new PackedEntry
            {
                N = item.N, S = item.S, P = item.P, I = e.IconID == IconCatalog.DefaultID ? null : Icon(e.IconID), D = e.DisplayName, C = Color(e.ColorID),
                K = e.Children?.Select(Of).ToList(), H = e.Chain?.Select(s => PackedItem.Of(s.Name, s.Source, s.Path, s.Format)).ToList(),
                A = e.Action, L = e.IsSeparator ? true : null, T = e.Track,
            };
        }

        public Entry ToEntry()
        {
            var chain = H?.Select(s => s.ToItem()).ToList();
            return new Entry(new PackedItem { N = N, S = S, P = P }.ToItem(), Icon(I) ?? IconCatalog.DefaultID)
            {
                DisplayName = D, ColorID = Color(C), Action = A, Separator = L, Chain = chain, Track = chain == null ? null : T,
                // Folders hold no folders.
                Children = K?.Select(k => k.ToEntry()).Where(k => !k.IsFolder).ToList(),
            };
        }
    }

    /// <summary>Only what every copy of the app has: no icons and colours of the user's own.</summary>
    static string? Icon(string? id) => id != null && IconCatalog.AllIDs.Contains(id) ? id : null;
    static string? Color(string? id) => id == ColorPalette.NoneID || ColorPalette.All.Any(c => c.Id == id) ? id : null;
}

public sealed partial record LauncherConfig
{
    /// <summary>Adds the shared categories below the own ones; nothing that is there changes.</summary>
    public void Add(SharedMenu menu, EntryResolver.Index items)
    {
        foreach (var c in menu.Resolved(items))
        {
            if (c.IsFavorites && menu.Name.Length > 0) c.Name = $"{c.Name} ({menu.Name})";
            c.IsFavorites = false;
            c.TrackTypes = null;
            var name = c.Name;
            for (var n = 2; Categories.Any(x => Text.Equal(Text.Lower(x.Name), Text.Lower(c.Name))); n++) c.Name = $"{name} {n}";
            Categories.Add(c);
        }
    }

    public void ReplaceMenu(SharedMenu menu, EntryResolver.Index items) => RestoreMenu(menu.Resolved(items));
}
