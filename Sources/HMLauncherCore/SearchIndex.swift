import Foundation

/// What searching needs from Live's plugin list, worked out once and shared by the panel and the quick search.
/// Building it costs ~50–130 ms for ~3,500 items (merging formats, sorting, guessing icons), so it is rebuilt only
/// when the plugin list or the menu changes — not on every double-right-click or ⌃Space.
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
        resolver = EntryResolver.Index(items)
        let keys = PluginVariants.Keys(items)
        var usageKey: [String: String] = [:]
        for item in items { usageKey[item.uri] = keys.key(item) }
        self.usageKey = usageKey
        let groups = PluginVariants.collapse(items)
        var alternatives: [String: [PluginItem]] = [:]
        for g in groups where g.variants.count > 1 { alternatives[keys.key(g.preferred)] = Array(g.variants.dropFirst()) }
        alternativesByKey = alternatives
        // Merged Mono/Stereo versions show the plain name ("REDD17"); a single version keeps its full name.
        let titled = groups.map { g in (item: g.preferred, title: g.channels.isEmpty ? g.preferred.name : PluginVariants.channel(g.preferred.name).base) }
        let rows = titled
            .sorted { a, b in
                let (pa, pb) = (a.item.source == .livePresets, b.item.source == .livePresets)
                return pa != pb ? pb : a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
            .map { entry -> PanelRow in
                let item = entry.item
                return PanelRow(uri: item.uri, name: item.name, source: item.source, path: item.path,
                         iconID: IconGuesser.guess(item), title: entry.title, isAvailable: true,
                         isGlobal: true, usageKey: keys.key(item), colorID: config.colorID(for: item),
                         isNew: newURIs.contains(item.uri))
            }
        globalRows = rows
        globalPrepared = rows.map { SearchMatcher.Prepared($0.title) }
        let vendors = PluginGrouping.knownVendors(items)
        let prepared = Dictionary(uniqueKeysWithValues: vendors.map { ($0, SearchMatcher.Prepared($0)) })
        self.vendors = vendors
        vendorPrepared = prepared
        globalVendors = rows.map { Self.vendor(of: $0, vendors, prepared) }
        globalPopularity = rows.map { Popularity.score($0.title) }
        var byKey: [String: Int] = [:]
        for (i, r) in rows.enumerated() where byKey[r.usageKey] == nil { byKey[r.usageKey] = i }
        rowIndexByKey = byKey
    }

    /// The manufacturer of a menu row, for the search.
    public func vendor(of row: PanelRow) -> SearchMatcher.Prepared? { Self.vendor(of: row, vendors, vendorPrepared) }

    private static func vendor(of row: PanelRow, _ known: [String], _ prepared: [String: SearchMatcher.Prepared]) -> SearchMatcher.Prepared? {
        guard !row.uri.isEmpty else { return nil }
        let item = PluginItem(uri: row.uri, name: row.name, source: row.source, path: row.path)
        return PluginGrouping.searchVendor(of: item, known: known).map { prepared[$0] ?? SearchMatcher.Prepared($0) }
    }

    /// The whole list's hits for a search, best first: match quality, then `uses`, then how well known it is, then
    /// alphabetical. Live's own presets come after all others and are found by name or device, not by kind ("comp").
    func globalHits(_ query: SearchMatcher.Prepared, tags: Set<String>, excluding shown: Set<String>, uses: (PanelRow) -> Int) -> [PanelRow] {
        var hits: [(row: PanelRow, score: Int, uses: Int, popularity: Int)] = []
        for (i, r) in globalRows.enumerated() where !shown.contains(r.usageKey) {
            let tagIcons = r.source == .livePresets ? [] : tags
            if let score = SearchMatcher.score(globalPrepared[i], query, vendor: globalVendors[i], iconID: r.iconID, tagIcons: tagIcons) {
                hits.append((r, score, uses(r), globalPopularity[i]))
            }
        }
        hits.sort { a, b in  // stable: the rows' own order last
            let (pa, pb) = (a.row.source == .livePresets, b.row.source == .livePresets)
            if pa != pb { return pb }
            if a.score != b.score { return a.score > b.score }
            return a.uses != b.uses ? a.uses > b.uses : a.popularity > b.popularity
        }
        return hits.map(\.row)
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
