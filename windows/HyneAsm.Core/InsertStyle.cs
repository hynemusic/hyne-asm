using System.Text.Json;
using System.Text.Json.Serialization;
using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>What happens to a device right after it was inserted. Both are off unless the user ticked them.</summary>
[JsonConverter(typeof(Reader))]
public sealed record InsertStyle
{
    /// <summary>Folds the device in Live's device view.</summary>
    public bool Fold { get; init; }
    /// <summary>Closes the plugin window Live opens for it.</summary>
    public bool KeepClosed { get; init; }

    public InsertStyle(bool fold = false, bool keepClosed = false) { Fold = fold; KeepClosed = keepClosed; }

    [JsonIgnore] public bool IsEmpty => !Fold && !KeepClosed;

    public InsertStyle Union(InsertStyle? o) => new(Fold || o is { Fold: true }, KeepClosed || o is { KeepClosed: true });

    /// <summary>The tick as stored: nothing when it is empty.</summary>
    [JsonIgnore] internal InsertStyle? Stored => IsEmpty ? null : this;

    /// <summary>One tick per chain step as stored: nothing when all are empty, filled up when some are missing.</summary>
    internal static List<InsertStyle>? StoredSteps(IReadOnlyList<InsertStyle>? styles, int count)
    {
        var padded = Pad(styles, count);
        return padded.All(s => s.IsEmpty) ? null : padded;
    }

    internal static List<InsertStyle> Pad(IReadOnlyList<InsertStyle>? styles, int count) =>
        Enumerable.Range(0, count).Select(i => styles != null && i < styles.Count ? styles[i] : new InsertStyle()).ToList();

    /// <summary>Never fails: a damaged tick is no tick, and the menu it sits in still loads.</summary>
    sealed class Reader : JsonConverter<InsertStyle>
    {
        public override InsertStyle Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions o)
        {
            using var doc = JsonDocument.ParseValue(ref reader);
            bool Flag(string key) => doc.RootElement.ValueKind == JsonValueKind.Object
                && doc.RootElement.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.True;
            return new InsertStyle(Flag("fold"), Flag("keepClosed"));
        }

        public override void Write(Utf8JsonWriter writer, InsertStyle value, JsonSerializerOptions o)
        {
            writer.WriteStartObject();
            writer.WriteBoolean("fold", value.Fold);
            writer.WriteBoolean("keepClosed", value.KeepClosed);
            writer.WriteEndObject();
        }
    }
}

public enum StyledKind { Plugin, Category, Folder, Chain }

/// <summary>Something with a tick, for the "Folded &amp; Closed" list in the settings. <c>Key</c>: a plugin's usage key;
/// <c>Id</c>: the category, folder or chain; <c>CategoryID</c>: where a chain is. A chain's style is its steps' together.</summary>
public sealed record StyledItem(StyledKind Kind, string Title, InsertStyle Style, string Key = "", Guid Id = default, Guid CategoryID = default);

/// <summary>The steps of a chain while it is being edited: a tick stays with its step.</summary>
public sealed class ChainDraft
{
    readonly List<PluginItem> steps;
    readonly List<InsertStyle> styles;

    public IReadOnlyList<PluginItem> Steps => steps;
    public IReadOnlyList<InsertStyle> Styles => styles;

    public ChainDraft(IEnumerable<PluginItem>? steps = null, IReadOnlyList<InsertStyle>? styles = null)
    {
        this.steps = (steps ?? Array.Empty<PluginItem>()).ToList();
        this.styles = InsertStyle.Pad(styles, this.steps.Count);
    }

    public void SetStyle(int index, InsertStyle style) => styles[index] = style;

    public void Append(PluginItem item)
    {
        steps.Add(item);
        styles.Add(new InsertStyle());
    }

    public void Remove(int index)
    {
        if (index < 0 || index >= steps.Count) return;
        steps.RemoveAt(index);
        styles.RemoveAt(index);
    }

    public void Move(int index, int offset)
    {
        var to = index + offset;
        if (index < 0 || index >= steps.Count || to < 0 || to >= steps.Count) return;
        (steps[index], steps[to]) = (steps[to], steps[index]);
        (styles[index], styles[to]) = (styles[to], styles[index]);
    }
}

public sealed partial record LauncherConfig
{
    /// <summary>The plugin's own tick (shared by its formats).</summary>
    public InsertStyle InsertStyleOf(string usageKey) =>
        InsertStyles != null && InsertStyles.TryGetValue(usageKey, out var s) && s != null ? s : new InsertStyle();

    /// <summary>The plugin's own tick, looked up by the address in Live's browser.</summary>
    public InsertStyle InsertStyleOf(string uri, SearchIndex index) => InsertStyles == null ? new InsertStyle()
        : InsertStyleOf(index.UsageKeyOf(uri, ItemSource.Plugins)).Union(InsertStyleOf(index.UsageKeyOf(uri, ItemSource.LivePresets)));

    public void SetInsertStyle(InsertStyle style, IEnumerable<string> usageKeys)
    {
        var all = new Dictionary<string, InsertStyle>(InsertStyles ?? new());
        foreach (var key in usageKeys.Where(k => k.Length > 0))
            if (style.Stored is { } s) all[key] = s; else all.Remove(key);
        InsertStyles = all.Count == 0 ? null : all;
    }

