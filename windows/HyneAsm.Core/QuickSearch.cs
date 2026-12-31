namespace HyneAsm.Core;

public sealed record QuickResult(PanelRow Row, string? Place);

/// <summary>The quick search: every category (and folder) first, then all installed plugins, ranked by match quality
/// and insert count. With nothing typed it offers the most used plugins (or Favorites when nothing is used yet).</summary>
public sealed class QuickSearch
{
    public const int MaxResults = 30;
    public const int MaxSuggestions = 8;

    sealed record Local(PanelRow Row, string Place, SearchMatcher.Prepared Prepared, SearchMatcher.Prepared? Vendor, int Order);

    readonly List<Local> local = new();
    readonly SearchIndex index;
    readonly List<QuickResult> favorites;
    readonly IReadOnlyDictionary<string, int> usage;
    readonly List<SearchRule> rules;
    readonly List<SearchAlias> aliases;

    /// <summary>Builds the index on the spot (tests, one-off use).</summary>
    public QuickSearch(LauncherConfig config, IReadOnlyList<PluginItem> items, IReadOnlyDictionary<string, int> usage)
        : this(config, new SearchIndex(items, config), usage) { }

    public QuickSearch(LauncherConfig config, SearchIndex index, IReadOnlyDictionary<string, int> usage)
    {
        // Swift's dictionary finds canonically equal keys.
        this.usage = new Dictionary<string, int>(usage.GroupBy(p => p.Key, Text.Canonical).Select(g => g.Last()), Text.Canonical);
        this.index = index;
        rules = config.SearchRules.ToList();
        aliases = config.SearchAliases.ToList();

        PanelRow Row(Entry e)
        {
            if (PanelRow.Special(e, index, config.ColorID(e)) is { } special) return special;
            var resolved = index.Resolver.Resolve(e);
            var uri = resolved?.Uri ?? e.Uri;
            return new PanelRow
            {
                Uri = uri, Name = e.Name, Source = e.Source, Path = resolved?.Path ?? e.Path.ToArray(), IconID = e.IconID,
                Title = e.Title, IsAvailable = resolved != null,
                UsageKey = index.UsageKeyOf(uri, e.Source), ColorID = config.ColorID(e),
            };
        }

        var seen = new HashSet<string>(Text.Canonical);
        foreach (var category in config.Categories)
        {
            foreach (var e in category.Entries)
            {
                IEnumerable<(Entry Entry, string Place)> filed = e.IsFolder
                    ? (e.Children ?? new()).Select(c => (c, $"{category.Name} / {e.Title}"))
                    : new[] { (e, category.Name) };
                foreach (var (entry, place) in filed)
                {
                    if (entry.IsSeparator) continue;
                    var r = Row(entry);
                    if (!seen.Add(r.UsageKey)) continue;
                    local.Add(new Local(r, place, new SearchMatcher.Prepared(r.Title), index.Vendor(r), local.Count));
                }
            }
        }
        var favoritesCategory = config.Categories.FirstOrDefault(c => c.IsFavorites);
        favorites = (favoritesCategory?.Entries ?? new()).Where(e => !e.IsFolder && !e.IsSeparator).Take(MaxSuggestions)
            .Select(e => new QuickResult(Row(e), favoritesCategory?.Name)).ToList();
    }

    int Uses(PanelRow r) => usage.TryGetValue(r.UsageKey, out var n) ? n : 0;

    public List<QuickResult> Results(string query)
    {
        if (Text.TrimWhitespaces(query).Length == 0) return Suggestions();
        // A short form ("c1" → "console 1") leads with the hits for what it stands for, then the plain hits.
        if (SearchTuning.Expand(query, aliases) is not { } expanded) return Hits(query);
        var lead = Hits(expanded);
        var shown = new HashSet<string>(lead.Select(r => r.Row.UsageKey), Text.Canonical);
        return lead.Concat(Hits(query).Where(r => !shown.Contains(r.Row.UsageKey))).Take(MaxResults).ToList();
    }

    List<QuickResult> Hits(string query)
    {
        var q = new SearchMatcher.Prepared(query);
        var tags = SearchVocabulary.Icons(query);
        // Ranking: match quality (name > typo > kind), then the user's insert count, then how well known it is.
        var localHits = local
            .Select(l => (L: l, Score: SearchMatcher.Score(l.Prepared, q, l.Row.IconID, tags, l.Vendor)))
            .Where(x => x.Score != null)
            .OrderByDescending(x => x.Score!.Value)
            .ThenByDescending(x => Uses(x.L.Row))
            .ThenByDescending(x => Popularity.Score(x.L.Row.Title))
            .ThenBy(x => x.L.Order)
            .Select(x => new QuickResult(x.L.Row, x.L.Place))
            .ToList();
        var shown = new HashSet<string>(localHits.Select(h => h.Row.UsageKey), Text.Canonical);
        var rule = SearchTuning.Rule(query, rules);
        // Without a rule nothing is hidden or moved: no more hits than fit are needed.
        var globalHits = index.GlobalHits(q, tags, shown, Uses, rule == null ? MaxResults : int.MaxValue).Select(r => new QuickResult(r, null));
        // The user's search rules: hidden results go, pinned ones lead (even if their name doesn't match).
        var shaped = SearchTuning.Apply(localHits.Concat(globalHits).ToList(), r => r.Row.UsageKey, rule, key =>
        {
            var l = local.FirstOrDefault(x => Text.Equal(x.Row.UsageKey, key));
            if (l != null) return new QuickResult(l.Row, l.Place);
            return index.GlobalRow(key) is { } row ? new QuickResult(row, null) : null;
        });
        return shaped.Take(MaxResults).ToList();
    }

