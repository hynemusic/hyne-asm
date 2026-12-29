import Foundation

/// What searching needs from Live's plugin list, worked out once and shared by the panel and the quick search.
/// Rebuilt only when the plugin list or the menu changes — not on every double-right-click or ⌃Space. The costly part
/// (`ListIndex`) depends on the plugin list alone and is kept, so a changed menu only takes a new round of colours.
public final class SearchIndex: @unchecked Sendable {
    public let resolver: EntryResolver.Index
    /// uri → usage key (all formats of a plugin share one key).
    public let usageKey: [String: String]
    /// One row per plugin in its best format, alphabetical (Live's own presets after everything else), icon guessed, colour resolved, marked as a global hit.
    public let globalRows: [PanelRow]
    public let globalPrepared: [SearchMatcher.Prepared]
    /// Manufacturer per global row (the device for Live's own presets); nil for Live's devices, own presets and VST2 plugins that don't name theirs.
    public let globalVendors: [SearchMatcher.Prepared?]
    private let vendors: [String]
    private let vendorPrepared: [String: SearchMatcher.Prepared]
    /// `Popularity.score` per global row (tie-break after the user's own counts).
    public let globalPopularity: [Int]
    private let rowIndexByKey: [String: Int]
    /// Other versions of a plugin (formats, Mono/Stereo), for "Insert as …"; only for plugins that have some.
    private let alternativesByKey: [String: [PluginItem]]

    public init(items: [PluginItem], config: LauncherConfig, newURIs: Set<String> = []) {
        let list = ListIndex.of(items)
        resolver = list.resolver
        usageKey = list.usageKey
        alternativesByKey = list.alternatives
        globalRows = zip(list.rows, list.items).map { row, item in
            let color = config.colorID(for: item), isNew = newURIs.contains(item.uri)
            guard color != nil || isNew else { return row }
            var row = row
            row.colorID = color
            row.isNew = isNew
            return row
        }
        globalPrepared = list.prepared
        globalVendors = list.rowVendors
        vendors = list.vendors
        vendorPrepared = list.vendorPrepared
        globalPopularity = list.popularity
        rowIndexByKey = list.rowIndexByKey
    }

    /// The manufacturer of a menu row, for the search.
    public func vendor(of row: PanelRow) -> SearchMatcher.Prepared? { Self.vendor(of: row, vendors, vendorPrepared) }

    fileprivate static func vendor(of row: PanelRow, _ known: [String], _ prepared: [String: SearchMatcher.Prepared]) -> SearchMatcher.Prepared? {
        guard !row.uri.isEmpty else { return nil }
        let item = PluginItem(uri: row.uri, name: row.name, source: row.source, path: row.path)
        return PluginGrouping.searchVendor(of: item, known: known).map { prepared[$0] ?? SearchMatcher.Prepared($0) }
    }

    /// The whole list's hits for a search, best first: match quality, then `uses`, then how well known it is, then
    /// alphabetical. Live's own presets come after all others and are found by name or device, not by kind ("comp").
    func globalHits(_ query: SearchMatcher.Prepared, tags: Set<String>, excluding shown: Set<String>, uses: (PanelRow) -> Int, limit: Int = .max) -> [PanelRow] {
        struct Hit { let index: Int, isLivePreset: Bool, score: Int, uses: Int, popularity: Int }
        var hits: [Hit] = []
        for i in globalRows.indices {
            let isLivePreset = globalRows[i].source == .livePresets
            guard let score = SearchMatcher.score(globalPrepared[i], query, vendor: globalVendors[i], iconID: globalRows[i].iconID,
                                                  tagIcons: isLivePreset ? [] : tags),
                  shown.isEmpty || !shown.contains(globalRows[i].usageKey) else { continue }
            hits.append(Hit(index: i, isLivePreset: isLivePreset, score: score, uses: uses(globalRows[i]), popularity: globalPopularity[i]))
        }
        hits.sort { a, b in
            if a.isLivePreset != b.isLivePreset { return b.isLivePreset }
            if a.score != b.score { return a.score > b.score }
            if a.uses != b.uses { return a.uses > b.uses }
            return a.popularity != b.popularity ? a.popularity > b.popularity : a.index < b.index
        }
        return hits.prefix(limit).map { globalRows[$0.index] }
    }

