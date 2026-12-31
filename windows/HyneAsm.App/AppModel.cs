using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Threading;
using HyneAsm.Core;

namespace HyneAsm.App;

/// <summary>Shared app state. Every config change is saved immediately.</summary>
sealed class AppModel
{
    readonly Dispatcher ui;
    readonly ConfigStore store;
    SearchIndex? cachedIndex;
    DispatcherTimer? rebuild;

    public LauncherConfig Config { get; private set; }
    public bool ConfigExistedAtLaunch { get; }
    public BridgeClient Client { get; } = new();
    public PluginCatalog Catalog { get; }
    public UsageStore Usage { get; } = new(UsageStore.DefaultPath);
    public SeenStore Seen { get; } = new(SeenStore.DefaultPath);
    public MenuVersionStore Versions { get; } = new(MenuVersionStore.DefaultDirectory);
    public HashSet<string> NewUris { get; private set; } = new();

    public bool IsConnected { get; private set; }
    public HelloResult? Hello { get; private set; }
    /// <summary>Kind of the track selected in Live; null = unknown (not connected, or a Live script before version 6).</summary>
    public TrackType? TrackType { get; private set; }
    public bool PanelOpened { get; set; }

    /// <summary>Raised on the UI thread after any config, connection or plugin-list change.</summary>
    public event Action? Changed;
    public Hud Hud { get; } = new();
    public StreamDeckServer StreamDeck { get; } = new();
    public Updater Updater { get; } = new();
    /// <summary>The sets of the project folders, for the quick search.</summary>
    public ProjectStore Projects { get; }

    public AppModel(Dispatcher ui, LauncherConfig loaded, ConfigStore store, bool existed)
    {
        this.ui = ui;
        Projects = new ProjectStore(ui);
        this.store = store;
        ConfigExistedAtLaunch = existed;
        Config = loaded;
        WindowsDefaults.Apply(Config, existed);
        Loc.Language = LanguageExtensions.Resolve(Config.Language);
        ColorPalette.Active = Config.ColorLabels;
        Theme.Apply(Config.Theme, Config.ThemeColors);
        lastState = HyneAsm.Core.Json.SwiftJson.Serialize(Config, pretty: false);
        Catalog = new PluginCatalog(PluginCatalog.DefaultCachePath, Client) { ShowsLivePresets = Config.ShowLivePresets };
        Catalog.ItemsChanged += (_, _) => ui.BeginInvoke(() => { InvalidateSearchIndex(); Changed?.Invoke(); });
        Save();   // persists migrations right away
    }

    public void Start()
    {
        Catalog.LoadCache();
        Projects.Use(Config.ProjectSettings.Folders);
        InvalidateSearchIndex();
        Client.SetConnectionHandler(c => ui.BeginInvoke(() => ConnectionChanged(c)));
        Client.SetTrackHandler(t => ui.BeginInvoke(() => TrackType = t));
        Client.Start();
    }

    // MARK: Undo (Ctrl+Z / Win+Z in the settings)

    readonly List<string> undo = new();
    string lastState;

    public bool CanUndo => undo.Count > 0;

    /// <summary>Goes back one change of the config (icons, colours, folders, order, shortcuts …).</summary>
    public bool Undo()
    {
        if (undo.Count == 0) return false;
        var previous = undo[^1];
        undo.RemoveAt(undo.Count - 1);
        Config = HyneAsm.Core.Json.SwiftJson.Deserialize<LauncherConfig>(previous);
        lastState = previous;
        Apply();
        return true;
    }

    /// <summary>Call after changing <see cref="Config"/> in place.</summary>
    public void ConfigChanged()
    {
        var now = HyneAsm.Core.Json.SwiftJson.Serialize(Config, pretty: false);
        if (now != lastState)
        {
            undo.Add(lastState);
            if (undo.Count > 60) undo.RemoveAt(0);
            lastState = now;
        }
        Apply();
    }

    void Apply()
    {
        Loc.Language = LanguageExtensions.Resolve(Config.Language);
        ColorPalette.Active = Config.ColorLabels;
        Theme.Apply(Config.Theme, Config.ThemeColors);
        if (Catalog.ShowsLivePresets != Config.ShowLivePresets)
        {
            Catalog.ShowsLivePresets = Config.ShowLivePresets;
            RefreshLivePresets();
        }
        Projects.Use(Config.ProjectSettings.Folders);
        InvalidateSearchIndex();
        Save();
        Changed?.Invoke();
    }

    void Save()
    {
        try { store.Save(Config); }
        catch (Exception e) { Hud.Show(Loc.T("Speichern fehlgeschlagen: ", "Saving failed: ") + e.Message); }
    }

