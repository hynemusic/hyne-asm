import Foundation

// MARK: - Parsing LES menuconfig.ini

public struct LESItem: Equatable, Sendable {
    public let display: String
    public let query: String
    /// A `--` divider (display and query empty).
    public var isSeparator = false
    static let separator = LESItem(display: "", query: "", isSeparator: true)
}

public struct LESCategory: Equatable, Sendable {
    public let name: String
    public var items: [LESItem]
    /// Index of the top-level category this `//` subfolder sits in (deeper levels attach to their top-level ancestor).
    public var parent: Int? = nil
}

/// Parses the Live Enhancement Suite plugin menu (`~/.les/menuconfig.ini`): `/Category`, `//Sub`, `..` back up,
/// item pairs (display name line, search query line), `--` dividers, `;` comments, `/nocategory`, trailing `End`.
/// Subfolders keep a link to their top-level category (they become folders on import); dividers stay where they are.
public enum LESMenuParser {
    public static let defaultURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".les/menuconfig.ini")

    public static func parse(_ text: String) -> [LESCategory] {
        var categories: [LESCategory] = []
        var stack: [Int] = []          // indices into categories for the current folder path
        var current: Int?
        var pendingDisplay: String?

        func open(_ name: String, depth: Int) {
            pendingDisplay = nil
            stack = Array(stack.prefix(max(depth - 1, 0)))
            categories.append(LESCategory(name: name, items: [], parent: stack.first))
            stack.append(categories.count - 1)
            current = categories.count - 1
        }

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        for line in lines {
            if line.isEmpty || line.hasPrefix(";") { continue }
            if line == "--" {
                if pendingDisplay == nil, let current { categories[current].items.append(.separator) }
                continue
            }
            if line == ".." {
                pendingDisplay = nil
                if stack.count > 1 { stack.removeLast() }
                current = stack.last
                continue
            }
            if line.hasPrefix("/") {
                let depth = line.prefix { $0 == "/" }.count
                let name = String(line.dropFirst(depth)).trimmingCharacters(in: .whitespaces)
                open(name.lowercased() == "nocategory" ? Loc.t("Sonstiges", "Other") : name, depth: depth)
                continue
            }
            guard let display = pendingDisplay else {
                pendingDisplay = line
                continue
            }
            pendingDisplay = nil
            if display.lowercased() == "readme" { continue }
            if current == nil { open(Loc.t("Sonstiges", "Other"), depth: 1) }
            categories[current!].items.append(LESItem(display: display, query: line))
        }
        // A dangling single line is LES's "End" marker (or garbage) — never an item.
        return compact(categories)
    }

    /// Drops empty folders (a parent with only subfolders stays), merges repeated top-level names
    /// ("/nocategory" can appear several times) and re-points `parent` to the new indices.
    private static func compact(_ categories: [LESCategory]) -> [LESCategory] {
        let hasChildren = Set(categories.compactMap { $0.items.allSatisfy(\.isSeparator) ? nil : $0.parent })
        var result: [LESCategory] = []
        var newIndex: [Int: Int] = [:]
        for (i, c) in categories.enumerated() where !c.items.allSatisfy(\.isSeparator) || hasChildren.contains(i) {
            var c = c
            c.parent = c.parent.flatMap { newIndex[$0] }
            if c.parent == nil, let same = result.firstIndex(where: { $0.parent == nil && $0.name == c.name }) {
                result[same].items += c.items
                newIndex[i] = same
            } else {
                result.append(c)
                newIndex[i] = result.count - 1
            }
        }
        return result
    }
}

// MARK: - Queries

public enum LESFormat: Equatable, Sendable { case vst3, vst2, au, maxForLive }

/// An LES search query: quotes removed, trailing format hint (`vst3`, `vst`, `au`, `amxd`) and file extension parsed.
public struct LESQuery: Equatable, Sendable {
    public let text: String
    public let format: LESFormat?
    public let isPreset: Bool

    public init(text: String, format: LESFormat?, isPreset: Bool) {
        self.text = text; self.format = format; self.isPreset = isPreset
    }

    private static let hints: [String: LESFormat] = ["vst3": .vst3, "vst": .vst2, "au": .au, "amxd": .maxForLive]
    private static let presetExtensions = [".adv", ".adg", ".aupreset", ".fxp", ".fxb", ".vstpreset", ".als", ".alc"]

