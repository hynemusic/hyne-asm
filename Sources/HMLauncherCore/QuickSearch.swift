import Foundation

public struct QuickResult: Equatable, Sendable {
    public let row: PanelRow
    /// Where the plugin is filed ("Effects / UAD"); nil for hits from the whole plugin list.
    public let place: String?
}

/// The ⌃Space search: every category (and folder) first, then all installed plugins, ranked by match quality
/// and insert count. With nothing typed it offers the most used plugins (or Favorites when nothing is used yet).
public struct QuickSearch {
    public static let maxResults = 30
    public static let maxSuggestions = 8

    private let local: [(row: PanelRow, place: String, prepared: SearchMatcher.Prepared, vendor: SearchMatcher.Prepared?, order: Int)]
    private let index: SearchIndex
    private let favorites: [QuickResult]
    private let usage: [String: Int]
    private let rules: [SearchRule]
    private let aliases: [SearchAlias]

    /// Builds the index on the spot (tests, one-off use).
    public init(config: LauncherConfig, items: [PluginItem], usage: [String: Int]) {
        self.init(config: config, index: SearchIndex(items: items, config: config), usage: usage)
    }

    public init(config: LauncherConfig, index: SearchIndex, usage: [String: Int]) {
        self.usage = usage
        self.index = index
        rules = config.searchRules
        aliases = config.searchAliases

        func row(_ e: Entry) -> PanelRow {
            if let special = PanelRow.special(e, index: index, colorID: config.colorID(for: e)) { return special }
            let resolved = index.resolver.resolve(e)
            let uri = resolved?.uri ?? e.uri
            return PanelRow(uri: uri, name: e.name, source: e.source, path: resolved?.path ?? e.path, iconID: e.iconID,
                            title: e.title, isAvailable: resolved != nil,
                            usageKey: index.usageKey(uri: uri, source: e.source), colorID: config.colorID(for: e))
        }

        var seen = Set<String>()
        var local: [(PanelRow, String, SearchMatcher.Prepared, SearchMatcher.Prepared?, Int)] = []
        for category in config.categories {
            for e in category.entries {
                let filed: [(Entry, String)] = e.isFolder
                    ? (e.children ?? []).map { ($0, "\(category.name) / \(e.title)") }
                    : [(e, category.name)]
                for (entry, place) in filed where !entry.isSeparator {
                    let r = row(entry)
                    guard seen.insert(r.usageKey).inserted else { continue }
                    local.append((r, place, SearchMatcher.Prepared(r.title), index.vendor(of: r), local.count))
                }
            }
        }
        self.local = local
        let favoritesCategory = config.categories.first(where: \.isFavorites)
        favorites = (favoritesCategory?.entries ?? []).filter { !$0.isFolder && !$0.isSeparator }
            .prefix(Self.maxSuggestions).map { QuickResult(row: row($0), place: favoritesCategory?.name) }
    }

    private func uses(_ r: PanelRow) -> Int { usage[r.usageKey] ?? 0 }

    public func results(_ query: String) -> [QuickResult] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return suggestions }
        // An abbreviation ("c1" → "console 1") leads with the hits for what it stands for, then the plain hits.
        guard let expanded = SearchTuning.expand(query, aliases: aliases) else { return hits(query) }
        let lead = hits(expanded)
        let shown = Set(lead.map(\.row.usageKey))
        return Array((lead + hits(query).filter { !shown.contains($0.row.usageKey) }).prefix(Self.maxResults))
    }

    private func hits(_ query: String) -> [QuickResult] {
        let q = SearchMatcher.Prepared(query)
        let tags = SearchVocabulary.icons(for: query)
        // Ranking: match quality (name > typo > kind), then the user's insert count, then how well known it is.
        let localHits = local.compactMap { l in SearchMatcher.score(l.prepared, q, vendor: l.vendor, iconID: l.row.iconID, tagIcons: tags).map { (l, $0) } }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                if uses(a.0.row) != uses(b.0.row) { return uses(a.0.row) > uses(b.0.row) }
                let (pa, pb) = (Popularity.score(a.0.row.title), Popularity.score(b.0.row.title))
                return pa != pb ? pa > pb : a.0.order < b.0.order
            }
            .map { QuickResult(row: $0.0.row, place: $0.0.place) }
        let shown = Set(localHits.map(\.row.usageKey))
        let rule = SearchTuning.rule(for: query, in: rules)
        // Without a rule nothing is hidden or moved: no more hits than fit are needed.
        let globalHits = index.globalHits(q, tags: tags, excluding: shown, uses: uses, limit: rule == nil ? Self.maxResults : .max).map { QuickResult(row: $0, place: nil) }
        // The user's search rules: hidden results go, pinned ones lead (even if their name doesn't match).
        let shaped = SearchTuning.apply(localHits + globalHits, key: \.row.usageKey, rule: rule) { key in
            if let l = local.first(where: { $0.row.usageKey == key }) { return QuickResult(row: l.row, place: l.place) }
            return index.globalRow(forKey: key).map { QuickResult(row: $0, place: nil) }
        }
        return Array(shaped.prefix(Self.maxResults))
    }

    /// Most used plugins first; without any history, the Favorites.
    private var suggestions: [QuickResult] {
        let byUse = (local.map { ($0.row, Optional($0.place)) } + index.globalRows.map { ($0, nil as String?) })
            .filter { uses($0.0) > 0 }
        var seen = Set<String>()
        let ranked = byUse.sorted { uses($0.0) > uses($1.0) }
            .filter { seen.insert($0.0.usageKey).inserted }
            .prefix(Self.maxSuggestions)
            .map { QuickResult(row: $0.0, place: $0.1) }
        return ranked.isEmpty ? favorites : Array(ranked)
    }
}