    // MARK: Search data, rebuilt only when the plugin list or the menu changed

    /// <summary>While a rebuild runs, the last index is used: with big libraries a build takes seconds, and building on
    /// the UI thread would freeze the panel. Built here only before the very first build.</summary>
    public SearchIndex SearchIndex => cachedIndex ?? lastIndex ?? (cachedIndex = lastIndex = new SearchIndex(Catalog.Items, Config, NewUris));
    SearchIndex? lastIndex;

    /// <summary>Drops the index and builds the new one shortly after (changes come in bursts), off the UI thread,
    /// so the next double right-click finds it ready.</summary>
    void InvalidateSearchIndex()
    {
        cachedIndex = null;
        rebuild ??= new DispatcherTimer(TimeSpan.FromMilliseconds(400), DispatcherPriority.Background, async (_, _) =>
        {
            rebuild!.Stop();
            var items = Catalog.Items;
            var config = SwiftJsonClone(Config);
            var counts = new Dictionary<string, int>(Usage.Counts);
            var (index, fresh) = await Task.Run(() =>
            {
                Seen.Update(items);
                var f = NewItems.Uris(items, Seen, config, counts);
                return (new SearchIndex(items, config, f), f);
            });
            NewUris = fresh;
            if (cachedIndex == null) cachedIndex = lastIndex = index;
        }, ui);
        rebuild.Stop();
        rebuild.Start();
    }

    static LauncherConfig SwiftJsonClone(LauncherConfig c) => HyneAsm.Core.Json.SwiftJson.Clone(c);

    // MARK: Inserting

    /// <summary>The one way anything gets inserted (panel, quick search, shortcuts, Stream Deck).</summary>
    public void Insert(PanelRow row)
    {
        if (row.Action is { } action) Run(action, row.UsageKey);
        else InsertUris(row.Chain ?? new[] { row.Uri }, row.UsageKey, Config.InsertStylesFor(row, SearchIndex),
            row.Track is { } track ? (track, row.Title) : null);
    }

