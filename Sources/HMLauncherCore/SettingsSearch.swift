import Foundation

/// Every setting the search field in the settings can find.
public enum SettingID: String, CaseIterable, Sendable {
    case categories, folders, chains, trackTemplates, panelPreview, libraryLocations, insertFolded,
         keepWindowClosed, trackTypes, entryLook, profiles, savedVersions, menuFile, menuLink,
         lesImport, theme, layouts, panelStyle, categoryPlacement, panelCount,
         entryHeight, panelWidth, panelOverflow, themeColors, menuColors, openClick,
         openKey, quickSearchKey, projectsKey, nextProfileKey, pluginShortcuts, panelKeys,
         knownShortcuts, insertPosition, allSelectedTracks, foldedClosed, xyClick, openWindowsKey,
         closeFocusedKey, closeAllKey, searchRules, abbreviations, projectFolders, projectTrigger,
         projectBackups, livePresets, ownPresets, usageNumbers, rarelyUsed, liveScript,
         clickPermission, updates, help, streamDeck, streamDeckLinks, startWithWindows, language
}

public struct SettingInfo: Identifiable, Sendable {
    enum Platform { case mac, windows }

    public let id: SettingID
    /// nil: at the bottom of the sidebar, on every page.
    public let page: SettingsPage?
    let de: String
    let en: String
    /// Other words people use for it, in both languages.
    let words: String
    let only: Platform?
    private let rightClick: (de: String, en: String)?

    init(_ id: SettingID, _ page: SettingsPage?, _ de: String, _ en: String, _ words: String, only: Platform? = nil,
         rightClick: (de: String, en: String)? = nil) {
        self.id = id; self.page = page; self.de = de; self.en = en; self.words = words; self.only = only; self.rightClick = rightClick
    }

    public var title: String { Loc.t(de, en) }
    /// Where to right-click, for settings that only exist in a right-click menu.
    public var rightClickHint: String? { rightClick.map { Loc.t($0.de, $0.en) } }
}

public enum SettingsSearch {
    static let maxResults = 12

    /// The settings of this platform.
    public static let all: [SettingInfo] = table.filter { $0.only != .windows }

