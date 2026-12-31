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

    /// The colour menu as the user set it up (Settings → Appearance), set by the app on every config change;
    /// nil = the built-in labels. Read by `color(_:)` while drawing.
    nonisolated(unsafe) public static var active: [ColorLabel]?

    /// A colour label: the menu's own (`active`, else the built-in ones), or a colour given as "#RRGGBB".
    public static func color(_ id: String?) -> ColorDef? {
        color(id, in: active)
    }

    public static func color(_ id: String?, in labels: [ColorLabel]?) -> ColorDef? {
        guard let id else { return nil }
        if let labels {
            if let l = labels.first(where: { $0.id == id }), let rgb = ColorHex.parse(l.hex) {
                return ColorDef(id: l.id, de: l.name, en: l.name, red: rgb.red, green: rgb.green, blue: rgb.blue)
            }
        } else if let def = all.first(where: { $0.id == id }) {
            return def
        }
        if let rgb = ColorHex.parse(id) {
            return ColorDef(id: ColorHex.format(rgb), de: ColorHex.format(rgb), en: ColorHex.format(rgb), red: rgb.red, green: rgb.green, blue: rgb.blue)
        }
        return nil
    }

    /// The built-in labels as editable entries (names in the current language).
    public static var defaultLabels: [ColorLabel] {
        all.map { ColorLabel(id: $0.id, name: $0.label, hex: ColorHex.format(($0.red, $0.green, $0.blue))) }
    }
}

/// One colour of the colour menu: its id is stored on entries and categories, so renaming or recolouring it changes
/// everything that uses it.
public struct ColorLabel: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// "#RRGGBB"
    public var hex: String

    public init(id: String, name: String, hex: String) {
        self.id = id; self.name = name; self.hex = hex
    }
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
    /// The colours of the colour menu, in menu order (the built-in ones until the user changes the list).
    var labelList: [ColorLabel] { colorLabels ?? ColorPalette.defaultLabels }

    /// Renames and / or recolours a label. Invalid colours are ignored, an empty name keeps the old one.
    mutating func updateColorLabel(_ id: String, name: String? = nil, hex: String? = nil) {
        var list = labelList
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty { list[i].name = name.trimmingCharacters(in: .whitespaces) }
        if let hex, let rgb = ColorHex.parse(hex) { list[i].hex = ColorHex.format(rgb) }
        colorLabels = list
    }

    /// Adds a colour at the end of the menu and returns its id ("c1", "c2" …, never one used before).
    @discardableResult
    mutating func addColorLabel(hex: String, name: String? = nil) -> String? {
        guard let rgb = ColorHex.parse(hex) else { return nil }
        var list = labelList
        // Never reuse a number: entries may still carry a removed colour's id.
        let highest = list.compactMap { $0.id.hasPrefix("c") ? Int($0.id.dropFirst()) : nil }.max() ?? 0
        let id = "c\(max(highest, lastColorNumber) + 1)"
        lastColorNumber = max(highest, lastColorNumber) + 1
        let label = name?.trimmingCharacters(in: .whitespaces) ?? ""
        list.append(ColorLabel(id: id, name: label.isEmpty ? ColorHex.format(rgb) : label, hex: ColorHex.format(rgb)))
        colorLabels = list
        return id
    }

    /// Takes a colour out of the menu; entries that used it lose their colour.
    mutating func removeColorLabel(_ id: String) {
        var list = labelList
        list.removeAll { $0.id == id }
        colorLabels = list
    }

    mutating func moveColorLabel(_ id: String, by offset: Int) {
        var list = labelList
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let j = min(max(i + offset, 0), list.count - 1)
        let l = list.remove(at: i)
        list.insert(l, at: j)
        colorLabels = list
    }

    /// Back to the built-in colours and names.
    mutating func resetColorLabels() { colorLabels = nil }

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
        case .maxForLive, .userLibrary, .userFolders, .livePresets: return []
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

/// Ready-made colour sets for the colour menu (Settings → Appearance). Picking one recolours and renames the nine
/// built-in colours in place, so entries keep their colour slot; colours the user added stay as they are.
public struct ColorPreset: Identifiable, Sendable {
    public let id: String
    let de: String
    let en: String
    /// Name (de, en) and "#RRGGBB" for each built-in colour, in `ColorPalette.all` order.
    public let colors: [(de: String, en: String, hex: String)]
    public var name: String { Loc.t(de, en) }

