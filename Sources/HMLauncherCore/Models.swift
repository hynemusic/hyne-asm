import Foundation

public enum ItemSource: String, Codable, CaseIterable, Sendable {
    case plugins, instruments
    case audioEffects = "audio_effects"
    case midiEffects = "midi_effects"
    case maxForLive = "max_for_live"
    /// The user's own presets (.adg, .vstpreset …) from Live's User Library and from the folders under "Places".
    case userLibrary = "user_library"
    case userFolders = "user_folders"
    /// Presets that ship with Live and its Packs; the path starts with their device ("Saturator").
    case livePresets = "live_presets"

    public var isPreset: Bool { self == .userLibrary || self == .userFolders || self == .livePresets }
}

public struct PluginItem: Codable, Hashable, Sendable {
    public var uri: String
    public var name: String
    public var source: ItemSource
    public var path: [String]
    /// Presets only: file extension without the dot ("adg", "vstpreset"). Nil for devices and plugins.
    public var format: String?

    public init(uri: String, name: String, source: ItemSource, path: [String], format: String? = nil) {
        self.uri = uri; self.name = name; self.source = source; self.path = path; self.format = format
    }
}

public struct Entry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var uri: String
    public var name: String
    public var source: ItemSource
    public var path: [String]
    public var iconID: String
    public var displayName: String?
    /// Non-nil makes this entry a folder of plugins (one level deep; folders hold no folders).
    public var children: [Entry]?
    /// Own color label (`ColorPalette` id); nil = follow the color rules.
    public var colorID: String?
    /// A chain: these items are inserted one after the other.
    public var chain: [PluginItem]?
    /// A Live action ("New MIDI Track", "Tempo 128") instead of a plugin.
    public var action: LiveAction?
    /// True makes this entry a separator line in the menu; its name (may be empty) is written on the line.
    public var separator: Bool?
    /// Folders only: applies to what is inserted from this folder; nil = no tick.
    public var insertStyle: InsertStyle?
    /// Chains only: one tick per step; nil = none.
    public var chainStyles: [InsertStyle]?
    /// Chains only: makes it a track template, which creates a track for the chain.
    public var track: TrackTemplate?

    public var title: String { displayName ?? name }
    public var isFolder: Bool { children != nil }
    public var isSeparator: Bool { separator == true }

    public init(separatorNamed name: String = "") {
        id = UUID(); uri = ""; self.name = name; source = .plugins; path = []
        iconID = IconCatalog.defaultID; displayName = nil; separator = true
    }

    public init(folderNamed name: String) {
        id = UUID(); uri = ""; self.name = name; source = .plugins; path = []
        iconID = IconCatalog.folderID; displayName = nil; children = []
    }

    public init(chainNamed name: String, steps: [PluginItem], iconID: String = "rack") {
        id = UUID(); uri = ""; self.name = name; source = .plugins; path = []
        self.iconID = iconID; displayName = nil; chain = steps
    }

    public init(action: LiveAction) {
        id = UUID(); uri = ""; name = action.title; source = .plugins; path = []
        iconID = action.kind.iconID; displayName = nil; self.action = action
    }

    public init(item: PluginItem, iconID: String = IconCatalog.defaultID) {
        id = UUID(); uri = item.uri; name = item.name; source = item.source; path = item.path
        self.iconID = iconID; displayName = nil
    }
}

/// The kinds of track Live has; a category can open by itself on some of them.
public enum TrackType: String, Codable, CaseIterable, Sendable {
    /// `midiInstrument`: a MIDI track that already has an instrument (`midi` = one without).
    case audio, midi, midiInstrument, group, `return`, master

    /// As the Live script tells it: the kind, and whether an instrument is on it.
    init?(script kind: String?, instrument: Bool?) {
        guard let type = kind.flatMap(TrackType.init) else { return nil }
        self = type == .midi && instrument == true ? .midiInstrument : type
    }

