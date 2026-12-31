using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>One row of the panel or the quick search.</summary>
public sealed record PanelRow
{
    public string Uri { get; init; } = "";
    public string Name { get; init; } = "";
    public ItemSource Source { get; init; }
    public IReadOnlyList<string> Path { get; init; } = Array.Empty<string>();
    public string IconID { get; init; } = "";
    public string Title { get; init; } = "";
    public bool IsAvailable { get; init; }
    /// <summary>Set for folder rows: activating them opens the folder instead of inserting.</summary>
    public Guid? FolderID { get; init; }
    public int ChildCount { get; init; }
    /// <summary>A search hit from the whole plugin list, shown after the category's own hits.</summary>
    public bool IsGlobal { get; init; }
    /// <summary>Counts inserts per plugin (shared by its formats).</summary>
    public string UsageKey { get; init; } = "";
    /// <summary>Color label (<c>ColorPalette</c> id), already resolved against the color rules.</summary>
    public string? ColorID { get; init; }
    /// <summary>A chain: the URIs to insert, in order.</summary>
    public IReadOnlyList<string>? Chain { get; init; }
    /// <summary>A track template: creates this track for the chain.</summary>
    public TrackTemplate? Track { get; init; }
    /// <summary>A Live action to run instead of inserting.</summary>
    public LiveAction? Action { get; init; }
    /// <summary>Not yet filed or inserted, first seen recently.</summary>
    public bool IsNew { get; init; }
    /// <summary>A separator line (title = its text, may be empty): never picked, highlighted or inserted.</summary>
    public bool IsSeparator { get; init; }
    /// <summary>Ticks of the category and folder this row is picked from; empty for search hits.</summary>
    public InsertStyle PlaceStyle { get; init; } = new();
    /// <summary>A chain: the ticks of its steps.</summary>
    public IReadOnlyList<InsertStyle> StepStyles { get; init; } = Array.Empty<InsertStyle>();

    /// <summary>Row for a separator, chain or Live action entry; null for plugins and folders.</summary>
    internal static PanelRow? Special(Entry e, SearchIndex index, string? colorID)
    {
        if (e.IsSeparator)
            return new PanelRow
            {
                Uri = "", Name = e.Name, Source = e.Source, IconID = e.IconID, Title = e.Title, IsAvailable = false,
                UsageKey = "separator:" + e.Id.ToString().ToUpperInvariant(), IsSeparator = true,
            };
        if (e.Action != null)
            return new PanelRow
            {
                Uri = "", Name = e.Name, Source = e.Source, IconID = e.IconID, Title = e.Title, IsAvailable = true,
                UsageKey = "action|" + Text.Lower(e.Title), ColorID = colorID, Action = e.Action,
            };
        if (e.Chain is { } steps)
        {
            var uris = steps.Select(s => index.Resolver.Resolve(new Entry(s))?.Uri).ToList();
            return new PanelRow
            {
                Uri = "", Name = e.Name, Source = e.Source, IconID = e.IconID, Title = e.Title,
                IsAvailable = (e.Track != null || uris.Count > 0) && !uris.Contains(null), UsageKey = "chain|" + Text.Lower(e.Title),
                ColorID = colorID, Chain = uris.OfType<string>().ToList(), StepStyles = e.ChainStyles?.ToArray() ?? Array.Empty<InsertStyle>(),
                Track = e.Track,
            };
        }
        return null;
    }

    public bool Equals(PanelRow? o) => o is not null && Uri == o.Uri && Name == o.Name && Source == o.Source &&
        Path.SequenceEqual(o.Path) && IconID == o.IconID && Title == o.Title && IsAvailable == o.IsAvailable &&
        FolderID == o.FolderID && ChildCount == o.ChildCount && IsGlobal == o.IsGlobal && UsageKey == o.UsageKey &&
        ColorID == o.ColorID && (Chain is null ? o.Chain is null : o.Chain is not null && Chain.SequenceEqual(o.Chain)) &&
        Equals(Action, o.Action) && IsNew == o.IsNew && IsSeparator == o.IsSeparator &&
        PlaceStyle == o.PlaceStyle && StepStyles.SequenceEqual(o.StepStyles) && Equals(Track, o.Track);

