using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>Live's item list, cached in catalog-cache.json so the panel has items before Live answers.
/// The list comes from the bridge (<see cref="BridgeClient.ListItems"/>), or from any list function (tests).
/// <para>Threading: Swift's catalog is <c>@MainActor</c>; this one is not. <see cref="Refresh"/> continues on a thread-pool
/// thread (<c>ConfigureAwait(false)</c>), so <see cref="Items"/>/<see cref="Index"/> are replaced and
/// <see cref="ItemsChanged"/> is raised there, not on the UI thread. Each property is swapped as a whole (readers never see
/// a half-built list); the UI (Plan 2) marshals the event to its dispatcher before redrawing.</para></summary>
public sealed class PluginCatalog
{
    public IReadOnlyList<PluginItem> Items { get; private set; } = Array.Empty<PluginItem>();
    /// <summary>Built once per plugin list; use it to resolve entries while drawing.</summary>
    public EntryResolver.Index Index { get; private set; } = new(Array.Empty<PluginItem>());
    /// <summary>Raised when <see cref="Items"/> changed (Swift's <c>@Published</c>), on whichever thread made the change:
    /// the caller's for <see cref="LoadCache"/>, a thread-pool thread for <see cref="Refresh"/>.</summary>
    public event EventHandler? ItemsChanged;

    readonly string cachePath;
    readonly Func<bool, Task<List<PluginItem>>> listItems;
    readonly Func<bool, Task<List<PluginItem>>>? listLivePresets;
    readonly object gate = new();
    volatile bool showsLivePresets = true;

    /// <summary>The list from Live, through the bridge client (as in Swift).</summary>
    public PluginCatalog(string cachePath, BridgeClient client) : this(cachePath, rescan => client.ListItems(rescan), rescan => client.ListLivePresets(rescan)) { }

    /// <summary><paramref name="listItems"/>(rescan) returns the current list or throws.</summary>
    public PluginCatalog(string cachePath, Func<bool, Task<List<PluginItem>>> listItems,
                         Func<bool, Task<List<PluginItem>>>? listLivePresets = null)
    {
        this.cachePath = cachePath;
        this.listItems = listItems;
        this.listLivePresets = listLivePresets;
    }

    public static string DefaultCachePath => Path.Combine(Path.GetDirectoryName(ConfigStore.DefaultPath)!, "catalog-cache.json");

    /// <summary>A missing or unreadable cache leaves the items as they are.</summary>
    public void LoadCache()
    {
        List<PluginItem> cached;
        try { cached = SwiftJson.Deserialize<List<PluginItem>>(SwiftJson.DecodeUtf8(File.ReadAllBytes(cachePath))); }
        catch (Exception e) when (e is not OutOfMemoryException) { return; }
        SetItems(showsLivePresets ? cached : cached.Where(i => i.Source != ItemSource.LivePresets).ToList());
    }

    /// <summary>Whether Live's own presets belong in the list. Switched off, they go at once and Live isn't asked for them.</summary>
    public bool ShowsLivePresets
    {
        get => showsLivePresets;
        set
        {
            showsLivePresets = value;
            if (!value) Store(items => items.Where(i => i.Source != ItemSource.LivePresets));
        }
    }

    /// <summary>Reads Live's own presets, which takes Live a while; the rest of the list is untouched. On failure the current
    /// ones are kept, except with a script that doesn't know them: it couldn't insert them either.</summary>
    public async Task RefreshLivePresets(bool rescan = false)
    {
        if (!showsLivePresets || listLivePresets == null) return;
        var fresh = new List<PluginItem>();
        try { fresh = (await listLivePresets(rescan).ConfigureAwait(false)).Where(i => i.Source == ItemSource.LivePresets).ToList(); }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.Remote && e.Message.Contains("unknown_cmd")) { }
        // Switched off meanwhile: Store runs, but adds nothing.
        Store(items => items.Where(i => i.Source != ItemSource.LivePresets).Concat(showsLivePresets ? fresh : new List<PluginItem>()));
    }

    /// <summary>Everything but Live's own presets. On failure the current items are kept (the error is passed on). <paramref name="rescan"/>: Live walks its
    /// browser again (new plugins, new presets). An unchanged list causes no change event and no cache write.</summary>
    public async Task Refresh(bool rescan = false)
    {
        var own = await listItems(rescan).ConfigureAwait(false);
        Store(items => own.Concat(items.Where(i => i.Source == ItemSource.LivePresets)));
    }

    /// <summary>Replaces the list with what <paramref name="change"/> makes of the current one. Locked: the two lists arrive
    /// on different threads. The change event is raised outside the lock.</summary>
    void Store(Func<IReadOnlyList<PluginItem>, IEnumerable<PluginItem>> change)
    {
        lock (gate)
        {
            var fresh = change(Items).ToList();
            if (fresh.SequenceEqual(Items)) return;
            Items = fresh;
            Index = new EntryResolver.Index(fresh);
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(cachePath))!);
                AtomicFile.WriteText(cachePath, SwiftJson.Serialize(Items));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
        ItemsChanged?.Invoke(this, EventArgs.Empty);
    }

    void SetItems(List<PluginItem> items)
    {
        Items = items.ToList();
        Index = new EntryResolver.Index(Items);
        ItemsChanged?.Invoke(this, EventArgs.Empty);
    }
}