    public var label: String {
        switch self {
        case .audio: return Loc.t("Audio-Tracks", "Audio tracks")
        case .midi: return Loc.t("MIDI-Tracks", "MIDI tracks")
        case .midiInstrument: return Loc.t("MIDI-Tracks mit Instrument", "MIDI tracks with an instrument")
        case .group: return Loc.t("Gruppen-Tracks", "Group tracks")
        case .return: return Loc.t("Return-Tracks", "Return tracks")
        case .master: return Loc.t("Master/Main", "Master/Main")
        }
    }
}

public struct Category: Codable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var isFavorites: Bool
    public var entries: [Entry]
    /// Own icon and colour label in the panel's category tabs / column; nil = none (Favorites shows its star).
    public var iconID: String?
    public var colorID: String?
    /// The panel opens on this category when a track of one of these kinds is selected in Live; nil = none.
    public var trackTypes: [TrackType]?
    /// Applies to what is inserted from this category and its folders; nil = no tick.
    public var insertStyle: InsertStyle?

    public init(name: String, isFavorites: Bool = false, entries: [Entry] = []) {
        id = UUID(); self.name = name; self.isFavorites = isFavorites; self.entries = entries
    }
}

public struct ModifierSet: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let cmd = ModifierSet(rawValue: 1 << 0)
    public static let alt = ModifierSet(rawValue: 1 << 1)
    public static let shift = ModifierSet(rawValue: 1 << 2)
    public static let ctrl = ModifierSet(rawValue: 1 << 3)
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: ModifierSet
    public init(keyCode: UInt16, modifiers: ModifierSet) { self.keyCode = keyCode; self.modifiers = modifiers }
}

public struct ShortcutSettings: Codable, Equatable, Sendable {
    /// nil = disabled
    public var closeFocused: KeyCombo?
    /// empty = disabled
    public var closeAll: [KeyCombo]
    /// Opens the quick search window; empty = disabled.
    public var quickSearch: [KeyCombo]
    /// Switches to the next profile; empty = disabled (the default).
    public var nextProfile: [KeyCombo] = []

    public static let `default` = ShortcutSettings(
        closeFocused: KeyCombo(keyCode: 13, modifiers: [.cmd]),
        closeAll: [KeyCombo(keyCode: 13, modifiers: [.cmd, .ctrl]), KeyCombo(keyCode: 53, modifiers: [.cmd])],
        quickSearch: [KeyCombo(keyCode: 49, modifiers: [.ctrl])]
    )

    public init(closeFocused: KeyCombo?, closeAll: [KeyCombo], quickSearch: [KeyCombo] = ShortcutSettings.default.quickSearch) {
        self.closeFocused = closeFocused
        self.closeAll = closeAll
        self.quickSearch = quickSearch
    }

    /// Shortcuts added later get their default in older config files.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        closeFocused = try c.decodeIfPresent(KeyCombo.self, forKey: .closeFocused)
        closeAll = try c.decodeIfPresent([KeyCombo].self, forKey: .closeAll) ?? []
        quickSearch = try c.decodeIfPresent([KeyCombo].self, forKey: .quickSearch) ?? ShortcutSettings.default.quickSearch
        nextProfile = try c.decodeIfPresent([KeyCombo].self, forKey: .nextProfile) ?? []
    }
}