    public override int GetHashCode() => HashCode.Combine(Uri, Title, UsageKey);
}

public enum PanelKeyKind
{
    Digit, Character, Backspace, Left, Right, Tab, Up, Down, ReturnKey, Escape, SelectAll, DeleteWord, DeleteToStart,
    /// <summary>From here on: moving the text cursor in the quick search and forward delete; the panel has none of these.</summary>
    WordLeft, WordRight, Home, End, DeleteForward,
}

/// <summary>A key the open panel / quick search reacts to (Swift <c>PanelKey</c>). <see cref="Character"/> is one Character (text element).</summary>
public readonly record struct PanelKey(PanelKeyKind Kind, int Digit = 0, string Character = "")
{
    public static PanelKey OfDigit(int d) => new(PanelKeyKind.Digit, d);
    public static PanelKey OfCharacter(string c) => new(PanelKeyKind.Character, 0, c);
    public static PanelKey Of(PanelKeyKind kind) => new(kind);
}

/// <summary><c>OpenSet</c> (open it in Live) and <c>ChooseProjectFolder</c> (none is set up yet) come from the quick search only.</summary>
public enum PanelActionKind { None, Close, Insert, OpenSet, ChooseProjectFolder }

/// <summary>What a key press asks the window to do (Swift <c>PanelAction</c>).</summary>
public sealed record PanelAction(PanelActionKind Kind, PanelRow? Row = null, LiveSet? Set = null)
{
    public static readonly PanelAction None = new(PanelActionKind.None);
    public static readonly PanelAction Close = new(PanelActionKind.Close);
    public static readonly PanelAction ChooseProjectFolder = new(PanelActionKind.ChooseProjectFolder);
    public static PanelAction Insert(PanelRow row) => new(PanelActionKind.Insert, row);
    public static PanelAction OpenSet(LiveSet set) => new(PanelActionKind.OpenSet, Set: set);
}

/// <summary>One tab per category. (An "All" tab drew every installed plugin at once and froze the panel;
/// typing searches all plugins instead.)</summary>
public abstract record PanelTab
{
    public sealed record Category(Guid Id, string Name) : PanelTab;
}

/// <summary>The open panel: tabs, the typed filter, the highlighted row, the open folder and the rows it shows.</summary>
public sealed class PanelState
{
    public const int MaxGlobalResults = 50;

    readonly LauncherConfig config;
    /// <summary>Shared, prebuilt view of the plugin list (see <see cref="SearchIndex"/>).</summary>
    readonly SearchIndex search;
    readonly Dictionary<string, int> usage;
    TextInput input = new();
    int selectedTab;
    Guid? openFolderID;

    public IReadOnlyList<PanelTab> Tabs { get; }
    public string Filter => input.Text;
    /// <summary>Select-all selected the whole filter (drawn highlighted; the next key replaces it).</summary>
    public bool IsFilterSelected => input.IsAllSelected;
    public int? Highlighted { get; private set; }
    /// <summary>What the panel shows (see <see cref="ComputeRows"/>). Kept, not recomputed on every read: with a search
    /// each computation ranks the whole plugin list.</summary>
    public IReadOnlyList<PanelRow> Rows { get; private set; }
    /// <summary>The panel's page on show and how many pads a page has: digit keys 1–9 pick from its first nine.</summary>
    public int Page { get; set; }
    public int PageSize { get; set; } = 9;
    /// <summary>How the pages are laid out; needed once separators break them up. Null = plain pages of <see cref="PageSize"/>.</summary>
    public PanelPage? PageShape { get; set; }
    /// <summary>Rows without the separator lines.</summary>
    public int EntryCount => Rows.Count(r => !r.IsSeparator);
    /// <summary>Where every row sits, separators included.</summary>
    public PanelLayout Layout => new(Rows.Select(r => r.IsSeparator), PageShape ?? new PanelPage(1, PageSize, true));

