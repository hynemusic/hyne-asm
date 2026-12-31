namespace HyneAsm.Core;

/// <summary>Picks the plugin windows Live opened for devices inserted with "Keep Plugin Window Closed". A window that
/// can't be matched for certain stays open.</summary>
public static class NewWindows
{
    public sealed record Window(string Id, string Title);
    public sealed record Item(string Name, bool KeepClosed);

    /// <summary>Ids of the windows to close now; <paramref name="before"/> = windows that were open before inserting,
    /// never returned. Live titles a plugin window "Plugin/Track".</summary>
    public static List<string> ToClose(IReadOnlySet<string> before, IEnumerable<Window> now, IReadOnlyList<Item> inserted) =>
        now.Where(w => !before.Contains(w.Id) && TickedName(w, inserted) != null).Select(w => w.Id).ToList();

    /// <summary>The inserted plugin the window belongs to, when all of that name have the tick.</summary>
    static string? TickedName(Window window, IReadOnlyList<Item> inserted)
    {
        var items = inserted.Where(i => i.Name.Length > 0).Select(i => (Name: Text.Lower(i.Name), i.KeepClosed)).ToList();
        var title = Text.Lower(window.Title);
        var matches = items.Where(i => title == i.Name || title.StartsWith(i.Name + "/", StringComparison.Ordinal)).ToList();
        // "Diva (x64)/Bass": the name with something added to it.
        if (matches.Count == 0) matches = items.Where(i => title.StartsWith(i.Name + " (", StringComparison.Ordinal)).ToList();
        return matches.Count > 0 && matches.All(i => i.KeepClosed) ? matches[0].Name : null;
    }

    /// <summary>Counts along while the windows come: every ticked plugin closes one window (on all tracks: one per track),
    /// so the same plugin opened by hand afterwards stays open.</summary>
    public sealed class Closing
    {
        readonly IReadOnlyList<Item> inserted;
        readonly bool allTracks;
        /// <summary>What was closed so far, by plugin name (on all tracks: by window title).</summary>
        readonly Dictionary<string, int> used = new();

        public Closing(IReadOnlyList<Item> inserted, bool allTracks) { this.inserted = inserted; this.allTracks = allTracks; }

        public List<Window> Next(IReadOnlySet<string> before, IEnumerable<Window> now)
        {
            var taken = new Dictionary<string, int>(used);
            return now.Where(w =>
            {
                if (before.Contains(w.Id) || TickedName(w, inserted) is not { } name) return false;
                var key = Key(w, name);
                if (taken.GetValueOrDefault(key) >= Count(name)) return false;
                taken[key] = taken.GetValueOrDefault(key) + 1;
                return true;
            }).ToList();
        }

        public void Closed(Window window)
        {
            if (TickedName(window, inserted) is { } name) used[Key(window, name)] = used.GetValueOrDefault(Key(window, name)) + 1;
        }

        /// <summary>Nothing more to wait for. Never on all tracks: the app doesn't know how many there are.</summary>
        public bool IsDone => !allTracks && inserted.All(i => !i.KeepClosed || used.GetValueOrDefault(Text.Lower(i.Name)) >= Count(Text.Lower(i.Name)));

        string Key(Window window, string name) => allTracks ? Text.Lower(window.Title) : name;
        int Count(string name) => inserted.Count(i => Text.Lower(i.Name) == name);
    }

    /// <summary>The plugin's name in Live's browser.</summary>
    public static string NameOf(this SearchIndex index, string uri) =>
        index.Resolver.Resolve(new Entry(new PluginItem(uri, "", ItemSource.Plugins, Array.Empty<string>())))?.Name ?? "";
}
