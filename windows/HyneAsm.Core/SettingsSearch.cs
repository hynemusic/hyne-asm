namespace HyneAsm.Core;

/// <summary>Every setting the search field in the settings can find.</summary>
public enum SettingID
{
    Categories, Folders, Chains, TrackTemplates, PanelPreview, LibraryLocations, InsertFolded,
    KeepWindowClosed, TrackTypes, EntryLook, Profiles, SavedVersions, MenuFile, MenuLink,
    LesImport, Theme, Layouts, PanelStyle, CategoryPlacement, PanelCount,
    EntryHeight, PanelWidth, PanelOverflow, ThemeColors, MenuColors, OpenClick,
    OpenKey, QuickSearchKey, ProjectsKey, NextProfileKey, PluginShortcuts, PanelKeys,
    KnownShortcuts, InsertPosition, AllSelectedTracks, FoldedClosed, XyClick, OpenWindowsKey,
    CloseFocusedKey, CloseAllKey, SearchRules, Abbreviations, ProjectFolders, ProjectTrigger,
    ProjectBackups, LivePresets, OwnPresets, UsageNumbers, RarelyUsed, LiveScript,
    ClickPermission, Updates, Help, StreamDeck, StreamDeckLinks, StartWithWindows, Language,
}

/// <summary><paramref name="Page"/> null: at the bottom of the sidebar, on every page. <paramref name="Words"/>: other words
/// people use for it, in both languages.</summary>
public sealed record SettingInfo(SettingID Id, SettingsPage? Page, string De, string En, string Words, SettingInfo.Platform? Only = null,
    string? RightClickDe = null, string? RightClickEn = null)
{
    public enum Platform { Mac, Windows }

    public string Title => Loc.T(De, En);
    /// <summary>Where to right-click, for settings that only exist in a right-click menu.</summary>
    public string? RightClickHint => RightClickDe == null || RightClickEn == null ? null : Loc.T(RightClickDe, RightClickEn);
}

public static class SettingsSearch
{
    const int MaxResults = 12;

    /// <summary>The settings of this platform.</summary>
    public static IReadOnlyList<SettingInfo> All => all;

    /// <summary>Best match first: the name, then the name in the other language, then other words for it. Small typos are fine.</summary>
    public static List<SettingInfo> Results(string query)
    {
        if (string.IsNullOrWhiteSpace(query)) return new();
        var q = new SearchMatcher.Prepared(query);
        return all.Select(info => (Info: info, Score: Score(info, q))).Where(h => h.Score != null)
            .OrderByDescending(h => h.Score).Take(MaxResults).Select(h => h.Info).ToList();
    }

    static int? Score(SettingInfo info, SearchMatcher.Prepared q)
    {
        var other = info.Title == info.En ? info.De : info.En;
        foreach (var (bonus, text) in new[] { (300, info.Title), (200, other), (100, info.Words), (0, string.Join(" ", info.En, info.De, info.Words, info.Page?.Title())) })
            if (SearchMatcher.Score(new SearchMatcher.Prepared(text), q) is { } s) return bonus + s;
        return null;
    }