    public async void Run(LiveAction action, string usageKey)
    {
        try
        {
            await Client.Run(action);
            Usage.Record(usageKey);
        }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.NotConnected) { Hud.Show(Loc.T("Nicht mit Live verbunden", "Not connected to Live")); }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.Remote && e.Message.Contains("unknown_cmd"))
        {
            Hud.Show(Loc.T("Live-Script aktualisieren (Einstellungen → Verbindung)", "Update the Live script (Settings → Connection)"));
        }
        catch (Exception) { Hud.Show(Loc.T("Aktion fehlgeschlagen", "Action failed")); }
    }

    /// <summary>Opens a set in the Live that is running, by starting that Live's program with the file, as Explorer does.
    /// Live itself asks about unsaved changes.</summary>
    public async void Open(LiveSet set)
    {
        var pid = LivePid();
        // Off the UI thread: a drive that went to sleep answers late.
        if (!await Task.Run(() => File.Exists(set.Path)))
        {
            Hud.Show(Loc.T("Set nicht gefunden", "Set not found"));
            Projects.Refresh();
            return;
        }
        if (pid == null) { Hud.Show(Loc.T("Live läuft nicht", "Live isn't running")); return; }
        try
        {
            await Task.Run(() =>
            {
                using var live = System.Diagnostics.Process.GetProcessById((int)pid.Value);
                var start = new System.Diagnostics.ProcessStartInfo(live.MainModule!.FileName) { UseShellExecute = false };
                start.ArgumentList.Add(set.Path);
                using var _ = System.Diagnostics.Process.Start(start);
            });
        }
        catch (Exception) { Hud.Show(Loc.T("Set konnte nicht geöffnet werden", "Couldn't open the set")); }
    }

    /// <summary>One plugin by its address; <paramref name="place"/>: the ticks of the folder and category it is picked from.</summary>
    public void InsertUri(string uri, string usageKey, InsertStyle? place = null) =>
        InsertUris(new[] { uri }, usageKey, new[] { Config.InsertStyleOf(uri, SearchIndex).Union(place) });

    /// <summary>Live's process, for closing plugin windows (set by the program).</summary>
    public Func<uint?> LivePid { get; set; } = () => null;
    public bool IsLiveRunning => LivePid() is { } pid && LiveMonitor.IsLiveProcess(pid);
    /// <summary>Live still runs an older script than this app's, for example after an update until Live is restarted.</summary>
    public bool RunsOldScript => IsConnected && LiveScript.IsOutdated(Hello?.ScriptVersion);
    bool toldAboutFolding;

    /// <summary>One plugin or a chain, where the settings say; with <paramref name="track"/> on a new track.</summary>
    async void InsertUris(IReadOnlyList<string> uris, string usageKey, IReadOnlyList<InsertStyle> styles, (TrackTemplate Template, string Name)? track = null)
    {
        var options = Config.Insert;
        var version = int.TryParse(Hello?.ScriptVersion, out var v) ? v : 4;
        var oldScript = version < 4;
        var fold = styles.Select(s => s.Fold).ToList();
        try
        {
            WindowCloser.Watch? watch = null;
            var items = new List<NewWindows.Item>();
            if (styles.Any(s => s.KeepClosed) && LivePid() is { } pid)
            {
                items = uris.Zip(styles, (u, s) => new NewWindows.Item(SearchIndex.NameOf(u), s.KeepClosed)).ToList();
                watch = new WindowCloser.Watch(pid);
            }
            if (track is { } t) await Client.NewTrack(t.Template, t.Name, uris, fold);
            else if (oldScript && uris.Count > 1) foreach (var uri in uris) await Client.Load(new[] { uri }, options);
            else await Client.Load(uris, options, fold);
            Usage.Record(usageKey);
            if (watch != null) _ = watch.CloseNew(items, track == null && options.AllSelectedTracks);
            if (fold.Contains(true) && version < 9 && !toldAboutFolding)
            {
                toldAboutFolding = true;
                Hud.Show(Loc.T("Zum Einklappen das Live-Script aktualisieren und Live neu starten (Einstellungen → Verbindung)",
                    "To insert folded, update the Live script and restart Live (Settings → Connection)"));
            }
        }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.NotConnected) { Hud.Show(Loc.T("Nicht mit Live verbunden", "Not connected to Live")); }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.Remote && e.Message.StartsWith("not_found")) { Hud.Show(Loc.T("Plugin nicht gefunden", "Plugin not found")); }
        catch (BridgeError e) when (track != null && e.Kind == BridgeErrorKind.Remote && !e.Message.StartsWith("load_failed")) { Hud.Show(TrackProblem(e.Message)); }
        catch (Exception) { Hud.Show(Loc.T("Laden fehlgeschlagen", "Loading failed")); }
    }

    static string TrackProblem(string code) =>
        code == "unknown_cmd" ? Loc.T("Für Spur-Vorlagen das Live-Script aktualisieren und Live neu starten (Einstellungen → Verbindung)",
            "For track templates, update the Live script and restart Live (Settings → Connection)")
        : code == "unknown_kind" ? Loc.T("Wähl in Live eine MIDI-, Audio- oder Return-Spur aus", "Select a MIDI, audio or return track in Live")
        : Loc.T("Live konnte die Spur nicht anlegen", "Live couldn't create the track");

    /// <summary>The track selected in Live; null when it can't be read (a short message says why).</summary>
    public async Task<TrackReading?> ReadSelectedTrack()
    {
        try { return await Client.ReadTrack(); }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.NotConnected) { Hud.Show(Loc.T("Nicht mit Live verbunden", "Not connected to Live")); }
        catch (BridgeError e) when (e.Kind == BridgeErrorKind.Remote && e.Message is "unknown_cmd" or "unknown_kind") { Hud.Show(TrackProblem(e.Message)); }
        catch (Exception) { Hud.Show(Loc.T("Die Spur ließ sich nicht lesen", "The track couldn't be read")); }
        return null;
    }

    /// <summary>A plugin shortcut: insert straight into the selected track (best format, like the panel).</summary>
    public void Insert(ItemShortcut shortcut)
    {
        var items = Catalog.Items;
        var target = items.FirstOrDefault(i => i.Uri == shortcut.Uri)
            ?? PluginVariants.Collapse(items.Where(i => i.Name == shortcut.Name && i.Source == shortcut.Source).ToList()).FirstOrDefault()?.Preferred
            ?? Catalog.Index.Resolve(new Entry(new PluginItem(shortcut.Uri, shortcut.Name, shortcut.Source, Array.Empty<string>())));
        if (target == null) { Hud.Show(Loc.T($"„{shortcut.Name}“ nicht gefunden", $"“{shortcut.Name}” not found")); return; }
        InsertUri(target.Uri, SearchIndex.UsageKeyOf(target.Uri, target.Source));
    }

    public async void RefreshCatalog()
    {
        try { await Catalog.Refresh(rescan: true); Hud.Show(Loc.T("Plugin-Liste neu geladen", "Plugin list reloaded")); }
        catch (Exception) { Hud.Show(Loc.T("Nicht mit Live verbunden", "Not connected to Live")); return; }
        RefreshLivePresets(rescan: true);
    }

    /// <summary>Live is reading its own presets for the list (runs beside everything else).</summary>
    public bool IsReadingLivePresets { get; private set; }

    async void RefreshLivePresets(bool rescan = false)
    {
        if (!Config.ShowLivePresets || !IsConnected || IsReadingLivePresets) return;
        IsReadingLivePresets = true;
        try { await Catalog.RefreshLivePresets(rescan); }
        catch (Exception) { /* the current ones stay */ }
        IsReadingLivePresets = false;
        Changed?.Invoke();
    }

    async void ConnectionChanged(bool connected)
    {
        IsConnected = connected;
        if (!connected) { Hello = null; TrackType = null; Changed?.Invoke(); return; }
        Changed?.Invoke();
        try
        {
            Hello = await Client.Hello();
            TrackType = Hello.TrackType;
            Changed?.Invoke();
            await Catalog.Refresh();
        }
        catch (Exception) { return; /* the next reconnect tries again */ }
        RefreshLivePresets();
    }

    // MARK: Menus: versions, import, export

    void Backup(string reason) => Versions.Save(reason, Config.Categories, isAutomatic: true);

    public void ImportMenuFile(string path)
    {
        var doc = MenuDocument.Read(path);
        Backup(Loc.T($"Vor Import von „{doc.Name}“", $"Before importing “{doc.Name}”"));
        Config.RestoreMenu(doc.Categories);
        ConfigChanged();
    }

    /// <summary>Takes over a shared menu; the own one is saved as a version first.</summary>
    public void Take(SharedMenu menu, bool replace)
    {
        Backup(Loc.T($"Vor geteiltem Menü „{menu.Name}“", $"Before shared menu “{menu.Name}”"));
        if (replace) Config.ReplaceMenu(menu, Catalog.Index); else Config.Add(menu, Catalog.Index);
        ConfigChanged();
    }

    /// <summary>Puts a link to these categories on the clipboard and says how it went.</summary>
    public (string Text, bool Warning) CopyMenuLink(string name, IReadOnlyList<Category> categories)
    {
        var link = MenuLink.Url(name, categories);
        try { System.Windows.Clipboard.SetText(link); }
        catch (System.Runtime.InteropServices.ExternalException)
        {
            return (Loc.T("Die Zwischenablage ist gerade von einem anderen Programm belegt. Versuch es noch einmal.", "Another program is using the clipboard right now. Try again."), true);
        }
        return link.Length <= MenuLink.ComfortableLength ? (Loc.T("Link kopiert.", "Link copied."), false)
            : (Loc.T($"Link kopiert. Er hat {Loc.Number(link.Length)} Zeichen, Discord schneidet ihn ab. Schick lieber eine Kategorie oder die Datei aus „Exportieren …“.",
                     $"Link copied. It has {Loc.Number(link.Length)} characters, and Discord cuts it off. Better send one category, or the file from “Export …”."), true);
    }

    public void RestoreVersion(MenuVersion version)
    {
        var doc = Versions.Load(version.Id);
        Backup(Loc.T($"Vor Wiederherstellen von „{version.Name}“", $"Before restoring “{version.Name}”"));
        Config.RestoreMenu(doc.Categories);
        ConfigChanged();
    }

    public void ExportMenu(string path) =>
        new MenuDocument(Path.GetFileNameWithoutExtension(path), Config.Categories).Write(path);

    public ImportDraft LESDraft(string path) => ImportDraft.Make(File.ReadAllText(path), Catalog.Items);

    public void ApplyLES(ImportDraft draft, ImportMode mode)
    {
        Backup(Loc.T("Vor LES-Import", "Before LES import"));
        Config.Apply(draft, mode);
        ConfigChanged();
    }

    public void ToggleFavorite(PanelRow row)
    {
        var fav = Config.FavoritesID;
        if (Config.FavoriteEntry(row, Catalog.Index) is { } entry) Config.RemoveEntry(entry.Id, fav);
        else Config.AddEntry(new PluginItem(row.Uri, row.Name, row.Source, row.Path), fav);
        ConfigChanged();
    }

    public bool IsFavorite(PanelRow row) => Config.FavoriteEntry(row, Catalog.Index) != null;

    public void AddToCategory(PanelRow row, Guid category)
    {
        Config.AddEntry(new PluginItem(row.Uri, row.Name, row.Source, row.Path), category);
        ConfigChanged();
    }
}
