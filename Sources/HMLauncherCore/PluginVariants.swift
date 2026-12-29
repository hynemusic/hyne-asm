import Foundation

/// One plugin with all its installed formats, best first (VST3 → AU → VST2).
public struct PluginVariantGroup: Equatable, Sendable {
    public let variants: [PluginItem]
    public var preferred: PluginItem { variants[0] }
    /// Formats it is installed in, best first, each once.
    public var formats: [String] { unique(variants.map(PluginGrouping.formatLabel)) }
    /// Channel versions ("Stereo", "Mono", "Mono/Stereo", "m->s" …), preferred first; empty when there is only one kind.
    public var channels: [String] {
        let labels = unique(variants.map { PluginVariants.channel($0.name).label ?? "" })
        return labels.count > 1 ? labels.filter { !$0.isEmpty } : []
    }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}

/// Merges the VST3/AU/VST2 copies of a plugin. Live names them differently per format, so the key normalises:
/// case and spaces, Waves' "(s)"/"(m)" = "Stereo"/"Mono", and VST2's "<Vendor> " prefix ("FabFilter Pro-L 2").
/// Live's own devices are never merged with plugins.
public enum PluginVariants {
    public struct Keys: Sendable {
        private let vendors: [String]

        public init(_ items: [PluginItem]) {
            vendors = PluginGrouping.knownVendors(items).map { $0.lowercased() }
        }

        public func key(_ item: PluginItem) -> String {
            // Presets with the same name in different folders are different files.
            if item.source.isPreset { return "preset|" + item.uri }
            guard item.source == .plugins else { return item.source.rawValue + "|" + LESMatcher.normalize(item.name) }
            var name = LESMatcher.normalize(PluginVariants.channel(item.name).base)
            if PluginGrouping.formatLabel(item) == "VST2", let vendor = vendors.first(where: { name.hasPrefix($0 + " ") }) {
                name.removeFirst(vendor.count + 1)
            }
            return "plugins|" + name
        }
    }

    /// Groups in first-seen order; within a group one item per format, best format first.
    public static func collapse(_ items: [PluginItem]) -> [PluginVariantGroup] {
        let keys = Keys(items)
        return collapse(items, keys: items.map(keys.key)).map(\.group)
    }

    /// The same with every item's key already worked out; each group comes with its key.
    static func collapse(_ items: [PluginItem], keys: [String]) -> [(key: String, group: PluginVariantGroup)] {
        var place: [String: Int] = [:]
        place.reserveCapacity(items.count)
        var groups: [(key: String, items: [PluginItem])] = []
        groups.reserveCapacity(items.count)
        for (item, k) in zip(items, keys) {
            if let i = place[k] { groups[i].items.append(item) } else {
                place[k] = groups.count
                groups.append((k, [item]))
            }
        }
        return groups.map { key, items in
            guard items.count > 1 else { return (key, PluginVariantGroup(variants: items)) }
            // Stereo before mono, then VST3 → AU → VST2; one item per format and channel version.
            var seen = Set<String>()
            let ranked: [(item: PluginItem, rank: Int)] = items.map { ($0, channelRank($0) * 10 + rank($0)) }
            let variants = ranked.sorted { $0.rank < $1.rank }.map(\.item).filter { item in
                let version = PluginGrouping.formatLabel(item) + "|" + (channel(item.name).label ?? "")
                return seen.insert(version).inserted
            }
            return (key, PluginVariantGroup(variants: variants))
        }
    }

    /// Channel versions are one plugin: "REDD17 Mono" / "REDD17 Stereo", "CLA-76 (m)" / "(s)", "Reel ADT (m->s)",
    /// "Abbey Road Studio 3 (6->2)". Returns the name without that suffix and the version's label.
    /// ("Reel ADT Live" keeps "Live": that is a different plugin, not a channel version.)
    public static func channel(_ name: String) -> (base: String, label: String?) {
        if let first = name.utf8.first, let last = name.utf8.last, isPlainEnd(first), isPlainEnd(last) { return (name, nil) }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let lower = trimmed.lowercased()
        let suffixes: [(String, String)] = [(" mono/stereo", "Mono/Stereo"), (" stereo", "Stereo"), (" mono", "Mono"),
                                             (" (s)", "Stereo"), (" (m)", "Mono"), (" (m->s)", "m->s"), (" (s->s)", "Stereo"),
                                             (" (m->m)", "Mono")]
        for (suffix, label) in suffixes where lower.hasSuffix(suffix) {
            return (String(trimmed.dropLast(suffix.count)), label)
        }
        // Surround layouts: "(6->2)", "(5->6)", "(8->2)"
        if let open = trimmed.lastIndex(of: "("), trimmed.hasSuffix(")") {
            let inside = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
            if inside.contains("->"), inside.allSatisfy({ $0.isNumber || $0 == "-" || $0 == ">" || $0 == "." }) {
                return (String(trimmed[..<open]).trimmingCharacters(in: .whitespaces), String(inside))
            }
        }
        return (trimmed, nil)
    }

    /// No space, and not the "o" or ")" every label ends in: most names are done with a look at both ends.
    private static func isPlainEnd(_ b: UInt8) -> Bool { b < 0x80 && b != 0x20 && b != 0x09 && b != 0x6F && b != 0x4F && b != 0x29 }

    /// "VST3 · Mono" — names one version in menus.
    public static func label(_ item: PluginItem) -> String {
        [PluginGrouping.formatLabel(item), channel(item.name).label].compactMap { $0 }.joined(separator: " · ")
    }

    /// Stereo first (what most tracks need), then mono/stereo and plain names, then m->s, mono, surround.
    static func channelRank(_ item: PluginItem) -> Int {
        switch channel(item.name).label {
        case "Stereo": return 0
        case "Mono/Stereo", nil: return 1
        case "m->s": return 2
        case "Mono": return 3
        default: return 4
        }
    }

    static func rank(_ item: PluginItem) -> Int {
        switch PluginGrouping.formatLabel(item) {
        case "VST3": return 0
        case "AU": return 1
        case "VST2": return 2
        default: return 3
        }
    }
}