    /// <summary>Most used plugins first; without any history, the Favorites.</summary>
    List<QuickResult> Suggestions()
    {
        var byUse = local.Select(l => (Row: l.Row, Place: (string?)l.Place))
            .Concat(index.GlobalRows.Select(r => (Row: r, Place: (string?)null)))
            .Where(x => Uses(x.Row) > 0);
        var seen = new HashSet<string>(Text.Canonical);
        var ranked = byUse.OrderByDescending(x => Uses(x.Row))
            .Where(x => seen.Add(x.Row.UsageKey))
            .Take(MaxSuggestions)
            .Select(x => new QuickResult(x.Row, x.Place))
            .ToList();
        return ranked.Count == 0 ? favorites : ranked;
    }
}

/// <summary>What the quick search looks through.</summary>
public enum QuickSearchMode { Plugins, Projects }

/// <summary>Typing and keys of the quick search window.</summary>
public sealed class QuickSearchState
{
    readonly QuickSearch search;
    TextInput input = new();
    public string Query => input.Text;
    /// <summary>Select-all selected the whole query (drawn highlighted; the next key replaces it).</summary>
    public bool IsQuerySelected => input.IsAllSelected;
    /// <summary>Where the text cursor stands, in characters from the start.</summary>
    public int Cursor => input.Cursor;
    public int Highlighted { get; private set; }
    public List<QuickResult> Results { get; private set; }

    ProjectIndex projects;
    readonly ProjectSettings settings;
    public QuickSearchMode Mode { get; private set; }
    /// <summary>The sets found while <see cref="Mode"/> is Projects.</summary>
    public List<LiveSet> SetResults { get; private set; } = new();

    public QuickSearchState(QuickSearch search, ProjectIndex? projects = null, ProjectSettings? settings = null, QuickSearchMode mode = QuickSearchMode.Plugins)
    {
        this.search = search;
        this.projects = projects ?? new();
        this.settings = settings ?? new();
        Mode = mode;
        Results = search.Results("");
        Refresh();
    }

    /// <summary>Projects are searched, but no folder is set up yet.</summary>
    public bool NeedsProjectFolder => Mode == QuickSearchMode.Projects && settings.Folders.Count == 0;

    /// <summary>What to type to get to the projects, for the empty field.</summary>
    public string? Hint => Mode == QuickSearchMode.Plugins && Query.Length == 0 && settings.Trigger.Length > 0
        ? settings.TriggerLabel : null;

    public bool NeedsPath(LiveSet set) => projects.NeedsPath(set);

    /// <summary>The folders were read again while the window is open.</summary>
    public void Update(ProjectIndex projects)
    {
        this.projects = projects;
        Refresh();
        Highlighted = Math.Min(Highlighted, Math.Max(Count - 1, 0));
    }

    int Count => Mode == QuickSearchMode.Plugins ? Results.Count : SetResults.Count;

    void Refresh()
    {
        if (Mode == QuickSearchMode.Plugins) Results = search.Results(Query);
        else SetResults = settings.Folders.Count == 0 ? new() : projects.Search(Query, settings.ShowBackups);
    }

    void Go(QuickSearchMode mode)
    {
        Mode = mode;
        input = new();
        Highlighted = 0;
        Refresh();
    }

    /// <summary>Only typing can complete the trigger, and only when nothing else is in the field.</summary>
    bool CompletesTrigger(PanelKey key) => key.Kind is PanelKeyKind.Character or PanelKeyKind.Digit &&
        Mode == QuickSearchMode.Plugins && settings.Trigger.Length > 0 && Text.Equal(Query, settings.Trigger);

    public PanelAction Handle(PanelKey key)
    {
        switch (key.Kind)
        {
            case PanelKeyKind.Down:
                input.Deselect();
                Highlighted = Math.Min(Highlighted + 1, Math.Max(Count - 1, 0));
                break;
            case PanelKeyKind.Up:
                input.Deselect();
                Highlighted = Math.Max(Highlighted - 1, 0);
                break;
            case PanelKeyKind.ReturnKey when Mode == QuickSearchMode.Projects:
                if (NeedsProjectFolder) return PanelAction.ChooseProjectFolder;
                return Highlighted < SetResults.Count ? PanelAction.OpenSet(SetResults[Highlighted]) : PanelAction.None;
            case PanelKeyKind.Backspace when Mode == QuickSearchMode.Projects && Query.Length == 0:
                Go(QuickSearchMode.Plugins);
                break;
            case PanelKeyKind.ReturnKey:
                if (Highlighted < 0 || Highlighted >= Results.Count || !Results[Highlighted].Row.IsAvailable) return PanelAction.None;
                return PanelAction.Insert(Results[Highlighted].Row);
            case PanelKeyKind.Escape: return PanelAction.Close;
            case PanelKeyKind.Tab: break;
            default:
                var before = Query;
                if (input.Apply(key) && !Text.Equal(Query, before))
                {
                    if (CompletesTrigger(key)) { Go(QuickSearchMode.Projects); break; }
                    Refresh();
                    Highlighted = 0;
                }
                break;
        }
        return PanelAction.None;
    }

    /// <summary>A click into the query text.</summary>
    public void PlaceCursor(int position) => input.PlaceCursor(position);

    public void Highlight(int index)
    {
        if (index >= 0 && index < Count) Highlighted = index;
    }
}