    public static let standard = ColorPreset(id: "standard", de: "Standard", en: "Standard",
                                             colors: ColorPalette.all.map { ($0.de, $0.en, ColorHex.format(($0.red, $0.green, $0.blue))) })

    public static let all: [ColorPreset] = [
        standard,
        ColorPreset(id: "ocean", de: "Ozean", en: "Ocean", colors: [
            ("Tiefsee", "Deep sea", "#0B3D91"),
            ("Kobalt", "Cobalt", "#1D4ED8"),
            ("Ozean", "Ocean", "#2F80ED"),
            ("Himmel", "Sky", "#3CABF7"),
            ("Cyan", "Cyan", "#22D3EE"),
            ("Lagune", "Lagoon", "#14B8A6"),
            ("Aqua", "Aqua", "#5EEAD4"),
            ("Eis", "Ice", "#93C5FD"),
            ("Schiefer", "Slate", "#64748B"),
        ]),
        ColorPreset(id: "sunset", de: "Sonnenuntergang", en: "Sunset", colors: [
            ("Wein", "Wine", "#9F1239"),
            ("Rot", "Red", "#DC2626"),
            ("Orange", "Orange", "#F97316"),
            ("Bernstein", "Amber", "#F59E0B"),
            ("Gold", "Gold", "#FACC15"),
            ("Koralle", "Coral", "#FB7185"),
            ("Rosa", "Rose", "#EC4899"),
            ("Violett", "Violet", "#A855F7"),
            ("Stein", "Stone", "#A8A29E"),
        ]),
        ColorPreset(id: "pastel", de: "Pastell", en: "Pastel", colors: [
            ("Rosé", "Blush", "#F4A6A6"),
            ("Pfirsich", "Peach", "#F8C59B"),
            ("Zitrone", "Lemon", "#F6E7A1"),
            ("Minze", "Mint", "#B8E6B0"),
            ("Aqua", "Aqua", "#A8E6E0"),
            ("Himmel", "Sky", "#A9C8F5"),
            ("Lavendel", "Lavender", "#C9B6F2"),
            ("Flieder", "Lilac", "#F3B6D6"),
            ("Wolke", "Cloud", "#CFCFD4"),
        ]),
    ]
}

public extension LauncherConfig {
    /// Recolours and renames the built-in colours with a ready-made set (the user's own colours stay).
    mutating func applyColorPreset(_ id: String) {
        guard let preset = ColorPreset.all.first(where: { $0.id == id }) else { return }
        if preset.id == ColorPreset.standard.id && (colorLabels ?? []).allSatisfy({ l in ColorPalette.all.contains { $0.id == l.id } }) {
            colorLabels = nil   // only built-in colours: back to the plain default
            return
        }
        var list = labelList
        for (i, def) in ColorPalette.all.enumerated() {
            guard let j = list.firstIndex(where: { $0.id == def.id }) else { continue }
            list[j].name = Loc.t(preset.colors[i].de, preset.colors[i].en)
            list[j].hex = preset.colors[i].hex
        }
        colorLabels = list
    }

    /// The ready-made set the built-in colours currently match, if any.
    var activeColorPreset: String? {
        let list = labelList
        return ColorPreset.all.first { preset in
            ColorPalette.all.enumerated().allSatisfy { i, def in
                guard let l = list.first(where: { $0.id == def.id }) else { return true }
                return l.hex.caseInsensitiveCompare(preset.colors[i].hex) == .orderedSame
            }
        }?.id
    }
}

