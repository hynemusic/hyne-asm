import Foundation

public struct PanelRow: Equatable, Sendable {
    public let uri: String
    public let name: String
    public let source: ItemSource
    public let path: [String]
    public var iconID: String
    public let title: String
    public let isAvailable: Bool
    /// Set for folder rows: activating them opens the folder instead of inserting.
    public var folderID: UUID? = nil
    public var childCount: Int = 0
    /// A search hit from the whole plugin list, shown after the category's own hits.
    public var isGlobal: Bool = false
    /// Counts inserts per plugin (shared by its formats).
    public var usageKey: String = ""
    /// Color label (`ColorPalette` id), already resolved against the color rules.
    public var colorID: String? = nil
    /// A chain: the URIs to insert, in order.
    public var chain: [String]? = nil
    /// A Live action to run instead of inserting.
    public var action: LiveAction? = nil
    /// Not yet filed or inserted, first seen recently.
    public var isNew: Bool = false
    /// A separator line (title = its text, may be empty): never picked, highlighted or inserted.
    public var isSeparator: Bool = false
    /// Ticks of the category and folder this row is picked from; empty for search hits.
    public var placeStyle = InsertStyle()
    /// A chain: the ticks of its steps.
    public var stepStyles: [InsertStyle] = []
    /// A track template: creates this track for the chain.
    public var track: TrackTemplate? = nil
}

extension PanelRow {
    /// Row for a separator, chain or Live action entry; nil for plugins and folders.
    static func special(_ e: Entry, index: SearchIndex, colorID: String?) -> PanelRow? {
        if e.isSeparator {
            return PanelRow(uri: "", name: e.name, source: e.source, path: [], iconID: e.iconID, title: e.title,
                            isAvailable: false, usageKey: "separator:\(e.id)", isSeparator: true)
        }
        if let action = e.action {
            return PanelRow(uri: "", name: e.name, source: e.source, path: [], iconID: e.iconID, title: e.title,
                            isAvailable: true, usageKey: "action|" + e.title.lowercased(), colorID: colorID, action: action)
        }
        if let steps = e.chain {
            let uris = steps.map { index.resolver.resolve(Entry(item: $0))?.uri }
            return PanelRow(uri: "", name: e.name, source: e.source, path: [], iconID: e.iconID, title: e.title,
                            isAvailable: (e.track != nil || !uris.isEmpty) && !uris.contains(nil), usageKey: "chain|" + e.title.lowercased(),
                            colorID: colorID, chain: uris.compactMap { $0 }, stepStyles: e.chainStyles ?? [], track: e.track)
        }
        return nil
    }
}

/// One tab per category. (An "All" tab drew every installed plugin at once and froze the panel;
/// typing searches all plugins instead.)
public enum PanelTab: Hashable, Sendable {
    case category(UUID, String)
}

public enum PanelKey: Equatable, Sendable {
    case digit(Int), character(Character)
    case backspace, left, right, tab, up, down, returnKey, escape
    /// Text editing in the filter / quick search: ⌘A, ⌥⌫, ⌘⌫.
    case selectAll, deleteWord, deleteToStart
    /// Moving the text cursor in the quick search (⌥←, ⌥→, Home, End) and forward delete; the panel has none of these.
    case wordLeft, wordRight, home, end, deleteForward
}

public enum PanelAction: Equatable, Sendable {
    case none, close
    case insert(PanelRow)
    /// Quick search only: open a set in Live / there is no project folder yet.
    case openSet(LiveSet), chooseProjectFolder
}

public struct PanelState {
    private let config: LauncherConfig
    /// Shared, prebuilt view of the plugin list (see `SearchIndex`).
    private let search: SearchIndex
    private let usage: [String: Int]
    public private(set) var tabs: [PanelTab]
    public private(set) var selectedTab: Int { didSet { if selectedTab != oldValue { refreshRows() } } }
    private var input = TextInput() { didSet { if input.text != oldValue.text { refreshRows() } } }
    public var filter: String { input.text }
    /// ⌘A selected the whole filter (drawn highlighted; the next key replaces it).
    public var isFilterSelected: Bool { input.isAllSelected }
    public private(set) var highlighted: Int?
    /// The folder shown instead of the category's top level.
    public private(set) var openFolderID: UUID? { didSet { if openFolderID != oldValue { refreshRows() } } }
    /// What the panel shows (see `computeRows`). Kept, not recomputed on every read: the panel reads it many
    /// times per redraw, and with a search each computation ranks the whole plugin list.
    public private(set) var rows: [PanelRow] = []