    public int SelectedTab
    {
        get => selectedTab;
        private set { if (value != selectedTab) { selectedTab = value; RefreshRows(); } }
    }

    /// <summary>The folder shown instead of the category's top level.</summary>
    public Guid? OpenFolderID
    {
        get => openFolderID;
        private set { if (value != openFolderID) { openFolderID = value; RefreshRows(); } }
    }

    public PanelState(LauncherConfig config, SearchIndex index, int selectedTab = 0, IReadOnlyDictionary<string, int>? usage = null)
    {
        // Swift's dictionary finds canonically equal keys.
        this.usage = new Dictionary<string, int>((usage ?? new Dictionary<string, int>()).GroupBy(p => p.Key, Text.Canonical)
            .Select(g => g.Last()), Text.Canonical);
        // A snapshot, as Swift copies the config: later edits to the app's config never reach an open panel.
        this.config = SwiftJson.Clone(config);
        if (this.config.CategoryPlacement == CategoryPlacement.Hidden) this.config = this.config.FavoritesOnly();
        search = index;
        Tabs = this.config.Categories.Select(c => (PanelTab)new PanelTab.Category(c.Id, c.Name)).ToList();
        this.selectedTab = Math.Min(Math.Max(selectedTab, 0), Tabs.Count - 1);
        Rows = ComputeRows();
    }

    /// <summary>Builds the index on the spot (tests, one-off use).</summary>
    public PanelState(LauncherConfig config, IReadOnlyList<PluginItem> items, int selectedTab = 0, IReadOnlyDictionary<string, int>? usage = null)
        : this(config, new SearchIndex(items, config), selectedTab, usage) { }

    void RefreshRows() => Rows = ComputeRows();

    /// <summary>Replaces the filter text; the rows follow when the text changes.</summary>
    void SetInput(TextInput next)
    {
        var before = input.Text;
        input = next;
        if (!Text.Equal(input.Text, before)) RefreshRows();
    }

    /// <summary>Without a filter: the category's top level (plugins and folders) or the open folder's plugins, in the
    /// user's order. With a filter: the category's hits (reaching into folders), then hits from all plugins —
    /// each ranked by match quality, then by how often the plugin was inserted.</summary>
    List<PanelRow> ComputeRows()
    {
        var entries = CategoryEntries;
        List<PanelRow> candidates;
        if (openFolderID is { } open && Filter.Length == 0) return FolderRows(open);
        if (openFolderID is { } folderID)
            candidates = (entries.FirstOrDefault(e => e.Id == folderID)?.Children ?? new()).Select(Row).ToList();
        else
            candidates = Filter.Length == 0 ? Placed(entries, null)
                : entries.SelectMany(e => e.IsFolder ? new[] { Row(e) }.Concat((e.Children ?? new()).Select(Row)) : new[] { Row(e) }).ToList();
        if (Filter.Length == 0) return candidates;
        candidates.RemoveAll(r => r.IsSeparator);
        // An abbreviation ("c1" → "console 1") leads with the hits for what it stands for, then the plain hits.
        if (SearchTuning.Expand(Filter, config.SearchAliases) is not { } expanded) return SearchRows(Filter, candidates);
        var lead = SearchRows(expanded, candidates);
        var shown = new HashSet<string>(lead.Select(r => r.UsageKey), Text.Canonical);
        return lead.Concat(SearchRows(Filter, candidates).Where(r => !shown.Contains(r.UsageKey))).ToList();
    }

