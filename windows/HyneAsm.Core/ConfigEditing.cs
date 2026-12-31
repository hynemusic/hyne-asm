using System.Text.Json.Serialization;

namespace HyneAsm.Core;

/// <summary>Editing the menu: entries (top level or inside a folder), folders, categories, icons and names.</summary>
public sealed partial record LauncherConfig
{
    [JsonIgnore] public Guid FavoritesID => Categories.First(c => c.IsFavorites).Id;

    int? IndexOf(Guid categoryID)
    {
        var i = Categories.FindIndex(c => c.Id == categoryID);
        return i < 0 ? null : i;
    }

    // MARK: Entries (top level or inside a folder)

    /// <summary>Adds a plugin to the category, or into one of its folders. Ignored if that container already holds it.
    /// The icon is the one this plugin already has elsewhere, else a guess from its name.
    /// Returns the plugin's entry in that container, new or not (null: no such container).</summary>
    public Guid? AddEntry(PluginItem item, Guid categoryID, Guid? folder = null)
    {
        var icon = ExistingIcon(item.Name, item.Source) ?? IconGuesser.Guess(item);
        Guid? id = null;
        WithContainer(categoryID, folder, list =>
        {
            if (list.FirstOrDefault(e => !e.IsFolder && Text.Equal(e.Uri, item.Uri)) is { } there) { id = there.Id; return; }
            var entry = new Entry(item, icon);
            list.Add(entry);
            id = entry.Id;
        });
        return id;
    }

    /// <summary>Drag &amp; drop: puts plugins in front of <paramref name="anchor"/> (an entry of that container; null = at
    /// its end), in the given order. One the container already holds moves there.</summary>
    public void InsertEntries(IEnumerable<PluginItem> items, Guid categoryID, Guid? folder, Guid? anchor) =>
        Place(items.Select(i => AddEntry(i, categoryID, folder)).OfType<Guid>().ToList(), folder, anchor, categoryID);

    /// <summary>Moves entries of one container in front of <paramref name="anchor"/>, in the given order. An anchor that
    /// moves too stands for the next entry that stays.</summary>
    internal void Place(IReadOnlyList<Guid> ids, Guid? folder, Guid? anchor, Guid categoryID) => WithContainer(categoryID, folder, list =>
    {
        var moved = ids.ToHashSet();
        var moving = ids.Distinct().Select(id => list.FirstOrDefault(e => e.Id == id)).OfType<Entry>().ToList();
        var from = anchor is { } a ? list.FindIndex(e => e.Id == a) : -1;
        var stays = from < 0 ? null : list.Skip(from).FirstOrDefault(e => !moved.Contains(e.Id));
        list.RemoveAll(e => moved.Contains(e.Id));
        list.InsertRange(stays == null ? list.Count : list.FindIndex(e => e.Id == stays.Id), moving);
    });

    /// <summary>A separator line in front of <paramref name="anchor"/> (null = at the end); returns its entry id.</summary>
    public Guid AddSeparator(Guid categoryID, string name = "", Guid? folder = null, Guid? anchor = null)
    {
        var entry = Entry.SeparatorNamed(Text.TrimWhitespaces(name));
        WithContainer(categoryID, folder, list =>
        {
            var at = anchor is { } a ? list.FindIndex(e => e.Id == a) : -1;
            list.Insert(at < 0 ? list.Count : at, entry);
        });
        return entry.Id;
    }

    /// <summary>The text on a separator line; empty = a plain line.</summary>
    public void RenameSeparator(Guid id, Guid categoryID, string name) =>
        UpdateEntry(id, categoryID, e => { if (e.IsSeparator) e.Name = Text.TrimWhitespaces(name); });

    /// <summary>A chain of items inserted one after the other; returns its entry id.</summary>
    public Guid AddChain(string name, IReadOnlyList<PluginItem> steps, Guid categoryID, Guid? folder = null, IReadOnlyList<InsertStyle>? styles = null,
        TrackTemplate? track = null)
    {
        var entry = Entry.ChainNamed(name, steps.ToList(), track?.Kind.IconID() ?? "rack");
        entry.Track = track;
        entry.ChainStyles = InsertStyle.StoredSteps(styles, steps.Count);
        WithContainer(categoryID, folder, list => list.Add(entry));
        return entry.Id;
    }

    public void UpdateChain(Guid id, Guid categoryID, string name, IReadOnlyList<PluginItem> steps,
        IReadOnlyList<InsertStyle>? styles = null, TrackTemplate? track = null) => UpdateEntry(id, categoryID, e =>
    {
        e.Track = track;
        e.Name = name;
        e.DisplayName = null;
        e.Chain = steps.ToList();
        e.ChainStyles = InsertStyle.StoredSteps(styles, steps.Count);
    });