    public void SetInsertStyle(InsertStyle style, Guid folderOrCategory)
    {
        foreach (var c in Categories)
        {
            if (c.Id == folderOrCategory) c.InsertStyle = style.Stored;
            foreach (var e in c.Entries.Where(e => e.Id == folderOrCategory)) e.InsertStyle = style.Stored;
        }
    }

    /// <summary>What to do with each device the row inserts, in order: the plugin's own tick, plus the ones of the place
    /// it was picked from and of its chain step (see <see cref="PanelRow"/>).</summary>
    public List<InsertStyle> InsertStylesFor(PanelRow row, SearchIndex index) =>
        (row.Chain ?? new[] { row.Uri }).Select((uri, i) => InsertStyleOf(uri, index).Union(row.PlaceStyle)
            .Union(i < row.StepStyles.Count ? row.StepStyles[i] : null)).ToList();

    /// <summary>Everything with a tick: plugins by name, then the menu from top to bottom.</summary>
    public List<StyledItem> StyledItems(SearchIndex index)
    {
        var result = (InsertStyles ?? new()).Select(p => new StyledItem(StyledKind.Plugin, index.GlobalRow(p.Key)?.Title ?? UsageStats.ReadableName(p.Key), p.Value, Key: p.Key))
            .OrderBy(i => Text.Lower(i.Title), StringComparer.Ordinal).ThenBy(i => i.Title, StringComparer.Ordinal).ToList();
        foreach (var category in Categories)
        {
            if (category.InsertStyle?.Stored is { } cs) result.Add(new StyledItem(StyledKind.Category, category.Name, cs, Id: category.Id));
            foreach (var entry in category.Entries)
            {
                if (entry.IsFolder && entry.InsertStyle?.Stored is { } fs)
                    result.Add(new StyledItem(StyledKind.Folder, entry.Title, fs, Id: entry.Id));
                foreach (var e in (entry.Children ?? new()).Prepend(entry))
                    if (e.ChainStyles?.Aggregate(new InsertStyle(), (a, b) => a.Union(b)).Stored is { } steps)
                        result.Add(new StyledItem(StyledKind.Chain, e.Title, steps, Id: e.Id, CategoryID: category.Id));
            }
        }
        return result;
    }
}

public enum StyleTick { Fold, KeepClosed }

/// <summary>What a tick in a menu applies to: a plugin (all its formats) or a folder / category.</summary>
/// <param name="HasWindow">Live's own devices have no window to keep closed, and presets don't tell which plugin's window opens.</param>
public sealed record StyleTarget(string? UsageKey, Guid? PlaceID, bool HasWindow)
{
    public static StyleTarget Place(Guid id) => new(null, id, true);

    public static StyleTarget Item(PluginItem item, SearchIndex index) =>
        new(index.UsageKeyOf(item.Uri, item.Source), null, item.Source == ItemSource.Plugins);

    /// <summary>Separator lines, Live actions and chains have no tick of their own and are left out.</summary>
    public static List<StyleTarget> Of(IEnumerable<Entry> entries, SearchIndex index) => entries
        .Where(e => e.IsFolder || (!e.IsSeparator && e.Action == null && e.Chain == null))
        .Select(e => e.IsFolder ? Place(e.Id)
            : Item(index.Resolver.Resolve(e) ?? new PluginItem(e.Uri, e.Name, e.Source, e.Path), index)).ToList();
}

public sealed partial record LauncherConfig
{
    /// <summary>On when everything it can apply to has it.</summary>
    public bool HasInsertStyle(StyleTick tick, IReadOnlyList<StyleTarget> targets)
    {
        var all = Relevant(tick, targets).ToList();
        return all.Count > 0 && all.All(t => StyleOf(t) is var s && (tick == StyleTick.Fold ? s.Fold : s.KeepClosed));
    }

    /// <summary>Sets one of the two ticks and leaves the other as it is.</summary>
    public void SetInsertStyle(StyleTick tick, bool on, IReadOnlyList<StyleTarget> targets)
    {
        foreach (var target in Relevant(tick, targets).ToList())
        {
            var style = StyleOf(target);
            style = tick == StyleTick.Fold ? style with { Fold = on } : style with { KeepClosed = on };
            if (target.PlaceID is { } id) SetInsertStyle(style, id); else SetInsertStyle(style, new[] { target.UsageKey ?? "" });
        }
    }

    static IEnumerable<StyleTarget> Relevant(StyleTick tick, IReadOnlyList<StyleTarget> targets) =>
        tick == StyleTick.KeepClosed ? targets.Where(t => t.HasWindow) : targets;

    InsertStyle StyleOf(StyleTarget target) => target.PlaceID is { } id
        ? Categories.FirstOrDefault(c => c.Id == id)?.InsertStyle
            ?? Categories.SelectMany(c => c.Entries).FirstOrDefault(e => e.Id == id)?.InsertStyle ?? new InsertStyle()
        : InsertStyleOf(target.UsageKey ?? "");
}