    List<PanelRow> SearchRows(string filter, List<PanelRow> candidates)
    {
        var query = new SearchMatcher.Prepared(filter);
        var tags = SearchVocabulary.Icons(filter);
        var rule = SearchTuning.Rule(filter, config.SearchRules);
        var ranked = candidates
            .Select((r, i) => (Row: r, Score: SearchMatcher.Score(new SearchMatcher.Prepared(r.Title), query, r.IconID, tags, search.Vendor(r)), Index: i))
            .Where(x => x.Score != null)
            .OrderByDescending(x => x.Score!.Value)
            .ThenByDescending(x => Uses(x.Row))
            .ThenByDescending(x => Popularity.Score(x.Row.Title))
            .ThenBy(x => x.Index)
            .Select(x => x.Row)
            .ToList();
        // The user's search rules: hidden results go, pinned ones lead (in the category part and in "all plugins").
        var local = SearchTuning.Apply(ranked, r => r.UsageKey, rule);
        var excluded = new HashSet<string>(local.Select(r => r.UsageKey), Text.Canonical);
        if (rule != null) excluded.UnionWith(rule.Hidden);
        var global = SearchTuning.Apply(GlobalMatches(filter, excluded, MaxGlobalResults), r => r.UsageKey, rule,
            key => excluded.Contains(key) ? null : search.GlobalRow(key));
        return local.Concat(global).ToList();
    }

    int Uses(PanelRow row) => usage.TryGetValue(row.UsageKey, out var n) ? n : 0;

    /// <summary>Hits from every installed plugin (one row per plugin), plugins already shown left out.</summary>
    List<PanelRow> GlobalMatches(string filter, HashSet<string> shown, int? limit) =>
        search.GlobalHits(new SearchMatcher.Prepared(filter), SearchVocabulary.Icons(filter), shown, Uses, limit ?? int.MaxValue);

    /// <summary>The plugins of a folder in the current category, for the side list that opens on hover.</summary>
    public List<PanelRow> FolderRows(Guid folderID)
    {
        var folder = CategoryEntries.FirstOrDefault(e => e.Id == folderID);
        return Placed(folder?.Children ?? new(), folder);
    }

    /// <summary>Rows with the ticks of the place they are picked from. Search hits don't get them: they come from the search.</summary>
    List<PanelRow> Placed(IEnumerable<Entry> entries, Entry? folder)
    {
        var style = new InsertStyle().Union(CurrentCategory?.InsertStyle).Union(folder?.InsertStyle);
        return entries.Select(e => style.IsEmpty ? Row(e) : Row(e) with { PlaceStyle = style }).ToList();
    }

    public string? OpenFolderName => openFolderID is { } id ? CategoryEntries.FirstOrDefault(e => e.Id == id)?.Title : null;

    Category? CurrentCategory => selectedTab >= 0 && selectedTab < Tabs.Count && Tabs[selectedTab] is PanelTab.Category tab
        ? config.Categories.FirstOrDefault(c => c.Id == tab.Id) : null;

    List<Entry> CategoryEntries => CurrentCategory?.Entries ?? new();

    PanelRow Row(Entry e)
    {
        if (e.IsFolder)
            return new PanelRow
            {
                Uri = "", Name = e.Name, Source = e.Source, IconID = e.IconID, Title = e.Title, IsAvailable = true,
                FolderID = e.Id, ChildCount = e.Children?.Count(k => !k.IsSeparator) ?? 0, UsageKey = "folder:" + e.Id.ToString().ToUpperInvariant(),
                ColorID = config.ColorID(e),
            };
        if (PanelRow.Special(e, search, config.ColorID(e)) is { } special) return special;
        var resolved = search.Resolver.Resolve(e);
        var uri = resolved?.Uri ?? e.Uri;
        return new PanelRow
        {
            Uri = uri, Name = e.Name, Source = e.Source, Path = resolved?.Path ?? e.Path.ToArray(), IconID = e.IconID, Title = e.Title,
            IsAvailable = resolved != null, UsageKey = search.UsageKeyOf(uri, e.Source),
            ColorID = config.ColorID(e),
        };
    }