public struct LauncherConfig: Codable, Sendable {
    public var version: Int
    public var categories: [Category]
    public var shortcuts: ShortcutSettings
    public var panelKeys: PanelKeyBindings
    /// nil = follow the macOS language
    public var language: Language?
    /// Color rules by `ColorRule.key` (Live devices, a manufacturer) → `ColorPalette` id.
    public var colorRules: [String: String] = [:]
    /// Pinned / hidden search results per search term.
    public var searchRules: [SearchRule] = []
    /// Key combinations that insert a single plugin, rack or preset.
    public var itemShortcuts: [ItemShortcut] = []
    /// Look of the app's windows.
    public var theme: AppTheme = .original
    /// Where inserted items land and on which tracks.
    public var insert: InsertOptions = .default
    /// Stats page: list panel entries that are hardly used (can be switched off).
    public var showRarelyUsed = true
    /// Entries the user chose to keep although they are rarely used.
    public var keptEntries: [UUID] = []
    /// Local HTTP endpoint for Stream Deck & co. (127.0.0.1 only); off unless switched on.
    public var streamDeckEnabled = false
    /// Width of a panel column and height of an entry (resize grip in the panel).
    public var panelSize = PanelSize.default
    /// Pads per page of the panel (columns × rows).
    public var panelGrid = PanelGridSize.default
    /// Pads in a grid or rows of a list, and the list's size.
    public var panelStyle: PanelStyle = .grid
    public var panelList = PanelListSize.default
    /// The page the panel shows, from the style and its size.
    public var panelPage: PanelPage { PanelPage(style: panelStyle, grid: panelGrid, list: panelList) }
    /// Categories as tabs on top of the panel or as a column on its left.
    public var categoryPlacement: CategoryPlacement = .top
    /// More entries than a page: further pages, or one list that scrolls.
    public var panelOverflow: PanelOverflow = .pages
    /// The colour menu (names and colours) as the user set it up; nil = the built-in labels.
    public var colorLabels: [ColorLabel]?
    /// Highest number given to a colour of the user's own ("c7" → 7), so a removed colour's id is never reused.
    public var lastColorNumber = 0
    /// Palettes the user saved from the colour menu (shown next to the ready-made ones).
    public var savedPalettes: [SavedPalette] = []
    /// The theme's base colours changed by the user; nil = the theme as designed.
    public var themeColors: ThemeColors?
    /// Abbreviations for the search ("c1" → "console 1").
    public var searchAliases: [SearchAlias] = []
    /// List the presets that ship with Live (search and Library).
    public var showLivePresets = true
    /// The welcome window was finished or skipped.
    public var onboardingDone = false
    /// Secret part of every Stream Deck link, so a web page can't trigger commands on the local endpoint.
    public var streamDeckToken = LauncherConfig.newToken()
    /// All profiles (named menus); the active one's menu is `categories`.
    public var profiles: [Profile] = []
    public var activeProfileID = UUID()
    /// Opening plugin windows (shortcuts, title-bar double right-click); nil = defaults, left out of the file.
    public var pluginWindows: PluginWindowSettings?

    /// `pluginWindows` with its defaults filled in.
    public var pluginWindowSettings: PluginWindowSettings {
        get { pluginWindows ?? .default }
        set { pluginWindows = newValue == .default ? nil : newValue }
    }

    /// The click and the keys that open the panel; nil = defaults (double right-click), left out of the file.
    public var openMenu: OpenMenuSettings?

    /// `openMenu` with its defaults filled in.
    public var openMenuSettings: OpenMenuSettings {
        get { openMenu ?? .default }
        set { openMenu = newValue == .default ? nil : newValue }
    }

    /// Searching Live sets; nil = defaults, left out of the file (see `projectSettings`).
    public var projects: ProjectSettings?

    /// Ticks of single plugins, by usage key (shared by a plugin's formats); nil = none, left out of the file.
    public var insertStyles: [String: InsertStyle]?

    /// False = never look for updates; nil = yes, left out of the file (see `checksForUpdates`).
    public var updateCheck: Bool?

    public init(version: Int, categories: [Category], shortcuts: ShortcutSettings, panelKeys: PanelKeyBindings = .default) {
        self.version = version
        self.categories = categories
        self.shortcuts = shortcuts
        self.panelKeys = panelKeys
        ensureProfile()
    }