public extension ColorHex {
    /// Every colour in a text (a palette file): "#RRGGBB" / "RRGGBB" words and "R G B" lines (GIMP .gpl), in order,
    /// without duplicates.
    static func extract(from text: String) -> [String] {
        var found: [String] = []
        func add(_ hex: String) { if !found.contains(hex) { found.append(hex) } }
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 3, let r = Int(parts[0]), let g = Int(parts[1]), let b = Int(parts[2]),
               [r, g, b].allSatisfy({ (0...255).contains($0) }) {
                add(format((Double(r) / 255, Double(g) / 255, Double(b) / 255)))
                continue
            }
            let words = line.split(whereSeparator: { !($0.isHexDigit || $0 == "#") })
            for w in words {
                let digits = w.hasPrefix("#") ? String(w.dropFirst()) : String(w)
                guard digits.count == 6, !digits.contains("#"), let rgb = parse("#" + digits) else { continue }
                // A bare word like "decade" is hex too: only take it with a "#" or when it has a digit in it.
                guard w.hasPrefix("#") || digits.contains(where: \.isNumber) else { continue }
                add(format(rgb))
            }
        }
        return found
    }

    /// `count` colours spread evenly along the fade through `stops` (straight lines between neighbouring stops).
    static func spread(_ stops: [String], count: Int) -> [String] {
        let rgb = stops.compactMap(parse)
        guard count > 0, !rgb.isEmpty else { return [] }
        guard rgb.count > 1 else { return Array(repeating: format(rgb[0]), count: count) }
        return (0..<count).map { i in
            let t = count == 1 ? 0 : Double(i) / Double(count - 1) * Double(rgb.count - 1)
            let k = min(Int(t), rgb.count - 2)
            let f = t - Double(k)
            let a = rgb[k], b = rgb[k + 1]
            return format((a.red + (b.red - a.red) * f, a.green + (b.green - a.green) * f, a.blue + (b.blue - a.blue) * f))
        }
    }
}

public extension LauncherConfig {
    /// A palette of the user's own: the nine built-in colours take the given colours (nine or more: the first nine;
    /// fewer: spread along the fade through them, e.g. a start and an end colour). Own colours stay.
    mutating func applyCustomPalette(_ colors: [String]) {
        let valid = colors.compactMap(ColorHex.parse).map(ColorHex.format)
        guard valid.count >= 2 else { return }
        let nine = valid.count >= ColorPalette.all.count ? Array(valid.prefix(ColorPalette.all.count)) : ColorHex.spread(valid, count: ColorPalette.all.count)
        var list = labelList
        for (i, def) in ColorPalette.all.enumerated() {
            guard let j = list.firstIndex(where: { $0.id == def.id }) else { continue }
            list[j].name = Loc.t("Ton \(i + 1)", "Shade \(i + 1)")
            list[j].hex = nine[i]
        }
        colorLabels = list
    }
}

/// A palette the user saved: the names and colours of the nine built-in colours at that moment.
public struct SavedPalette: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// One per built-in colour, in `ColorPalette.all` order.
    public var colors: [ColorLabel]

    public init(id: String, name: String, colors: [ColorLabel]) {
        self.id = id; self.name = name; self.colors = colors
    }
}

public extension LauncherConfig {
    /// Saves the nine built-in colours as they are now under `name` (a palette of that name is replaced).
    /// Returns its id ("p1", "p2" …).
    @discardableResult
    mutating func savePalette(named name: String) -> String? {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        let list = labelList
        let colors = ColorPalette.all.map { def in
            list.first { $0.id == def.id } ?? ColorLabel(id: def.id, name: def.label, hex: ColorHex.format((def.red, def.green, def.blue)))
        }
        if let i = savedPalettes.firstIndex(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) {
            savedPalettes[i].colors = colors
            return savedPalettes[i].id
        }
        let highest = savedPalettes.compactMap { $0.id.hasPrefix("p") ? Int($0.id.dropFirst()) : nil }.max() ?? 0
        let id = "p\(highest + 1)"
        savedPalettes.append(SavedPalette(id: id, name: title, colors: colors))
        return id
    }

    mutating func removeSavedPalette(_ id: String) { savedPalettes.removeAll { $0.id == id } }

    /// Puts a saved palette's names and colours back on the built-in colours (own colours stay).
    mutating func applySavedPalette(_ id: String) {
        guard let palette = savedPalettes.first(where: { $0.id == id }) else { return }
        var list = labelList
        for saved in palette.colors {
            guard let j = list.firstIndex(where: { $0.id == saved.id }) else { continue }
            list[j].name = saved.name
            list[j].hex = saved.hex
        }
        colorLabels = list
    }

    /// The saved palette the built-in colours currently match (names and colours), if any.
    var activeSavedPalette: String? {
        let list = labelList
        return savedPalettes.first { p in
            p.colors.allSatisfy { saved in
                guard let l = list.first(where: { $0.id == saved.id }) else { return true }
                return l.hex.caseInsensitiveCompare(saved.hex) == .orderedSame && l.name == saved.name
            }
        }?.id
    }
}