    /// The usage key of a menu entry's item; Live's presets have one even while they are hidden from the list.
    public func usageKey(uri: String, source: ItemSource) -> String {
        usageKey[uri] ?? (source == .livePresets && !uri.isEmpty ? "preset|" + uri : uri)
    }

    public func alternatives(forKey key: String) -> [PluginItem] { alternativesByKey[key] ?? [] }

    public func globalRow(forKey key: String) -> PanelRow? {
        rowIndexByKey[key].map { globalRows[$0] }
    }
}

/// The part of the search index that only depends on the plugin list: merged formats, order, icons, names ready for matching.
private final class ListIndex: @unchecked Sendable {
    let source: [PluginItem]
    let resolver: EntryResolver.Index
    let usageKey: [String: String]
    let alternatives: [String: [PluginItem]]
    /// The preferred item of every row.
    let items: [PluginItem]
    /// Without colours and NEW marks.
    let rows: [PanelRow]
    let prepared: [SearchMatcher.Prepared]
    let vendors: [String]
    let vendorPrepared: [String: SearchMatcher.Prepared]
    let rowVendors: [SearchMatcher.Prepared?]
    let popularity: [Int]
    let rowIndexByKey: [String: Int]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: ListIndex?

    /// The one for this list, built once. (Comparing the lists costs nothing while they are the same array.)
    static func of(_ items: [PluginItem]) -> ListIndex {
        lock.lock()
        let known = last
        lock.unlock()
        if let known, known.source == items { return known }
        let fresh = ListIndex(items)
        lock.lock()
        last = fresh
        lock.unlock()
        return fresh
    }

    private init(_ items: [PluginItem]) {
        source = items
        resolver = EntryResolver.Index(items)
        let naming = PluginVariants.Keys(items)
        let keys = items.map(naming.key)
        usageKey = Dictionary(zip(items.lazy.map(\.uri), keys), uniquingKeysWith: { $1 })
        let groups = PluginVariants.collapse(items, keys: keys)
        alternatives = Dictionary(groups.lazy.filter { $0.group.variants.count > 1 }.map { ($0.key, Array($0.group.variants.dropFirst())) },
                                  uniquingKeysWith: { $1 })
        // Merged Mono/Stereo versions show the plain name ("REDD17"); a single version keeps its full name.
        let sorted = groups
            .map { key, g in (key: key, item: g.preferred, isPreset: g.preferred.source == .livePresets,
                              title: g.variants.count == 1 || g.channels.isEmpty ? g.preferred.name : PluginVariants.channel(g.preferred.name).base) }
            .sorted { a, b in
                a.isPreset != b.isPreset ? b.isPreset : a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
        self.items = sorted.map(\.item)
        let rows = sorted.map { r in
            PanelRow(uri: r.item.uri, name: r.item.name, source: r.item.source, path: r.item.path, iconID: IconGuesser.guess(r.item),
                     title: r.title, isAvailable: true, isGlobal: true, usageKey: r.key)
        }
        self.rows = rows
        prepared = rows.map { SearchMatcher.Prepared($0.title) }
        let vendors = PluginGrouping.knownVendors(items)
        let vendorPrepared = Dictionary(uniqueKeysWithValues: vendors.map { ($0, SearchMatcher.Prepared($0)) })
        self.vendors = vendors
        self.vendorPrepared = vendorPrepared
        rowVendors = rows.map { SearchIndex.vendor(of: $0, vendors, vendorPrepared) }
        popularity = rows.map { Popularity.score($0.title) }
        rowIndexByKey = Dictionary(rows.enumerated().map { ($1.usageKey, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