    public init(_ raw: String) {
        var tokens = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        var format: LESFormat?
        if tokens.count > 1, let hint = Self.hints[tokens.last!.lowercased()] {
            format = hint
            tokens.removeLast()
        }
        var text = tokens.joined(separator: " ").replacingOccurrences(of: "\"", with: "").lowercased()
        var preset = false
        if text.hasSuffix(".amxd") {
            text.removeLast(5); format = .maxForLive
        } else if let ext = Self.presetExtensions.first(where: { text.hasSuffix($0) }) {
            text.removeLast(ext.count); preset = true
        }
        self.init(text: LESMatcher.normalize(text), format: format, isPreset: preset)
    }
}

// MARK: - Matching against Live's plugin list

public struct LESMatch: Equatable, Sendable {
    public enum Status: Equatable, Sendable { case found, uncertain, notFound }
    public var status: Status
    public var item: PluginItem?
    /// For uncertain matches: one candidate per distinct plugin name, best first.
    public var alternatives: [PluginItem]
    /// The LES entry pointed at a preset/rack file; presets cannot be imported, only a suggested plugin.
    public var isPreset: Bool

    public static func manual(_ item: PluginItem) -> LESMatch {
        LESMatch(status: .found, item: item, alternatives: [], isPreset: false)
    }
}

public struct LESMatcher {
    private let items: [(item: PluginItem, name: String)]

    /// Live's own presets are left out: LES menus name plugins and devices.
    public init(items: [PluginItem]) {
        self.items = items.filter { $0.source != .livePresets }.map { ($0, Self.normalize($0.name)) }
    }

    /// Lowercase, one space between words, none around them.
    static func normalize(_ s: String) -> String {
        var s = s
        let ascii = s.withUTF8 { bytes -> String? in  // nearly every name; many times faster
            guard bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
            return String(unsafeUninitializedCapacity: bytes.count) { out in
                var n = 0
                var gap = false
                for c in bytes {
                    if c == 0x20 || (0x09...0x0D).contains(c) { gap = n > 0; continue }
                    if gap { out[n] = 0x20; n += 1; gap = false }
                    out[n] = (65...90).contains(c) ? c + 32 : c
                    n += 1
                }
                return n
            }
        }
        return ascii ?? s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Query matches score 100 exact / 90 exact ignoring spaces & punctuation / 85 prefix / 75 contains / 60 all words;
    /// the LES display name a bit lower (95/85/80/70/55) so the search query stays decisive. Below 55 nothing matched.
    /// A single plugin name scoring ≥ 70 counts as found; ties between names or weaker hits are "uncertain".
    public func match(display: String, query rawQuery: String) -> LESMatch {
        let query = LESQuery(rawQuery)
        let displayText = Self.normalize(display)
        var best = 0
        var scored: [(item: PluginItem, name: String, score: Int)] = []
        for (item, name) in items {
            let s = max(Self.score(name, query.text, [100, 90, 85, 75, 60]), Self.score(name, displayText, [95, 85, 80, 70, 55]))
            guard s >= 55 else { continue }
            scored.append((item, name, s))
            best = max(best, s)
        }
        guard best >= 55 else { return LESMatch(status: .notFound, item: nil, alternatives: [], isPreset: query.isPreset) }

        // One representative per distinct name, preferring the hinted format.
        var byName: [String: (item: PluginItem, score: Int)] = [:]
        for s in scored {
            if let existing = byName[s.name], rank(existing.item, query.format) <= rank(s.item, query.format) { continue }
            byName[s.name] = (s.item, s.score)
        }
        let ranked = byName.values.sorted { a, b in
            a.score != b.score ? a.score > b.score : a.item.name.localizedCaseInsensitiveCompare(b.item.name) == .orderedAscending
        }
        let top = ranked.filter { $0.score == best }
        let chosen = top[0].item
        let unique = top.count == 1
        let status: LESMatch.Status = (unique && best >= 70 && !query.isPreset) ? .found : .uncertain
        return LESMatch(status: status, item: chosen,
                        alternatives: status == .found ? [] : Array(ranked.prefix(8).map(\.item)),
                        isPreset: query.isPreset)
    }

    private static func score(_ name: String, _ q: String, _ points: [Int]) -> Int {
        guard !q.isEmpty else { return 0 }
        if name == q { return points[0] }
        let (cn, cq) = (compact(name), compact(q))
        if !cq.isEmpty, cn == cq { return points[1] }
        if name.hasPrefix(q) { return points[2] }
        if name.contains(q) || (cq.count >= 4 && cn.contains(cq)) { return points[3] }
        let words = q.split(separator: " ")
        if words.count > 1, words.allSatisfy({ name.contains($0) }) { return points[4] }
        return 0
    }

    /// "UADx Lexicon 224" and "uadx lexicon224" compare equal.
    private static func compact(_ s: String) -> String {
        String(s.unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
    }

    /// Lower is better: the hinted format first; without a hint Live's own devices, then VST3, AU, VST2, Max for Live.
    private func rank(_ item: PluginItem, _ hint: LESFormat?) -> Int {
        let format = Self.format(of: item)
        if let hint, format == hint { return -1 }
        switch format {
        case nil: return 0
        case .vst3?: return 1
        case .au?: return 2
        case .vst2?: return 3
        case .maxForLive?: return 4
        }
    }

    static func format(of item: PluginItem) -> LESFormat? {
        if item.source == .maxForLive { return .maxForLive }
        guard item.source == .plugins else { return nil }
        let f = item.path.first ?? ""
        if f == "VST3" { return .vst3 }
        if f.hasPrefix("AU") { return .au }
        if f == "VST" { return .vst2 }
        return nil
    }
}

// MARK: - Editable import preview

public struct ImportRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var display: String
    public let query: String
    public var match: LESMatch
    /// A divider line of the LES menu; nothing to match.
    public var isSeparator = false
}

public struct ImportCategory: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var rows: [ImportRow]
    /// Set: this becomes a folder inside that (top-level) category instead of a category of its own.
    public var parentID: UUID? = nil
}