    /// <summary>New values for an action entry ("Tempo 120" → "Tempo 128"); a name the user typed stays.</summary>
    public void UpdateAction(Guid id, Guid categoryID, LiveAction action) => UpdateEntry(id, categoryID, e =>
    {
        e.Action = action;
        e.Name = action.Title;
    });

    /// <summary>A Live action; the same action with the same values only once per container.
    /// Returns its entry in that container, new or not.</summary>
    public Guid? AddAction(LiveAction action, Guid categoryID, Guid? folder = null)
    {
        Guid? id = null;
        WithContainer(categoryID, folder, list =>
        {
            if (list.FirstOrDefault(e => Equals(e.Action, action)) is { } there) { id = there.Id; return; }
            var entry = new Entry(action);
            list.Add(entry);
            id = entry.Id;
        });
        return id;
    }

    public Guid AddFolder(string name, Guid categoryID)
    {
        var folder = Entry.FolderNamed(name);
        WithContainer(categoryID, null, list => list.Add(folder));
        return folder.Id;
    }

    /// <summary>Removes a plugin or a whole folder, wherever it sits in the category.</summary>
    public void RemoveEntry(Guid entryID, Guid categoryID)
    {
        if (IndexOf(categoryID) is not { } c) return;
        Categories[c].Entries.RemoveAll(e => e.Id == entryID);
        foreach (var e in Categories[c].Entries.Where(e => e.IsFolder)) e.Children!.RemoveAll(k => k.Id == entryID);
    }

    /// <summary>Reorders within the category, or within one folder of it.</summary>
    public void MoveEntry(Guid categoryID, Guid? folder, int from, int to) => WithContainer(categoryID, folder, list =>
    {
        if (from < 0 || from >= list.Count || to < 0 || to >= list.Count) return;
        var e = list[from];
        list.RemoveAt(from);
        list.Insert(to, e);
    });

    /// <summary>Moves a plugin into a folder (appended) or, with null, out to the end of the category. Folders never nest.</summary>
    public void MoveEntry(Guid entryID, Guid? toFolder, Guid categoryID)
    {
        if (FindEntry(entryID, categoryID) is not { IsFolder: false } entry) return;
        if (toFolder is { } f && FindEntry(f, categoryID)?.IsFolder != true) return;
        RemoveEntry(entryID, categoryID);
        WithContainer(categoryID, toFolder, list => list.Add(entry));
    }

    public void RenameFolder(Guid folderID, Guid categoryID, string name)
    {
        var trimmed = Text.TrimWhitespaces(name);
        if (trimmed.Length == 0) return;
        UpdateEntry(folderID, categoryID, e => { if (e.IsFolder) e.Name = trimmed; });
    }

    /// <summary>Replaces the folder by its plugins, at the folder's position.</summary>
    public void DissolveFolder(Guid folderID, Guid categoryID)
    {
        if (IndexOf(categoryID) is not { } c) return;
        var entries = Categories[c].Entries;
        var f = entries.FindIndex(e => e.Id == folderID && e.IsFolder);
        if (f < 0) return;
        var children = entries[f].Children ?? new();
        entries.RemoveAt(f);
        entries.InsertRange(f, children);
    }

    public Entry? FindEntry(Guid id, Guid categoryID)
    {
        if (IndexOf(categoryID) is not { } c) return null;
        foreach (var e in Categories[c].Entries)
        {
            if (e.Id == id) return e;
            if (e.Children?.FirstOrDefault(k => k.Id == id) is { } hit) return hit;
        }
        return null;
    }

    // MARK: Categories

    public Guid AddCategory(string name)
    {
        var c = new Category(name);
        Categories.Add(c);
        return c.Id;
    }

    public void RenameCategory(Guid id, string name)
    {
        if (IndexOf(id) is { } c) Categories[c].Name = name;
    }

    public void DeleteCategory(Guid id) => Categories.RemoveAll(c => c.Id == id && !c.IsFavorites);

    /// <summary>Favorites always stays at index 0.</summary>
    public void MoveCategory(int from, int to)
    {
        if (from < 0 || from >= Categories.Count || from == 0 || to < 0 || to >= Categories.Count) return;
        var c = Categories[from];
        Categories.RemoveAt(from);
        Categories.Insert(Math.Max(1, to), c);
    }

    /// <summary>Drag &amp; drop: moves a category in front of <paramref name="anchor"/> (null = to the end). Favorites never
    /// moves and stays first.</summary>
    public void MoveCategory(Guid id, Guid? anchor)
    {
        if (id == anchor || IndexOf(id) is not { } from || Categories[from].IsFavorites) return;
        var c = Categories[from];
        Categories.RemoveAt(from);
        var to = (anchor is { } a ? IndexOf(a) : null) ?? Categories.Count;
        Categories.Insert(Math.Max(1, to), c);
    }

    // MARK: Category per kind of track