    /// Best match first: the name, then the name in the other language, then other words for it. Small typos are fine.
    public static func results(_ query: String) -> [SettingInfo] {
        guard query.contains(where: { !$0.isWhitespace }) else { return [] }
        let q = SearchMatcher.Prepared(query)
        var hits: [(info: SettingInfo, score: Int, order: Int)] = []
        for (i, info) in all.enumerated() {
            if let score = score(info, q) { hits.append((info, score, i)) }
        }
        return hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }.prefix(maxResults).map(\.info)
    }

    private static func score(_ info: SettingInfo, _ q: SearchMatcher.Prepared) -> Int? {
        let other = info.title == info.en ? info.de : info.en
        for (bonus, text) in [(300, info.title), (200, other), (100, info.words), (0, [info.en, info.de, info.words, info.page?.title ?? ""].joined(separator: " "))] {
            if let s = SearchMatcher.score(SearchMatcher.Prepared(text), q) { return bonus + s }
        }
        return nil
    }

    static let table: [SettingInfo] = [
        SettingInfo(.categories, .library, "Kategorien", "Categories", "tabs gruppe group hinzufügen add umbenennen rename löschen delete reihenfolge order"),
        SettingInfo(.folders, .library, "Ordner im Menü", "Folders in the menu", "gruppieren group unterordner subfolder"),
        SettingInfo(.chains, .library, "Ketten", "Chains", "chain effektkette effect chain mehrere plugins several plugins rack"),
        SettingInfo(.trackTemplates, .library, "Spur-Vorlagen", "Track templates", "track template spur vorlage neue spur new track farbe color send sends ausgewählte spur sichern save selected"),
        SettingInfo(.panelPreview, .library, "Panel-Vorschau", "Panel preview", "anzeigen show menü menu"),
        SettingInfo(.libraryLocations, .library, "Ordner deiner Bibliothek", "Folders of your library", "user library ort location pfad path fehlende plugins missing plugins presets samples packs"),
        SettingInfo(.insertFolded, .library, "Eingeklappt einfügen", "Insert Folded", "fold collapse collapsed minimize zuklappen einklappen klein small device",
                    rightClick: ("In der Bibliothek: Rechtsklick auf ein Plugin, einen Ordner oder eine Kategorie → „Eingeklappt einfügen“.",
                                 "In the Library: right-click a plugin, folder or category → “Insert Folded”.")),
        SettingInfo(.keepWindowClosed, .library, "Plugin-Fenster geschlossen halten", "Keep Plugin Window Closed", "auto close automatisch schließen fenster window zu öffnet nicht popup gui",
                    rightClick: ("In der Bibliothek: Rechtsklick auf ein Plugin, einen Ordner oder eine Kategorie → „Plugin-Fenster geschlossen halten“.",
                                 "In the Library: right-click a plugin, folder or category → “Keep Plugin Window Closed”.")),
        SettingInfo(.trackTypes, .library, "Kategorie automatisch öffnen", "Open a category automatically", "midi audio return master spur track type tracktyp spurart",
                    rightClick: ("In der Bibliothek: Rechtsklick auf eine Kategorie → „Automatisch öffnen bei“.",
                                 "In the Library: right-click a category → “Open Automatically For”.")),
        SettingInfo(.entryLook, .library, "Name, Icon und Farbe eines Eintrags", "Name, icon and color of an entry", "symbol bild picture colour umbenennen rename",
                    rightClick: ("In der Bibliothek: Rechtsklick auf einen Eintrag, einen Ordner oder eine Kategorie.",
                                 "In the Library: right-click an entry, folder or category.")),
        SettingInfo(.profiles, .profiles, "Profile", "Profiles", "menü wechseln switch menus setup produktion mixing"),
        SettingInfo(.savedVersions, .profiles, "Gesicherte Versionen", "Saved versions", "backup sicherung wiederherstellen restore verlauf history undo"),
        SettingInfo(.menuFile, .profiles, "Menü exportieren und importieren", "Export and import the menu", "teilen share datei file umziehen computer transfer"),
        SettingInfo(.menuLink, .profiles, "Menü per Link teilen", "Share the menu by link", "teilen share link url senden send freunde friends discord"),
        SettingInfo(.lesImport, .profiles, "LES-Import", "LES Import", "live enhancement suite menuconfig ini übernehmen bring over"),
        SettingInfo(.theme, .appearance, "Design", "Theme", "skin look aussehen dark light dunkel hell mode farbschema"),
        SettingInfo(.layouts, .appearance, "Layout-Vorlagen", "Layouts", "preset vorlage template pads klassisch classic les"),
        SettingInfo(.panelStyle, .appearance, "Raster oder Liste", "Grid or list", "darstellung layout pads zeilen rows"),
        SettingInfo(.categoryPlacement, .appearance, "Kategorien oben, links oder aus", "Categories on top, left or off", "tabs position les modus mode nur favoriten favorites only hide"),
        SettingInfo(.panelCount, .appearance, "Spalten und Reihen", "Columns and rows", "größe size anzahl entries per column einträge pro spalte raster grid"),
        SettingInfo(.entryHeight, .appearance, "Höhe der Einträge", "Entry height", "kompakt compact größe size klein small"),
        SettingInfo(.panelWidth, .appearance, "Breite des Panels", "Panel width", "größe size schmal breit narrow wide"),
        SettingInfo(.panelOverflow, .appearance, "Seiten oder Scrollen", "Pages or scrolling", "mehr einträge more entries mausrad wheel scroll"),
        SettingInfo(.themeColors, .appearance, "Farben", "Colours", "colors akzent accent hintergrund background text eigene custom"),
        SettingInfo(.menuColors, .appearance, "Farben im Rechtsklick-Menü", "Colours in the right-click menu", "colors palette label farbmenü color menu"),
        SettingInfo(.openClick, .open, "Mausklick zum Öffnen", "Mouse click that opens the menu", "doppelter rechtsklick double right-click triple mittlere maustaste middle button trigger"),
        SettingInfo(.openKey, .open, "Taste zum Öffnen", "Key that opens the menu", "tastenkürzel shortcut hotkey panel pointer maus"),
        SettingInfo(.quickSearchKey, .open, "Schnellsuche öffnen", "Open quick search", "tastenkürzel shortcut hotkey spotlight suchfenster search window"),
        SettingInfo(.projectsKey, .open, "Projekte durchsuchen", "Search projects", "tastenkürzel shortcut hotkey live sets als"),
        SettingInfo(.nextProfileKey, .open, "Nächstes Profil", "Next profile", "tastenkürzel shortcut hotkey wechseln switch"),
        SettingInfo(.pluginShortcuts, .open, "Plugin-Kürzel", "Plugin Shortcuts", "tastenkürzel hotkey taste key direkt einfügen insert"),
        SettingInfo(.panelKeys, .open, "Tasten im Panel", "Keys in the panel", "tastenkürzel shortcut pfeiltasten arrow keys enter navigation"),
        SettingInfo(.knownShortcuts, .open, "Übersicht der Ableton-Kürzel", "Overview of Ableton shortcuts", "tastenkürzel macos windows keyboard tastatur belegt conflict"),
        SettingInfo(.insertPosition, .insert, "Wo Plugins landen", "Where plugins land", "position ende der kette end of chain hinter ausgewähltem device after selected einfügen insert"),
        SettingInfo(.allSelectedTracks, .insert, "Auf alle ausgewählten Spuren einfügen", "Insert on all selected tracks", "mehrere tracks multiple"),
        SettingInfo(.foldedClosed, .insert, "Eingeklappt & Geschlossen", "Folded & Closed", "liste list ticks häkchen fold collapse einklappen close window fenster"),
        SettingInfo(.xyClick, .insert, "Klick ins X-Y-Feld öffnet das Plugin", "Click the X-Y field to open the plugin", "xy pad fenster window maus mouse"),
        SettingInfo(.openWindowsKey, .insert, "Alle Plugin-Fenster der Spur öffnen", "Open all plugin windows of the track", "tastenkürzel shortcut hotkey"),
        SettingInfo(.closeFocusedKey, .insert, "Fokussiertes Plugin-Fenster schließen", "Close focused plugin window", "tastenkürzel shortcut hotkey"),
        SettingInfo(.closeAllKey, .insert, "Alle Plugin-Fenster schließen", "Close all plugin windows", "tastenkürzel shortcut hotkey"),
        SettingInfo(.searchRules, .search, "Suchregeln", "Search rules", "anpinnen pin ausblenden hide treffer results reihenfolge order suche formen shape"),
        SettingInfo(.abbreviations, .search, "Abkürzungen", "Abbreviations", "kürzel kurzform short form alias synonym c1"),
        SettingInfo(.projectFolders, .search, "Projektordner", "Project Folders", "live sets als pfad path ordner hinzufügen add folder"),
        SettingInfo(.projectTrigger, .search, "Eingabe für die Projektsuche", "Type to search projects", "doppel leerzeichen double space zwei leertasten two spaces trigger umschalten switch"),
        SettingInfo(.projectBackups, .search, "Backup-Sets zeigen", "Show backup sets", "sicherung ordner folder"),
        SettingInfo(.livePresets, .search, "Presets zeigen, die mit Live kommen", "Show the presets that come with Live", "live presets factory werk ausblenden hide"),
        SettingInfo(.ownPresets, .search, "Eigene Presets", "Your Presets", "ordner folder adg adv vstpreset kopieren copy", only: .windows),
        SettingInfo(.usageNumbers, .stats, "Zählerstände sichern oder zurücksetzen", "Export, import or reset your numbers", "statistik stats usage backup reset"),
        SettingInfo(.rarelyUsed, .stats, "Kaum genutzte Einträge zeigen", "Show rarely used entries", "hinweise hints aufräumen tidy up"),
        SettingInfo(.liveScript, .connection, "Live-Script installieren", "Install the Live script", "asmbridge remote script control surface verbinden connect update aktualisieren"),
        SettingInfo(.clickPermission, .connection, "Klicks in Live erlauben", "Allow clicks in Live", "berechtigung permission bedienungshilfen accessibility eingabeüberwachung input monitoring", only: .mac),
        SettingInfo(.updates, .connection, "Updates", "Updates", "update aktualisieren neue version new version herunterladen download was ist neu what's new"),
        SettingInfo(.help, .connection, "Klappt es nicht?", "Not working?", "hilfe help problem fehler error bug report melden fehlerbericht support"),
        SettingInfo(.streamDeck, .connection, "Stream-Deck-Verbindung", "Stream Deck connection", "elgato http kurzbefehle shortcuts app hyneasm url"),
        SettingInfo(.streamDeckLinks, .connection, "Fertige Links für Stream Deck", "Ready-made Stream Deck links", "kopieren copy url hyneasm"),
        SettingInfo(.startWithWindows, .connection, "Mit Windows starten", "Start with Windows", "autostart login anmelden startup boot", only: .windows),
        SettingInfo(.language, nil, "Sprache", "Language", "deutsch german englisch english"),
    ]
}
