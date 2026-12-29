import Foundation

public struct PluginGroup: Identifiable, Equatable, Sendable {
    public var id: String { title }
    public let title: String
    public let items: [PluginItem]
}

/// Settings browser: Live devices first, then one folder per manufacturer (VST3 → AU → VST2 inside),
/// then VST2 plugins whose manufacturer cannot be inferred.
public enum PluginGrouping {
    public static var otherVST2: String { Loc.t("Weitere VST2", "Other VST2") }

    private static let liveGroups: [(ItemSource, String)] = [
        (.audioEffects, "Live · Audio Effects"), (.instruments, "Live · Instruments"),
        (.midiEffects, "Live · MIDI Effects"), (.maxForLive, "Live · Max for Live"),
    ]

    public static func groups(_ items: [PluginItem], search: String) -> [PluginGroup] {
        let vendors = knownVendors(items)
        let query = SearchMatcher.Prepared(search)
        var prepared: [String: SearchMatcher.Prepared] = [:]   // per manufacturer
        func vendorName(_ i: PluginItem) -> SearchMatcher.Prepared? {
            guard let v = searchVendor(of: i, known: vendors) else { return nil }
            if let p = prepared[v] { return p }
            let p = SearchMatcher.Prepared(v)
            prepared[v] = p
            return p
        }
        let matches = search.isEmpty ? items : items.filter {
            SearchMatcher.score(SearchMatcher.Prepared($0.name), query, vendor: vendorName($0), iconID: "", tagIcons: []) != nil
        }
        var result: [PluginGroup] = []

        func appendPresets(_ presets: [PluginItem]) {
            let byTitle = Dictionary(grouping: presets, by: PresetFormat.groupTitle)
            for title in byTitle.keys.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }) {
                result.append(PluginGroup(title: title, items: byTitle[title]!.sorted(by: byName)))
            }
        }

        // Own presets first, one group per folder they were saved in.
        appendPresets(matches.filter { $0.source.isPreset && $0.source != .livePresets })

        for (source, title) in liveGroups {
            let group = matches.filter { $0.source == source }.sorted(by: byName)
            if !group.isEmpty { result.append(PluginGroup(title: title, items: group)) }
        }

        let plugins = matches.filter { $0.source == .plugins }
        let byVendor = Dictionary(grouping: plugins) { vendor(of: $0, known: vendors) ?? otherVST2 }
        let vendorTitles = byVendor.keys.filter { $0 != otherVST2 }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        for title in vendorTitles + (byVendor[otherVST2] == nil ? [] : [otherVST2]) {
            let sorted = byVendor[title]!.sorted { a, b in
                let (fa, fb) = (formatRank(a), formatRank(b))
                return fa != fb ? fa < fb : byName(a, b)
            }
            result.append(PluginGroup(title: title, items: sorted))
        }

        // Live's own presets last, one group per device: there are thousands.
        appendPresets(matches.filter { $0.source == .livePresets })
        return result
    }

    public static func formatLabel(_ item: PluginItem) -> String {
        if item.source.isPreset { return PresetFormat.label(item) }
        guard item.source == .plugins else { return "Live" }
        switch formatRank(item) {
        case 0: return "VST3"
        case 1: return "AU"
        case 2: return "VST2"
        default: return item.path.first ?? ""
        }
    }

    private static func formatRank(_ item: PluginItem) -> Int {
        let format = item.path.first ?? ""
        if format == "VST3" { return 0 }
        if format.hasPrefix("AU") { return 1 }
        if format == "VST" { return 2 }
        return 3
    }

    /// Manufacturer folders that VST3/AU plugins live in.
    static func knownVendors(_ items: [PluginItem]) -> [String] {
        let names = Set(items.filter { $0.source == .plugins && formatRank($0) < 2 && $0.path.count > 1 }.map { $0.path[1] })
        return names.map { ($0, $0.count) }.sorted { $0.1 > $1.1 }.map(\.0) // longest first
    }

    /// VST3/AU: the folder below the format. VST2 has no manufacturer folder → name prefix ("FabFilter Pro-L 2").
    static func vendor(of item: PluginItem, known: [String]) -> String? {
        if formatRank(item) < 2, item.path.count > 1 { return item.path[1] }
        return known.first { item.name.hasPrefix($0 + " ") }
    }

    /// What a search finds an item by besides its name: a plugin's manufacturer, the device of one of Live's presets.
    static func searchVendor(of item: PluginItem, known: [String]) -> String? {
        switch item.source {
        case .plugins: return vendor(of: item, known: known)
        case .livePresets: return item.path.first
        default: return nil
        }
    }

    /// Where a hit from the whole list comes from: "All plugins · VST3", "Live preset · Saturator".
    public static func placeLabel(_ item: PluginItem) -> String {
        if item.source == .livePresets {
            return ([Loc.t("Live-Preset", "Live preset")] + item.path.prefix(1)).joined(separator: " · ")
        }
        return Loc.t("Alle Plugins", "All plugins") + " · " + formatLabel(item)
    }

    private static func byName(_ a: PluginItem, _ b: PluginItem) -> Bool {
        a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }
}
