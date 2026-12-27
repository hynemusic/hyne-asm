import Foundation

/// What searching needs from Live's plugin list, worked out once and shared by the panel and the quick search.
/// Building it costs ~50–130 ms for ~3,500 items (merging formats, sorting, guessing icons), so it is rebuilt only
/// when the plugin list or the menu changes — not on every double-right-click or ⌃Space.
public final class SearchIndex: @unchecked Sendable {
    public let resolver: EntryResolver.Index
    /// uri → usage key (all formats of a plugin share one key).
    public let usageKey: [String: String]
    /// One row per plugin in its best format, alphabetical, icon guessed, colour resolved, marked as a global hit.
    public let globalRows: [PanelRow]
    public let globalPrepared: [SearchMatcher.Prepared]
    /// Manufacturer per global row; nil for Live's own devices, presets and VST2 plugins that don't name theirs.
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
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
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
        guard row.source == .plugins, !row.uri.isEmpty else { return nil }
        let item = PluginItem(uri: row.uri, name: row.name, source: row.source, path: row.path)
        return PluginGrouping.vendor(of: item, known: known).map { prepared[$0] ?? SearchMatcher.Prepared($0) }
    }

    public func alternatives(forKey key: String) -> [PluginItem] { alternativesByKey[key] ?? [] }

    public func globalRow(forKey key: String) -> PanelRow? {
        rowIndexByKey[key].map { globalRows[$0] }
    }
}
