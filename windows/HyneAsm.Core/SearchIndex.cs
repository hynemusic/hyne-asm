namespace HyneAsm.Core;

/// <summary>What searching needs from Live's plugin list, worked out once and shared by the panel and the quick search.
/// Rebuilt only when the plugin list or the menu changes — not on every double-right-click or quick search. The costly part
/// (<see cref="ListIndex"/>) depends on the plugin list alone and is kept, so a changed menu only takes a new round of
/// colours.</summary>
public sealed class SearchIndex
{
    public EntryResolver.Index Resolver { get; }
    /// <summary>uri → usage key (all formats of a plugin share one key).</summary>
    public IReadOnlyDictionary<string, string> UsageKey { get; }
    /// <summary>One row per plugin in its best format, alphabetical (Live's own presets after everything else), icon guessed, colour resolved, marked as a global hit.</summary>
    public IReadOnlyList<PanelRow> GlobalRows { get; }
    public IReadOnlyList<SearchMatcher.Prepared> GlobalPrepared { get; }
    /// <summary>Manufacturer per global row (the device for Live's own presets); null for Live's devices, own presets and VST2 plugins that don't name theirs.</summary>
    public IReadOnlyList<SearchMatcher.Prepared?> GlobalVendors { get; }
    /// <summary><c>Popularity.Score</c> per global row (tie-break after the user's own counts).</summary>
    public IReadOnlyList<int> GlobalPopularity { get; }
    readonly ListIndex list;

    public SearchIndex(IReadOnlyList<PluginItem> items, LauncherConfig config, IReadOnlySet<string>? newURIs = null)
    {
        list = ListIndex.Of(items);
        Resolver = list.Resolver;
        UsageKey = list.UsageKey;
        var isNew = newURIs is { Count: > 0 } ? new HashSet<string>(newURIs, Text.Canonical) : null;
        var rows = new PanelRow[list.Rows.Length];
        for (var i = 0; i < rows.Length; i++)
        {
            var item = list.Items[i];
            var color = config.ColorID(item);
            var fresh = isNew?.Contains(item.Uri) == true;
            rows[i] = color == null && !fresh ? list.Rows[i] : list.Rows[i] with { ColorID = color, IsNew = fresh };
        }
        GlobalRows = rows;
        GlobalPrepared = list.Prepared;
        GlobalVendors = list.RowVendors;
        GlobalPopularity = list.Popularities;
    }

    /// <summary>The manufacturer of a menu row, for the search.</summary>
    public SearchMatcher.Prepared? Vendor(PanelRow row) => list.Vendor(row);

    /// <summary>The whole list's hits for a search, best first: match quality, then <paramref name="uses"/>, then how well known
    /// it is, then alphabetical. Live's own presets come after all others and are found by name or device, not by kind ("comp").</summary>
    internal List<PanelRow> GlobalHits(SearchMatcher.Prepared query, IReadOnlySet<string> tags, IReadOnlySet<string> shown,
        Func<PanelRow, int> uses, int limit = int.MaxValue)
    {
        var hits = new List<Hit>();
        for (var i = 0; i < GlobalRows.Count; i++)
        {
            var r = GlobalRows[i];
            var isLivePreset = r.Source == ItemSource.LivePresets;
            if (SearchMatcher.Score(GlobalPrepared[i], query, r.IconID, isLivePreset ? NoTags : tags, GlobalVendors[i]) is not { } score) continue;
            if (shown.Count > 0 && shown.Contains(r.UsageKey)) continue;
            hits.Add(new Hit(i, isLivePreset, score, uses(r), GlobalPopularity[i]));
        }
        hits.Sort(static (a, b) =>
            a.IsLivePreset != b.IsLivePreset ? a.IsLivePreset.CompareTo(b.IsLivePreset)
            : a.Score != b.Score ? b.Score.CompareTo(a.Score)
            : a.Uses != b.Uses ? b.Uses.CompareTo(a.Uses)
            : a.Popularity != b.Popularity ? b.Popularity.CompareTo(a.Popularity)
            : a.Index.CompareTo(b.Index));
        var result = new List<PanelRow>(Math.Min(limit, hits.Count));
        for (var i = 0; i < hits.Count && i < limit; i++) result.Add(GlobalRows[hits[i].Index]);
        return result;
    }

    readonly record struct Hit(int Index, bool IsLivePreset, int Score, int Uses, int Popularity);

    static readonly HashSet<string> NoTags = new();