    /// Fields added later decode with defaults, so older config files keep loading.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        categories = try c.decode([Category].self, forKey: .categories)
        shortcuts = try c.decodeIfPresent(ShortcutSettings.self, forKey: .shortcuts) ?? .default
        panelKeys = try c.decodeIfPresent(PanelKeyBindings.self, forKey: .panelKeys) ?? .default
        language = try c.decodeIfPresent(Language.self, forKey: .language)
        colorRules = try c.decodeIfPresent([String: String].self, forKey: .colorRules) ?? [:]
        searchRules = try c.decodeIfPresent([SearchRule].self, forKey: .searchRules) ?? []
        itemShortcuts = try c.decodeIfPresent([ItemShortcut].self, forKey: .itemShortcuts) ?? []
        theme = (try? c.decodeIfPresent(AppTheme.self, forKey: .theme)) ?? .original
        insert = (try? c.decodeIfPresent(InsertOptions.self, forKey: .insert)) ?? .default
        showRarelyUsed = try c.decodeIfPresent(Bool.self, forKey: .showRarelyUsed) ?? true
        keptEntries = try c.decodeIfPresent([UUID].self, forKey: .keptEntries) ?? []
        streamDeckEnabled = try c.decodeIfPresent(Bool.self, forKey: .streamDeckEnabled) ?? false
        panelSize = (try? c.decodeIfPresent(PanelSize.self, forKey: .panelSize)) ?? .default
        panelGrid = (try? c.decodeIfPresent(PanelGridSize.self, forKey: .panelGrid)) ?? .default
        categoryPlacement = (try? c.decodeIfPresent(CategoryPlacement.self, forKey: .categoryPlacement)) ?? .top
        panelStyle = (try? c.decodeIfPresent(PanelStyle.self, forKey: .panelStyle)) ?? .grid
        panelList = (try? c.decodeIfPresent(PanelListSize.self, forKey: .panelList)) ?? .default
        panelOverflow = (try? c.decodeIfPresent(PanelOverflow.self, forKey: .panelOverflow)) ?? .pages
        colorLabels = try? c.decodeIfPresent([ColorLabel].self, forKey: .colorLabels)
        lastColorNumber = (try? c.decodeIfPresent(Int.self, forKey: .lastColorNumber)) ?? 0
        savedPalettes = (try? c.decodeIfPresent([SavedPalette].self, forKey: .savedPalettes)) ?? []
        themeColors = try? c.decodeIfPresent(ThemeColors.self, forKey: .themeColors)
        searchAliases = (try? c.decodeIfPresent([SearchAlias].self, forKey: .searchAliases)) ?? []
        showLivePresets = (try? c.decodeIfPresent(Bool.self, forKey: .showLivePresets)) ?? true
        onboardingDone = try c.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? false
        streamDeckToken = try c.decodeIfPresent(String.self, forKey: .streamDeckToken) ?? LauncherConfig.newToken()
        profiles = try c.decodeIfPresent([Profile].self, forKey: .profiles) ?? []
        activeProfileID = try c.decodeIfPresent(UUID.self, forKey: .activeProfileID) ?? UUID()
        pluginWindows = try? c.decodeIfPresent(PluginWindowSettings.self, forKey: .pluginWindows)
        openMenu = try? c.decodeIfPresent(OpenMenuSettings.self, forKey: .openMenu)
        projects = try? c.decodeIfPresent(ProjectSettings.self, forKey: .projects)
        insertStyles = try? c.decodeIfPresent([String: InsertStyle].self, forKey: .insertStyles)
        updateCheck = try? c.decodeIfPresent(Bool.self, forKey: .updateCheck)
        ensureProfile()
    }

    public static let currentVersion = 4

    public static func makeDefault() -> LauncherConfig {
        LauncherConfig(
            version: currentVersion,
            categories: [Category(name: "Favorites", isFavorites: true), Category(name: "Instruments"), Category(name: "Effects")],
            shortcuts: .default
        )
    }
}