/// What the quick search looks through.
public enum QuickSearchMode: Equatable, Sendable { case plugins, projects }

/// Typing and keys of the quick search window.
public struct QuickSearchState {
    private let search: QuickSearch
    private var input = TextInput()
    public var query: String { input.text }
    /// ⌘A selected the whole query (drawn highlighted; the next key replaces it).
    public var isQuerySelected: Bool { input.isAllSelected }
    /// Where the text cursor stands, in characters from the start.
    public var cursor: Int { input.cursor }
    public private(set) var highlighted = 0
    public private(set) var results: [QuickResult]

    private var projects: ProjectIndex
    private let settings: ProjectSettings
    public private(set) var mode: QuickSearchMode
    /// The sets found while `mode` is `.projects`.
    public private(set) var setResults: [LiveSet] = []

    public init(search: QuickSearch, projects: ProjectIndex = ProjectIndex(), settings: ProjectSettings = ProjectSettings(),
                mode: QuickSearchMode = .plugins) {
        self.search = search
        self.projects = projects
        self.settings = settings
        self.mode = mode
        results = search.results("")
        refresh()
    }

    /// Projects are searched, but no folder is set up yet.
    public var needsProjectFolder: Bool { mode == .projects && settings.folders.isEmpty }

    /// What to type to get to the projects, for the empty field.
    public var hint: String? {
        guard mode == .plugins, query.isEmpty, !settings.trigger.isEmpty else { return nil }
        return settings.triggerLabel
    }

    public func needsPath(_ set: LiveSet) -> Bool { projects.needsPath(set) }

    /// The folders were read again while the window is open.
    public mutating func update(projects: ProjectIndex) {
        self.projects = projects
        refresh()
        highlighted = min(highlighted, max(count - 1, 0))
    }

    private var count: Int { mode == .plugins ? results.count : setResults.count }

    private mutating func refresh() {
        switch mode {
        case .plugins: results = search.results(query)
        case .projects: setResults = settings.folders.isEmpty ? [] : projects.search(query, showBackups: settings.showBackups)
        }
    }

    private mutating func go(to mode: QuickSearchMode) {
        self.mode = mode
        input = TextInput()
        highlighted = 0
        refresh()
    }

    /// Only typing can complete the trigger, and only when nothing else is in the field.
    private func completesTrigger(_ key: PanelKey) -> Bool {
        switch key {
        case .character, .digit: return mode == .plugins && !settings.trigger.isEmpty && query == settings.trigger
        default: return false
        }
    }

    public mutating func handle(_ key: PanelKey) -> PanelAction {
        switch key {
        case .down:
            input.deselect()
            highlighted = min(highlighted + 1, max(count - 1, 0))
        case .up:
            input.deselect()
            highlighted = max(highlighted - 1, 0)
        case .returnKey where mode == .projects:
            if needsProjectFolder { return .chooseProjectFolder }
            return setResults.indices.contains(highlighted) ? .openSet(setResults[highlighted]) : .none
        case .backspace where mode == .projects && query.isEmpty:
            go(to: .plugins)
        case .returnKey:
            guard results.indices.contains(highlighted), results[highlighted].row.isAvailable else { return .none }
            return .insert(results[highlighted].row)
        case .escape: return .close
        case .tab: break
        default:
            let before = query
            if input.apply(key), query != before {
                if completesTrigger(key) { go(to: .projects); break }
                refresh()
                highlighted = 0
            }
        }
        return .none
    }

    /// A click into the query text.
    public mutating func placeCursor(at position: Int) { input.placeCursor(at: position) }

    public mutating func highlight(_ index: Int) {
        if (0..<count).contains(index) { highlighted = index }
    }

}