    /// <summary>The usage key of a menu entry's item; Live's presets have one even while they are hidden from the list.</summary>
    public string UsageKeyOf(string uri, ItemSource source) =>
        UsageKey.TryGetValue(uri, out var key) ? key : source == ItemSource.LivePresets && uri.Length > 0 ? "preset|" + uri : uri;

    public IReadOnlyList<PluginItem> Alternatives(string key) =>
        list.Alternatives.TryGetValue(key, out var others) ? others : Array.Empty<PluginItem>();

    public PanelRow? GlobalRow(string key) => list.RowIndexByKey.TryGetValue(key, out var i) ? GlobalRows[i] : null;
}

/// <summary>The part of the search index that only depends on the plugin list: merged formats, order, icons, names ready for
/// matching.</summary>
sealed class ListIndex
{
    readonly PluginItem[] source;
    public readonly EntryResolver.Index Resolver;
    public readonly Dictionary<string, string> UsageKey;
    public readonly Dictionary<string, List<PluginItem>> Alternatives = new(Text.Canonical);
    /// <summary>The preferred item of every row.</summary>
    public readonly PluginItem[] Items;
    /// <summary>Without colours and NEW marks.</summary>
    public readonly PanelRow[] Rows;
    public readonly SearchMatcher.Prepared[] Prepared;
    readonly List<string> vendors;
    readonly Dictionary<string, SearchMatcher.Prepared> vendorPrepared = new(Text.Canonical);
    public readonly SearchMatcher.Prepared?[] RowVendors;
    public readonly int[] Popularities;
    public readonly Dictionary<string, int> RowIndexByKey;

    static volatile ListIndex? last;

    /// <summary>The one for this list, built once.</summary>
    public static ListIndex Of(IReadOnlyList<PluginItem> items)
    {
        if (last is { } known && known.source.Length == items.Count && known.source.SequenceEqual(items)) return known;
        return last = new ListIndex(items.ToArray());
    }

    ListIndex(PluginItem[] items)
    {
        source = items;
        Resolver = new EntryResolver.Index(items);
        var naming = new PluginVariants.Keys(items);
        var keys = Array.ConvertAll(items, naming.Key);
        UsageKey = new Dictionary<string, string>(items.Length, Text.Canonical);
        for (var i = 0; i < items.Length; i++) UsageKey[items[i].Uri] = keys[i];
        var groups = PluginVariants.Collapse(items, keys);
        foreach (var (key, g) in groups) if (g.Variants.Count > 1) Alternatives[key] = g.Variants.Skip(1).ToList();
        // Merged Mono/Stereo versions show the plain name ("REDD17"); a single version keeps its full name.
        var sorted = groups
            .Select(g => (g.Key, Item: g.Group.Preferred, Title: g.Group.Variants.Count == 1 || g.Group.Channels.Count == 0
                ? g.Group.Preferred.Name : PluginVariants.Channel(g.Group.Preferred.Name).Base))
            .OrderBy(e => e.Item.Source == ItemSource.LivePresets)
            .ThenBy(e => e.Title, Comparer<string>.Create(Text.LocalizedCaseInsensitiveCompare))
            .ToArray();
        Items = Array.ConvertAll(sorted, e => e.Item);
        Rows = Array.ConvertAll(sorted, e => new PanelRow
        {
            Uri = e.Item.Uri, Name = e.Item.Name, Source = e.Item.Source, Path = e.Item.Path,
            IconID = IconGuesser.Guess(e.Item), Title = e.Title, IsAvailable = true, IsGlobal = true, UsageKey = e.Key,
        });
        Prepared = Array.ConvertAll(Rows, r => new SearchMatcher.Prepared(r.Title));
        vendors = PluginGrouping.KnownVendors(items);
        foreach (var v in vendors) vendorPrepared[v] = new SearchMatcher.Prepared(v);
        RowVendors = Array.ConvertAll(Rows, Vendor);
        Popularities = Array.ConvertAll(Rows, r => Popularity.Score(r.Title));
        RowIndexByKey = new Dictionary<string, int>(Rows.Length, Text.Canonical);
        for (var i = 0; i < Rows.Length; i++) RowIndexByKey.TryAdd(Rows[i].UsageKey, i);
    }

    public SearchMatcher.Prepared? Vendor(PanelRow row)
    {
        if (row.Uri.Length == 0) return null;
        var item = new PluginItem(row.Uri, row.Name, row.Source, row.Path);
        return PluginGrouping.SearchVendor(item, vendors) is { } v ? vendorPrepared.GetValueOrDefault(v) ?? new SearchMatcher.Prepared(v) : null;
    }
}