public enum ImportMode: Sendable { case replace, add }

public struct ImportDraft: Equatable, Sendable {
    public struct Counts: Equatable, Sendable {
        public var found = 0, uncertain = 0, notFound = 0
        public init(found: Int = 0, uncertain: Int = 0, notFound: Int = 0) {
            self.found = found; self.uncertain = uncertain; self.notFound = notFound
        }
    }

    public var categories: [ImportCategory]

    public init(categories: [ImportCategory] = []) { self.categories = categories }

    public static func make(text: String, items: [PluginItem]) -> ImportDraft {
        let matcher = LESMatcher(items: items)
        let parsed = LESMenuParser.parse(text)
        let ids = parsed.map { _ in UUID() }
        return ImportDraft(categories: parsed.enumerated().map { index, les in
            var seen = Set<String>()
            var rows: [ImportRow] = les.items.compactMap { it in
                if it.isSeparator {
                    return ImportRow(id: UUID(), display: "", query: "", match: LESMatch(status: .found, item: nil, alternatives: [], isPreset: false), isSeparator: true)
                }
                let match = matcher.match(display: it.display, query: it.query)
                let key = match.item?.uri ?? "query:" + it.query.lowercased()
                guard seen.insert(key).inserted else { return nil }
                return ImportRow(id: UUID(), display: it.display, query: it.query, match: match)
            }
            // A line needs something on both sides; at the end it may head the subfolders that follow.
            rows = rows.enumerated().filter { i, r in !r.isSeparator || (i > 0 && !rows[i - 1].isSeparator) }.map(\.element)
            if rows.last?.isSeparator == true, !parsed.contains(where: { $0.parent == index }) { rows.removeLast() }
            return ImportCategory(id: ids[index], name: les.name, rows: rows, parentID: les.parent.map { ids[$0] })
        })
    }

    public var counts: Counts {
        categories.flatMap(\.rows).filter { !$0.isSeparator }.reduce(into: Counts()) { c, row in
            switch row.match.status {
            case .found: c.found += 1
            case .uncertain: c.uncertain += 1
            case .notFound: c.notFound += 1
            }
        }
    }

    private func index(_ id: UUID) -> Int? { categories.firstIndex { $0.id == id } }

    public mutating func removeRow(_ rowID: UUID, from categoryID: UUID) {
        guard let c = index(categoryID) else { return }
        categories[c].rows.removeAll { $0.id == rowID }
    }

    public mutating func moveRow(in categoryID: UUID, from: Int, to: Int) {
        guard let c = index(categoryID), categories[c].rows.indices.contains(from),
              (0..<categories[c].rows.count).contains(to) else { return }
        categories[c].rows.insert(categories[c].rows.remove(at: from), at: to)
    }

    public mutating func renameCategory(_ id: UUID, to name: String) {
        guard let c = index(id) else { return }
        categories[c].name = name
    }

    /// Removes the category and the folders inside it.
    public mutating func removeCategory(_ id: UUID) {
        categories.removeAll { $0.id == id || $0.parentID == id }
    }

    /// Makes a category a folder inside `parent` (a top-level category), or with `nil` a category of its own.
    /// Categories that contain folders cannot become folders themselves.
    public mutating func setParent(_ id: UUID, to parent: UUID?) {
        guard let c = index(id), id != parent else { return }
        if let parent {
            guard let p = index(parent), categories[p].parentID == nil,
                  !categories.contains(where: { $0.parentID == id }) else { return }
        }
        categories[c].parentID = parent
    }