    public init(config: LauncherConfig, index: SearchIndex, selectedTab: Int = 0, usage: [String: Int] = [:]) {
        self.usage = usage
        self.config = config.categoryPlacement == .hidden ? config.favoritesOnly : config
        search = index
        tabs = self.config.categories.map { .category($0.id, $0.name) }
        self.selectedTab = min(max(selectedTab, 0), tabs.count - 1)
        rows = computeRows()
    }

    private mutating func refreshRows() { rows = computeRows() }

    /// Builds the index on the spot (tests, one-off use).
    public init(config: LauncherConfig, items: [PluginItem], selectedTab: Int = 0, usage: [String: Int] = [:]) {
        self.init(config: config, index: SearchIndex(items: items, config: config), selectedTab: selectedTab, usage: usage)
    }

    /// Without a filter: the category's top level (plugins and folders) or the open folder's plugins, in the
    /// user's order. With a filter: the category's hits (reaching into folders), then hits from all plugins —
    /// each ranked by match quality, then by how often the plugin was inserted.
    private func computeRows() -> [PanelRow] {
        let entries = categoryEntries
        var candidates: [PanelRow]
        if let openFolderID {
            guard !filter.isEmpty else { return folderRows(openFolderID) }
            candidates = (entries.first { $0.id == openFolderID }?.children ?? []).map(row)
        } else {
            candidates = filter.isEmpty ? placed(entries, in: nil)
                : entries.flatMap { e in e.isFolder ? [row(e)] + (e.children ?? []).map(row) : [row(e)] }
        }
        guard !filter.isEmpty else { return candidates }
        candidates.removeAll(where: \.isSeparator)
        // An abbreviation ("c1" → "console 1") leads with the hits for what it stands for, then the plain hits.
        guard let expanded = SearchTuning.expand(filter, aliases: config.searchAliases) else {
            return searchRows(filter, candidates: candidates)
        }
        let lead = searchRows(expanded, candidates: candidates)
        let shown = Set(lead.map(\.usageKey))
        return lead + searchRows(filter, candidates: candidates).filter { !shown.contains($0.usageKey) }
    }

