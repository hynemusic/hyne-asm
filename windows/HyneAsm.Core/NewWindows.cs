namespace HyneAsm.Core;

/// <summary>Picks the plugin windows Live opened for devices inserted with "Keep Plugin Window Closed". A window that
/// can't be matched for certain stays open.</summary>
public static class NewWindows
{
    public sealed record Window(string Id, string Title);
    public sealed record Item(string Name, bool KeepClosed);

    /// <summary>Ids of the windows to close now; <paramref name="before"/> = windows that were open before inserting,
    /// never returned. Live titles a plugin window "Plugin/Track".</summary>
    public static List<string> ToClose(IReadOnlySet<string> before, IEnumerable<Window> now, IReadOnlyList<Item> inserted)
    {
        var items = inserted.Where(i => i.Name.Length > 0).Select(i => (Name: Text.Lower(i.Name), i.KeepClosed)).ToList();
        return now.Where(w =>
        {
            if (before.Contains(w.Id)) return false;
            var title = Text.Lower(w.Title);
            var matches = items.Where(i => title == i.Name || title.StartsWith(i.Name + "/", StringComparison.Ordinal)).ToList();
            // "Diva (x64)/Bass": the name with something added to it.
            if (matches.Count == 0) matches = items.Where(i => title.StartsWith(i.Name + " (", StringComparison.Ordinal)).ToList();
            return matches.Count > 0 && matches.All(i => i.KeepClosed);
        }).Select(w => w.Id).ToList();
    }

    /// <summary>The plugin's name in Live's browser.</summary>
    public static string NameOf(this SearchIndex index, string uri) =>
        index.Resolver.Resolve(new Entry(new PluginItem(uri, "", ItemSource.Plugins, Array.Empty<string>())))?.Name ?? "";
}
