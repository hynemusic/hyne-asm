import Foundation

public struct ColorDef: Hashable, Sendable {
    public let id: String
    let de: String
    let en: String
    public let red: Double, green: Double, blue: Double
    public var label: String { Loc.t(de, en) }
}

public enum ColorPalette {
    /// Stored on an entry to mean "no color, even if a rule would give one".
    public static let noneID = "none"

    public static let all: [ColorDef] = [
        ColorDef(id: "red", de: "Rot", en: "Red", red: 0.93, green: 0.33, blue: 0.31),
        ColorDef(id: "orange", de: "Orange", en: "Orange", red: 0.98, green: 0.58, blue: 0.20),
        ColorDef(id: "yellow", de: "Gelb", en: "Yellow", red: 0.97, green: 0.83, blue: 0.25),
        ColorDef(id: "green", de: "Grün", en: "Green", red: 0.40, green: 0.80, blue: 0.38),
        ColorDef(id: "teal", de: "Türkis", en: "Teal", red: 0.25, green: 0.78, blue: 0.75),
        ColorDef(id: "blue", de: "Blau", en: "Blue", red: 0.33, green: 0.58, blue: 0.96),
        ColorDef(id: "purple", de: "Lila", en: "Purple", red: 0.67, green: 0.47, blue: 0.93),
        ColorDef(id: "pink", de: "Pink", en: "Pink", red: 0.95, green: 0.45, blue: 0.70),
        ColorDef(id: "gray", de: "Grau", en: "Gray", red: 0.62, green: 0.62, blue: 0.62),
    ]

    /// A built-in label, or a colour of the user's own: its id is the colour itself ("#RRGGBB").
    public static func color(_ id: String?) -> ColorDef? {
        if let id, let rgb = ColorHex.parse(id) {
            return ColorDef(id: ColorHex.format(rgb), de: "Eigene Farbe", en: "Custom colour", red: rgb.red, green: rgb.green, blue: rgb.blue)
        }
        return all.first { $0.id == id }
    }

    public static func isCustom(_ id: String?) -> Bool { id.flatMap(ColorHex.parse) != nil }

    /// How many colours of the user's own the picker keeps (newest first).
    public static let customLimit = 16
}

/// "#RRGGBB" colours (custom labels, changed theme colours).
public enum ColorHex {
    public static func parse(_ text: String) -> (red: Double, green: Double, blue: Double)? {
        var s = text.trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("#") else { return nil }
        s.removeFirst()
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    public static func format(_ c: (red: Double, green: Double, blue: Double)) -> String {
        func byte(_ x: Double) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.red), byte(c.green), byte(c.blue))
    }
}

public extension LauncherConfig {
    /// Remembers a colour the user mixed, newest first, without duplicates.
    mutating func addCustomColor(_ hex: String) {
        guard let rgb = ColorHex.parse(hex) else { return }
        let id = ColorHex.format(rgb)
        customColors.removeAll { $0.caseInsensitiveCompare(id) == .orderedSame }
        customColors.insert(id, at: 0)
        if customColors.count > ColorPalette.customLimit { customColors.removeLast(customColors.count - ColorPalette.customLimit) }
    }

    mutating func removeCustomColor(_ hex: String) {
        customColors.removeAll { $0.caseInsensitiveCompare(hex) == .orderedSame }
    }

    mutating func setCategoryIcon(_ id: UUID, iconID: String?) {
        guard let i = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[i].iconID = iconID
    }

    mutating func setCategoryColor(_ id: UUID, colorID: String?) {
        guard let i = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[i].colorID = colorID
    }
}

/// Colors that apply to a whole group of plugins — also to ones added later and to search hits.
public enum ColorRule: Hashable, Sendable {
    case liveDevices
    case vendor(String)

    var key: String {
        switch self {
        case .liveDevices: return "live"
        case .vendor(let name): return "vendor:" + name
        }
    }

    /// Rules that can apply to a plugin: Live's own devices, or the manufacturer folder of a VST3/AU.
    public static func forItem(_ item: PluginItem) -> [ColorRule] {
        switch item.source {
        case .instruments, .audioEffects, .midiEffects: return [.liveDevices]
        case .maxForLive, .userLibrary, .userFolders: return []
        case .plugins:
            guard PluginGrouping.formatLabel(item) != "VST2", item.path.count > 1 else { return [] }
            return [.vendor(item.path[1])]
        }
    }
}

public extension LauncherConfig {
    /// The entry's own color, else a matching rule. `ColorPalette.noneID` on the entry means no color.
    func colorID(for entry: Entry) -> String? {
        if let own = entry.colorID { return own == ColorPalette.noneID ? nil : own }
        if entry.isFolder { return nil }
        return colorID(for: PluginItem(uri: entry.uri, name: entry.name, source: entry.source, path: entry.path))
    }

    func colorID(for item: PluginItem) -> String? {
        ColorRule.forItem(item).lazy.compactMap { colorRules[$0.key] }.first
    }

    func colorRule(_ rule: ColorRule) -> String? { colorRules[rule.key] }

    mutating func setColorRule(_ colorID: String?, for rule: ColorRule) {
        colorRules[rule.key] = colorID
    }

    /// Like icons, a color belongs to the plugin: every entry of it (all categories, all formats) changes.
    /// `nil` falls back to the rules; a folder's color only changes that folder.
    mutating func setColor(_ colorID: String?, entry: UUID, in categoryID: UUID) {
        guard let target = findEntry(entry, in: categoryID) else { return }
        for ci in categories.indices {
            for ei in categories[ci].entries.indices {
                let e = categories[ci].entries[ei]
                if e.id == target.id || (!target.isFolder && !e.isFolder && Self.sameColorPlugin(e, target)) {
                    categories[ci].entries[ei].colorID = colorID
                }
                for ki in (e.children ?? []).indices where !target.isFolder && Self.sameColorPlugin(e.children![ki], target) {
                    categories[ci].entries[ei].children![ki].colorID = colorID
                }
            }
        }
    }

    private static func sameColorPlugin(_ a: Entry, _ b: Entry) -> Bool {
        a.uri == b.uri || (a.name == b.name && a.source == b.source)
    }
}