    private func searchRows(_ filter: String, candidates: [PanelRow]) -> [PanelRow] {
        let query = SearchMatcher.Prepared(filter)
        let tags = SearchVocabulary.icons(for: filter)
        let rule = SearchTuning.rule(for: filter, in: config.searchRules)
        let ranked = candidates.enumerated()
            .compactMap { i, r in SearchMatcher.score(SearchMatcher.Prepared(r.title), query, vendor: search.vendor(of: r), iconID: r.iconID, tagIcons: tags).map { (r, $0, i) } }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                if uses(a.0) != uses(b.0) { return uses(a.0) > uses(b.0) }
                let (pa, pb) = (Popularity.score(a.0.title), Popularity.score(b.0.title))
                return pa != pb ? pa > pb : a.2 < b.2
            }
            .map(\.0)
        // The user's search rules: hidden results go, pinned ones lead (in the category part and in "all plugins").
        let local = SearchTuning.apply(ranked, key: \.usageKey, rule: rule)
        let excluded = Set(local.map(\.usageKey)).union(rule?.hidden ?? [])
        let global = SearchTuning.apply(globalMatches(filter, excluding: excluded, limit: Self.maxGlobalResults, markGlobal: true),
                                        key: \.usageKey, rule: rule) { key in
            excluded.contains(key) ? nil : search.globalRow(forKey: key)
        }
        return local + global
    }

    public static let maxGlobalResults = 50

    private func uses(_ row: PanelRow) -> Int { usage[row.usageKey] ?? 0 }

    /// Hits from every installed plugin (one row per plugin), plugins already shown left out.
    private func globalMatches(_ filter: String, excluding shown: Set<String>, limit: Int?, markGlobal: Bool) -> [PanelRow] {
        search.globalHits(SearchMatcher.Prepared(filter), tags: SearchVocabulary.icons(for: filter), excluding: shown, uses: uses, limit: limit ?? .max)
    }

    /// The plugins of a folder in the current category, for the side list that opens on hover.
    public func folderRows(_ folderID: UUID) -> [PanelRow] {
        guard let folder = categoryEntries.first(where: { $0.id == folderID }) else { return [] }
        return placed(folder.children ?? [], in: folder)
    }

    /// Rows with the ticks of the place they are picked from. Search hits don't get them: they come from the search.
    private func placed(_ entries: [Entry], in folder: Entry?) -> [PanelRow] {
        let style = InsertStyle().union(category?.insertStyle).union(folder?.insertStyle)
        guard !style.isEmpty else { return entries.map(row) }
        return entries.map { var row = row($0); row.placeStyle = style; return row }
    }

    public var openFolderName: String? {
        guard let openFolderID else { return nil }
        return categoryEntries.first { $0.id == openFolderID }?.title
    }

    private var category: Category? {
        guard tabs.indices.contains(selectedTab), case .category(let id, _) = tabs[selectedTab] else { return nil }
        return config.categories.first { $0.id == id }
    }

    private var categoryEntries: [Entry] { category?.entries ?? [] }

    private func row(_ e: Entry) -> PanelRow {
        if e.isFolder {
            return PanelRow(uri: "", name: e.name, source: e.source, path: [], iconID: e.iconID, title: e.title,
                            isAvailable: true, folderID: e.id, childCount: e.children?.filter { !$0.isSeparator }.count ?? 0, usageKey: "folder:\(e.id)",
                            colorID: config.colorID(for: e))
        }
        if let special = PanelRow.special(e, index: search, colorID: config.colorID(for: e)) { return special }
        let resolved = search.resolver.resolve(e)
        let uri = resolved?.uri ?? e.uri
        return PanelRow(uri: uri, name: e.name, source: e.source, path: resolved?.path ?? e.path,
                        iconID: e.iconID, title: e.title, isAvailable: resolved != nil, usageKey: search.usageKey(uri: uri, source: e.source),
                        colorID: config.colorID(for: e))
    }

    public mutating func selectTab(_ index: Int) {
        selectedTab = (index % tabs.count + tabs.count) % tabs.count
        input = TextInput()
        highlighted = nil
        openFolderID = nil
    }

    public mutating func openFolder(_ id: UUID) {
        openFolderID = id
        input = TextInput()
        highlighted = nil
    }

    public mutating func closeFolder() {
        openFolderID = nil
        input = TextInput()
        highlighted = nil
    }

    /// The panel's page on show and how many pads a page has: digit keys 1–9 pick from its first nine.
    public var page = 0
    public var pageSize = 9
    /// How the pages are laid out; needed once separators break them up. Nil = plain pages of `pageSize`.
    public var pageShape: PanelPage?
    /// Rows without the separator lines.
    public var entryCount: Int { rows.reduce(0) { $0 + ($1.isSeparator ? 0 : 1) } }
    /// Where every row sits, separators included.
    public var layout: PanelLayout {
        PanelLayout(separators: rows.map(\.isSeparator), page: pageShape ?? PanelPage(columns: 1, rows: pageSize, columnMajor: true))
    }

    public mutating func handle(_ key: PanelKey) -> PanelAction {
        switch key {
        case .digit(let d) where filter.isEmpty:
            guard (1...9).contains(d), d <= pageSize else { return .none }
            guard rows.contains(where: \.isSeparator) else { return insert(at: page * pageSize + d - 1) }
            return layout.row(slot: d - 1, page: page).map { insert(at: $0) } ?? .none
        case .backspace where filter.isEmpty && openFolderID != nil:
            closeFolder()
            return .none
        case .left:
            selectTab(selectedTab - 1)
        case .right, .tab:
            selectTab(selectedTab + 1)
        case .down:
            input.deselect()
            highlighted = rows.indices.dropFirst(highlighted.map { $0 + 1 } ?? 0).first { !rows[$0].isSeparator } ?? highlighted
        case .up:
            input.deselect()
            guard let h = highlighted else { highlighted = rows.firstIndex { !$0.isSeparator }; break }
            highlighted = rows.indices.prefix(h).last { !rows[$0].isSeparator } ?? h
        case .returnKey:
            if let h = highlighted { return insert(at: h) }
            return filter.isEmpty ? .none : insert(at: 0)
        case .escape:
            if openFolderID != nil { closeFolder(); return .none }
            return .close
        case .wordLeft, .wordRight, .home, .end, .deleteForward:
            break   // the filter has no text cursor
        default:
            if input.apply(key) { highlighted = nil }
        }
        return .none
    }

    /// Folder rows open; plugin rows insert.
    private mutating func insert(at index: Int) -> PanelAction {
        let rows = self.rows
        guard rows.indices.contains(index), rows[index].isAvailable else { return .none }
        if let folder = rows[index].folderID {
            openFolder(folder)
            return .none
        }
        return .insert(rows[index])
    }
}

public extension LauncherConfig {
    /// The menu with categories switched off ("LES" style): only Favorites is in the panel, one long list whose
    /// folders open beside it. The other categories stay in Settings (greyed out) and are still found by the search.
    var favoritesOnly: LauncherConfig {
        var c = self
        if let favorites = categories.first(where: \.isFavorites) { c.categories = [favorites] }
        return c
    }
}