    public void SelectTab(int index)
    {
        SelectedTab = (index % Tabs.Count + Tabs.Count) % Tabs.Count;
        SetInput(new TextInput());
        Highlighted = null;
        OpenFolderID = null;
    }

    public void OpenFolder(Guid id)
    {
        OpenFolderID = id;
        SetInput(new TextInput());
        Highlighted = null;
    }

    public void CloseFolder()
    {
        OpenFolderID = null;
        SetInput(new TextInput());
        Highlighted = null;
    }

    public PanelAction Handle(PanelKey key)
    {
        switch (key.Kind)
        {
            case PanelKeyKind.Digit when Filter.Length == 0:
                if (key.Digit < 1 || key.Digit > 9 || key.Digit > PageSize) return PanelAction.None;
                if (!Rows.Any(r => r.IsSeparator)) return Insert(Page * PageSize + key.Digit - 1);
                return Layout.RowOfSlot(key.Digit - 1, Page) is { } picked ? Insert(picked) : PanelAction.None;
            case PanelKeyKind.Backspace when Filter.Length == 0 && openFolderID != null:
                CloseFolder();
                return PanelAction.None;
            case PanelKeyKind.Left:
                SelectTab(SelectedTab - 1);
                break;
            case PanelKeyKind.Right:
            case PanelKeyKind.Tab:
                SelectTab(SelectedTab + 1);
                break;
            case PanelKeyKind.Down:
                input.Deselect();
                for (var i = Highlighted + 1 ?? 0; i < Rows.Count; i++)
                    if (!Rows[i].IsSeparator) { Highlighted = i; break; }
                break;
            case PanelKeyKind.Up:
                input.Deselect();
                if (Highlighted is not { } u)
                {
                    for (var i = 0; i < Rows.Count; i++) if (!Rows[i].IsSeparator) { Highlighted = i; break; }
                    break;
                }
                for (var i = u - 1; i >= 0; i--) if (!Rows[i].IsSeparator) { Highlighted = i; break; }
                break;
            case PanelKeyKind.ReturnKey:
                if (Highlighted is { } h) return Insert(h);
                return Filter.Length == 0 ? PanelAction.None : Insert(0);
            case PanelKeyKind.Escape:
                if (openFolderID != null) { CloseFolder(); return PanelAction.None; }
                return PanelAction.Close;
            case PanelKeyKind.WordLeft: case PanelKeyKind.WordRight: case PanelKeyKind.Home: case PanelKeyKind.End:
            case PanelKeyKind.DeleteForward:
                break;   // the filter has no text cursor
            default:
                var before = input.Text;
                var handled = input.Apply(key);
                if (!Text.Equal(input.Text, before)) RefreshRows();
                if (handled) Highlighted = null;
                break;
        }
        return PanelAction.None;
    }

    /// <summary>Folder rows open; plugin rows insert.</summary>
    PanelAction Insert(int index)
    {
        var rows = Rows;
        if (index < 0 || index >= rows.Count || !rows[index].IsAvailable) return PanelAction.None;
        if (rows[index].FolderID is { } folder)
        {
            OpenFolder(folder);
            return PanelAction.None;
        }
        return PanelAction.Insert(rows[index]);
    }
}

public sealed partial record LauncherConfig
{
    /// <summary>The menu with categories switched off ("LES" style): only Favorites is in the panel, one long list whose
    /// folders open beside it. The other categories stay in Settings (greyed out) and are still found by the search.
    /// Works on a copy.</summary>
    public LauncherConfig FavoritesOnly()
    {
        var c = SwiftJson.Clone(this);
        if (c.Categories.FirstOrDefault(x => x.IsFavorites) is { } favorites) c.Categories = new List<Category> { favorites };
        return c;
    }
}