    public mutating func moveCategory(from: Int, to: Int) {
        guard categories.indices.contains(from), (0..<categories.count).contains(to) else { return }
        categories.insert(categories.remove(at: from), at: to)
    }

    /// Appends the source's rows to the target (skipping plugins already there) and removes the source.
    public mutating func mergeCategory(_ sourceID: UUID, into targetID: UUID) {
        guard sourceID != targetID, let s = index(sourceID), let t = index(targetID) else { return }
        let existing = Set(categories[t].rows.compactMap { $0.match.item?.uri })
        categories[t].rows += categories[s].rows.filter { $0.match.item.map { !existing.contains($0.uri) } ?? true }
        for i in categories.indices where categories[i].parentID == sourceID { categories[i].parentID = targetID }
        categories.removeAll { $0.id == sourceID }
    }

    public mutating func setMatch(_ item: PluginItem, for rowID: UUID, in categoryID: UUID) {
        guard let c = index(categoryID), let r = categories[c].rows.firstIndex(where: { $0.id == rowID }) else { return }
        categories[c].rows[r].match = .manual(item)
    }
}

public extension LauncherConfig {
    /// Pushes an import preview into the menu. `.replace` swaps every category except Favorites;
    /// `.add` merges into same-named categories and appends new ones. Rows without a plugin are skipped.
    /// The LES display name is kept as display name when it differs from the plugin's name.
    /// Subfolder categories (`parentID`) become folders inside their parent's category.
    mutating func apply(_ draft: ImportDraft, mode: ImportMode) {
        if mode == .replace { categories.removeAll { !$0.isFavorites } }
        var target: [UUID: UUID] = [:]   // draft category → config category
        let draftIDs = Set(draft.categories.map(\.id))
        for imported in draft.categories where imported.parentID.map({ !draftIDs.contains($0) }) ?? true {
            if mode == .add, let existing = categories.first(where: {
                !$0.isFavorites && $0.name.localizedCaseInsensitiveCompare(imported.name) == .orderedSame
            }) {
                target[imported.id] = existing.id
            } else {
                target[imported.id] = addCategory(named: imported.name)
            }
        }
        var pending: [UUID: Bool] = [:]   // config category → its rows ended with a line, waiting for a new folder
        for imported in draft.categories {
            if let categoryID = target[imported.id] {
                pending[categoryID] = addRows(imported.rows, to: categoryID, folder: nil)
            } else if let parent = imported.parentID, let categoryID = target[parent] {
                var folder = categories.first { $0.id == categoryID }?.entries.first {
                    $0.isFolder && $0.name.localizedCaseInsensitiveCompare(imported.name) == .orderedSame
                }?.id
                if folder == nil {
                    if pending.removeValue(forKey: categoryID) == true { addSeparator(to: categoryID) }
                    folder = addFolder(named: imported.name, to: categoryID)
                }
                _ = addRows(imported.rows, to: categoryID, folder: folder)
            }
        }
    }

    /// A line is added together with the next new plugin, so importing the same menu again adds none.
    /// Returns whether one is left over at the end.
    private mutating func addRows(_ rows: [ImportRow], to categoryID: UUID, folder: UUID?) -> Bool {
        var line = false
        func count(_ c: LauncherConfig) -> Int {
            folder.flatMap { c.findEntry($0, in: categoryID)?.children }?.count ?? c.categories.first { $0.id == categoryID }?.entries.count ?? 0
        }
        for row in rows {
            if row.isSeparator { line = true; continue }
            guard let item = row.match.item, row.match.status != .notFound else { continue }
            let before = count(self)
            let added = addEntry(item, to: categoryID, folder: folder)
            if count(self) > before {
                if line, before > 0 { addSeparator(to: categoryID, folder: folder, before: added) }
                line = false
            }
            guard LESMatcher.normalize(row.display) != LESMatcher.normalize(item.name) else { continue }
            let container = folder.flatMap { findEntry($0, in: categoryID)?.children }
                ?? categories.first { $0.id == categoryID }?.entries ?? []
            guard let entry = container.last(where: { $0.uri == item.uri }), entry.displayName == nil else { continue }
            setDisplayName(row.display, entry: entry.id, in: categoryID)
        }
        return line
    }

    /// Replaces the menu (categories only — shortcuts and language stay). Guarantees one Favorites category at index 0.
    mutating func restoreMenu(_ restored: [Category]) {
        var cats = restored
        if let f = cats.firstIndex(where: \.isFavorites) {
            let fav = cats.remove(at: f)
            for i in cats.indices { cats[i].isFavorites = false }
            cats.insert(fav, at: 0)
        } else {
            cats.insert(Category(name: "Favorites", isFavorites: true), at: 0)
        }
        categories = cats
    }
}