    /// <summary>Switches "opens on this kind of track" for a category; a kind belongs to one category at most.</summary>
    public void SetTrackType(TrackType type, Guid id, bool on)
    {
        if (IndexOf(id) is null) return;
        foreach (var c in Categories)
        {
            var types = (c.TrackTypes ?? new()).ToHashSet();
            if (c.Id == id && on) types.Add(type); else if (c.Id == id || on) types.Remove(type);
            c.TrackTypes = types.Count == 0 ? null : types.Order().ToList();
        }
    }

    /// <summary>The category that opens on this kind of track; null = none. With a category for MIDI tracks, those that already
    /// have an instrument open Favorites unless another category was chosen for them.</summary>
    public Category? CategoryFor(TrackType type)
    {
        if (Categories.Find(c => c.TrackTypes?.Contains(type) == true) is { } own) return own;
        return type == TrackType.MidiInstrument && CategoryFor(TrackType.Midi) != null ? Categories.Find(c => c.IsFavorites) : null;
    }

    public List<TrackType> TrackTypesOf(Guid id) => Enum.GetValues<TrackType>().Where(t => CategoryFor(t)?.Id == id).ToList();

    /// <summary>The category to open for the selected track; null = none is assigned, or categories are switched off.</summary>
    public int? CategoryIndex(TrackType? type)
    {
        if (type is not { } t || CategoryPlacement == CategoryPlacement.Hidden) return null;
        return CategoryFor(t) is { } c ? IndexOf(c.Id) : null;
    }

    // MARK: Icons & names

    /// <summary>Icons are per plugin: every entry with the same name and source (e.g. Pro-L 2 VST3 and AU) changes too,
    /// also inside folders. A folder's icon only changes that folder.</summary>
    public void SetIcon(string iconID, Guid entry, Guid categoryID)
    {
        if (FindEntry(entry, categoryID) is not { IsSeparator: false } target) return;
        if (target.IsFolder)
        {
            UpdateEntry(entry, categoryID, e => e.IconID = iconID);
            return;
        }
        foreach (var category in Categories)
            foreach (var e in category.Entries)
            {
                if (!e.IsFolder && SamePlugin(e, target)) e.IconID = iconID;
                foreach (var child in e.Children ?? new())
                    if (SamePlugin(child, target)) child.IconID = iconID;
            }
    }

    public void SetDisplayName(string? name, Guid entry, Guid categoryID)
    {
        var trimmed = name == null ? null : Text.TrimWhitespaces(name);
        UpdateEntry(entry, categoryID, e => e.DisplayName = string.IsNullOrEmpty(trimmed) ? null : trimmed);
    }

    /// <summary>Every plugin entry, including those inside folders (separator lines left out).</summary>
    [JsonIgnore] public List<Entry> AllPluginEntries => Categories.SelectMany(c => c.Entries.SelectMany(e => e.Children ?? new List<Entry> { e }))
        .Where(e => !e.IsSeparator).ToList();

    /// <summary>The Favorites entry for this panel row, matched by the entry's resolved uri (VST3 and AU stay distinct).</summary>
    public Entry? FavoriteEntry(PanelRow row, IReadOnlyList<PluginItem> items) => FavoriteEntry(row, new EntryResolver.Index(items));

    /// <summary>Asked whenever pads are drawn, so the app passes the index, never the plain list.</summary>
    public Entry? FavoriteEntry(PanelRow row, EntryResolver.Index index)
    {
        if (row.FolderID != null) return null;
        return Categories.FirstOrDefault(c => c.IsFavorites)?.Entries.SelectMany(e => e.Children ?? new List<Entry> { e })
            .FirstOrDefault(e => Text.Equal(e.Uri, row.Uri) || Text.Equal(index.Resolve(e)?.Uri, row.Uri));
    }

    // MARK: Helpers

    string? ExistingIcon(string name, ItemSource source) =>
        AllPluginEntries.FirstOrDefault(e => Text.Equal(e.Name, name) && e.Source == source)?.IconID;

    /// <summary>Same plugin for icons and colors: same uri, or same name and source (another format).</summary>
    static bool SamePlugin(Entry a, Entry b) => Text.Equal(a.Uri, b.Uri) || (Text.Equal(a.Name, b.Name) && a.Source == b.Source);

    void WithContainer(Guid categoryID, Guid? folderID, Action<List<Entry>> change)
    {
        if (IndexOf(categoryID) is not { } c) return;
        if (folderID is { } id)
        {
            var folder = Categories[c].Entries.FirstOrDefault(e => e.Id == id && e.IsFolder);
            if (folder != null) change(folder.Children!);
        }
        else change(Categories[c].Entries);
    }

    void UpdateEntry(Guid id, Guid categoryID, Action<Entry> change)
    {
        if (IndexOf(categoryID) is not { } c) return;
        foreach (var e in Categories[c].Entries)
        {
            if (e.Id == id) { change(e); return; }
            if (e.Children?.FirstOrDefault(k => k.Id == id) is { } child) { change(child); return; }
        }
    }
}