    static readonly SettingInfo[] table =
    {
        new(SettingID.Categories, SettingsPage.Library, "Kategorien", "Categories", "tabs gruppe group hinzufügen add umbenennen rename löschen delete reihenfolge order"),
        new(SettingID.Folders, SettingsPage.Library, "Ordner im Menü", "Folders in the menu", "gruppieren group unterordner subfolder"),
        new(SettingID.Chains, SettingsPage.Library, "Ketten", "Chains", "chain effektkette effect chain mehrere plugins several plugins rack"),
        new(SettingID.TrackTemplates, SettingsPage.Library, "Spur-Vorlagen", "Track templates", "track template spur vorlage neue spur new track farbe color send sends ausgewählte spur sichern save selected"),
        new(SettingID.PanelPreview, SettingsPage.Library, "Panel-Vorschau", "Panel preview", "anzeigen show menü menu"),
        new(SettingID.LibraryLocations, SettingsPage.Library, "Ordner deiner Bibliothek", "Folders of your library", "user library ort location pfad path fehlende plugins missing plugins presets samples packs"),
        new(SettingID.InsertFolded, SettingsPage.Library, "Eingeklappt einfügen", "Insert Folded", "fold collapse collapsed minimize zuklappen einklappen klein small device",
            RightClickDe: "In der Bibliothek: Rechtsklick auf ein Plugin, einen Ordner oder eine Kategorie → „Eingeklappt einfügen“.",
            RightClickEn: "In the Library: right-click a plugin, folder or category → “Insert Folded”."),
        new(SettingID.KeepWindowClosed, SettingsPage.Library, "Plugin-Fenster geschlossen halten", "Keep Plugin Window Closed", "auto close automatisch schließen fenster window zu öffnet nicht popup gui",
            RightClickDe: "In der Bibliothek: Rechtsklick auf ein Plugin, einen Ordner oder eine Kategorie → „Plugin-Fenster geschlossen halten“.",
            RightClickEn: "In the Library: right-click a plugin, folder or category → “Keep Plugin Window Closed”."),
        new(SettingID.TrackTypes, SettingsPage.Library, "Kategorie automatisch öffnen", "Open a category automatically", "midi audio return master spur track type tracktyp spurart",
            RightClickDe: "In der Bibliothek: Rechtsklick auf eine Kategorie → „Automatisch öffnen bei“.",
            RightClickEn: "In the Library: right-click a category → “Open Automatically For”."),
        new(SettingID.EntryLook, SettingsPage.Library, "Name, Icon und Farbe eines Eintrags", "Name, icon and color of an entry", "symbol bild picture colour umbenennen rename",
            RightClickDe: "In der Bibliothek: Rechtsklick auf einen Eintrag, einen Ordner oder eine Kategorie.",
            RightClickEn: "In the Library: right-click an entry, folder or category."),
        new(SettingID.Profiles, SettingsPage.Profiles, "Profile", "Profiles", "menü wechseln switch menus setup produktion mixing"),
        new(SettingID.SavedVersions, SettingsPage.Profiles, "Gesicherte Versionen", "Saved versions", "backup sicherung wiederherstellen restore verlauf history undo"),
        new(SettingID.MenuFile, SettingsPage.Profiles, "Menü exportieren und importieren", "Export and import the menu", "teilen share datei file umziehen computer transfer"),
        new(SettingID.MenuLink, SettingsPage.Profiles, "Menü per Link teilen", "Share the menu by link", "teilen share link url senden send freunde friends discord"),
        new(SettingID.LesImport, SettingsPage.Profiles, "LES-Import", "LES Import", "live enhancement suite menuconfig ini übernehmen bring over"),
        new(SettingID.Theme, SettingsPage.Appearance, "Design", "Theme", "skin look aussehen dark light dunkel hell mode farbschema"),
        new(SettingID.Layouts, SettingsPage.Appearance, "Layout-Vorlagen", "Layouts", "preset vorlage template pads klassisch classic les"),
        new(SettingID.PanelStyle, SettingsPage.Appearance, "Raster oder Liste", "Grid or list", "darstellung layout pads zeilen rows"),
        new(SettingID.CategoryPlacement, SettingsPage.Appearance, "Kategorien oben, links oder aus", "Categories on top, left or off", "tabs position les modus mode nur favoriten favorites only hide"),
        new(SettingID.PanelCount, SettingsPage.Appearance, "Spalten und Reihen", "Columns and rows", "größe size anzahl entries per column einträge pro spalte raster grid"),
        new(SettingID.EntryHeight, SettingsPage.Appearance, "Höhe der Einträge", "Entry height", "kompakt compact größe size klein small"),
        new(SettingID.PanelWidth, SettingsPage.Appearance, "Breite des Panels", "Panel width", "größe size schmal breit narrow wide"),
        new(SettingID.PanelOverflow, SettingsPage.Appearance, "Seiten oder Scrollen", "Pages or scrolling", "mehr einträge more entries mausrad wheel scroll"),
        new(SettingID.ThemeColors, SettingsPage.Appearance, "Farben", "Colours", "colors akzent accent hintergrund background text eigene custom"),
        new(SettingID.MenuColors, SettingsPage.Appearance, "Farben im Rechtsklick-Menü", "Colours in the right-click menu", "colors palette label farbmenü color menu"),
        new(SettingID.OpenClick, SettingsPage.Open, "Mausklick zum Öffnen", "Mouse click that opens the menu", "doppelter rechtsklick double right-click triple mittlere maustaste middle button trigger"),
        new(SettingID.OpenKey, SettingsPage.Open, "Taste zum Öffnen", "Key that opens the menu", "tastenkürzel shortcut hotkey panel pointer maus"),
        new(SettingID.QuickSearchKey, SettingsPage.Open, "Schnellsuche öffnen", "Open quick search", "tastenkürzel shortcut hotkey spotlight suchfenster search window"),
        new(SettingID.ProjectsKey, SettingsPage.Open, "Projekte durchsuchen", "Search projects", "tastenkürzel shortcut hotkey live sets als"),
        new(SettingID.NextProfileKey, SettingsPage.Open, "Nächstes Profil", "Next profile", "tastenkürzel shortcut hotkey wechseln switch"),
        new(SettingID.PluginShortcuts, SettingsPage.Open, "Plugin-Kürzel", "Plugin Shortcuts", "tastenkürzel hotkey taste key direkt einfügen insert"),
        new(SettingID.PanelKeys, SettingsPage.Open, "Tasten im Panel", "Keys in the panel", "tastenkürzel shortcut pfeiltasten arrow keys enter navigation"),
        new(SettingID.KnownShortcuts, SettingsPage.Open, "Übersicht der Ableton-Kürzel", "Overview of Ableton shortcuts", "tastenkürzel macos windows keyboard tastatur belegt conflict"),
        new(SettingID.InsertPosition, SettingsPage.Insert, "Wo Plugins landen", "Where plugins land", "position ende der kette end of chain hinter ausgewähltem device after selected einfügen insert"),
        new(SettingID.AllSelectedTracks, SettingsPage.Insert, "Auf alle ausgewählten Spuren einfügen", "Insert on all selected tracks", "mehrere tracks multiple"),
        new(SettingID.FoldedClosed, SettingsPage.Insert, "Eingeklappt & Geschlossen", "Folded & Closed", "liste list ticks häkchen fold collapse einklappen close window fenster"),
        new(SettingID.XyClick, SettingsPage.Insert, "Klick ins X-Y-Feld öffnet das Plugin", "Click the X-Y field to open the plugin", "xy pad fenster window maus mouse"),
        new(SettingID.OpenWindowsKey, SettingsPage.Insert, "Alle Plugin-Fenster der Spur öffnen", "Open all plugin windows of the track", "tastenkürzel shortcut hotkey"),
        new(SettingID.CloseFocusedKey, SettingsPage.Insert, "Fokussiertes Plugin-Fenster schließen", "Close focused plugin window", "tastenkürzel shortcut hotkey"),
        new(SettingID.CloseAllKey, SettingsPage.Insert, "Alle Plugin-Fenster schließen", "Close all plugin windows", "tastenkürzel shortcut hotkey"),
        new(SettingID.SearchRules, SettingsPage.Search, "Suchregeln", "Search rules", "anpinnen pin ausblenden hide treffer results reihenfolge order suche formen shape"),
        new(SettingID.Abbreviations, SettingsPage.Search, "Abkürzungen", "Abbreviations", "kürzel kurzform short form alias synonym c1"),
        new(SettingID.ProjectFolders, SettingsPage.Search, "Projektordner", "Project Folders", "live sets als pfad path ordner hinzufügen add folder"),
        new(SettingID.ProjectTrigger, SettingsPage.Search, "Eingabe für die Projektsuche", "Type to search projects", "doppel leerzeichen double space zwei leertasten two spaces trigger umschalten switch"),
        new(SettingID.ProjectBackups, SettingsPage.Search, "Backup-Sets zeigen", "Show backup sets", "sicherung ordner folder"),
        new(SettingID.LivePresets, SettingsPage.Search, "Presets zeigen, die mit Live kommen", "Show the presets that come with Live", "live presets factory werk ausblenden hide"),
        new(SettingID.OwnPresets, SettingsPage.Search, "Eigene Presets", "Your Presets", "ordner folder adg adv vstpreset kopieren copy", Only: SettingInfo.Platform.Windows),
        new(SettingID.UsageNumbers, SettingsPage.Stats, "Zählerstände sichern oder zurücksetzen", "Export, import or reset your numbers", "statistik stats usage backup reset"),
        new(SettingID.RarelyUsed, SettingsPage.Stats, "Kaum genutzte Einträge zeigen", "Show rarely used entries", "hinweise hints aufräumen tidy up"),
        new(SettingID.LiveScript, SettingsPage.Connection, "Live-Script installieren", "Install the Live script", "asmbridge remote script control surface verbinden connect update aktualisieren"),
        new(SettingID.ClickPermission, SettingsPage.Connection, "Klicks in Live erlauben", "Allow clicks in Live", "berechtigung permission bedienungshilfen accessibility eingabeüberwachung input monitoring", Only: SettingInfo.Platform.Mac),
        new(SettingID.Updates, SettingsPage.Connection, "Updates", "Updates", "update aktualisieren neue version new version herunterladen download was ist neu what's new"),
        new(SettingID.Help, SettingsPage.Connection, "Klappt es nicht?", "Not working?", "hilfe help problem fehler error bug report melden fehlerbericht support"),
        new(SettingID.StreamDeck, SettingsPage.Connection, "Stream-Deck-Verbindung", "Stream Deck connection", "elgato http kurzbefehle shortcuts app hyneasm url"),
        new(SettingID.StreamDeckLinks, SettingsPage.Connection, "Fertige Links für Stream Deck", "Ready-made Stream Deck links", "kopieren copy url hyneasm"),
        new(SettingID.StartWithWindows, SettingsPage.Connection, "Mit Windows starten", "Start with Windows", "autostart login anmelden startup boot", Only: SettingInfo.Platform.Windows),
        new(SettingID.Language, null, "Sprache", "Language", "deutsch german englisch english"),
    };

    static readonly List<SettingInfo> all = table.Where(i => i.Only != SettingInfo.Platform.Mac).ToList();
}
