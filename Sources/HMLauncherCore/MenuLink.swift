import Foundation

/// A menu somebody shared, read from a link.
public struct SharedMenu: Sendable {
    public var name: String
    public var categories: [Category]

    /// Names of plugins and presets that aren't installed here, each once.
    public func missing(in items: EntryResolver.Index) -> [String] {
        var seen = Set<String>()
        return categories.flatMap(\.entries).flatMap { $0.children ?? [$0] }.flatMap { e -> [Entry] in e.chain.map { $0.map { Entry(item: $0) } } ?? [e] }
            .filter { SharedMenu.isMissing($0, in: items) && seen.insert($0.name).inserted }.map(\.name)
    }

    public static func isMissing(_ e: Entry, in items: EntryResolver.Index) -> Bool {
        if let chain = e.chain { return chain.contains { items.resolve(Entry(item: $0)) == nil } }
        return !e.isFolder && !e.isSeparator && e.action == nil && items.resolve(e) == nil
    }

    /// The categories with the plugins of this computer, and ids of their own.
    public func resolved(in items: EntryResolver.Index) -> [Category] {
        func own(_ e: Entry) -> Entry {
            var e = e
            e.id = UUID()
            e.children = e.children?.map(own)
            e.chain = e.chain?.map { items.resolve(Entry(item: $0)) ?? $0 }
            if !e.isFolder, !e.isSeparator, e.chain == nil, e.action == nil, let item = items.resolve(e) { e.uri = item.uri; e.path = item.path }
            return e
        }
        return categories.map { var c = $0; c.id = UUID(); c.entries = c.entries.map(own); return c }
    }
}

/// A menu inside a link. Nothing is uploaded: the page behind the link only sees what is after "#" in the browser and
/// hands it to the app. The content is short-keyed JSON, deflated, in URL-safe Base64.
public enum MenuLink {
    public static let page = "https://hynemusic.github.io/hyne-asm/menu/"
    /// Discord cuts longer messages.
    public static let comfortableLength = 2000
    static let maxRead = 60_000

    public struct NotAMenuLink: LocalizedError {
        public init() {}
        public var errorDescription: String? {
            Loc.t("Das ist kein vollständiger HYNE-ASM-Menülink. Kopiere ihn noch einmal ganz.", "This isn't a complete HYNE ASM menu link. Copy the whole link again.")
        }
    }

    public static func url(name: String, categories: [Category]) -> URL {
        let packed = (try? (payload(name: name, categories: categories) as NSData).compressed(using: .zlib) as Data) ?? Data()
        return URL(string: page + "#" + packed.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: ""))!
    }

    /// Reads the web link, the app's own link, or just the data in them.
    public static func read(_ text: String) throws -> SharedMenu {
        var data = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>")))
        for mark in ["#", "?d="] { if let r = data.range(of: mark) { data = String(data[r.upperBound...]) } }
        guard !data.isEmpty, data.utf8.count <= maxRead else { throw NotAMenuLink() }
        data = data.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        data += String(repeating: "=", count: (4 - data.count % 4) % 4)
        guard let packed = Data(base64Encoded: data), let json = try? (packed as NSData).decompressed(using: .zlib) as Data,
              let menu = try? JSONDecoder().decode(Packed.self, from: json), menu.v == 1, !menu.c.isEmpty else { throw NotAMenuLink() }
        return SharedMenu(name: menu.n, categories: menu.c.map(\.category))
    }

    static func payload(name: String, categories: [Category]) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(Packed(v: 1, n: name, c: categories.map(PackedCategory.init)))) ?? Data()
    }

    // MARK: Short form (what is empty or the default is left out)

    struct Packed: Codable { let v: Int, n: String, c: [PackedCategory] }

    struct PackedCategory: Codable {
        let n: String, e: [PackedEntry]
        var f: Bool?, i: String?, c: String?, t: [TrackType]?

        init(_ category: Category) {
            n = category.name
            e = category.entries.map(PackedEntry.init)
            f = category.isFavorites ? true : nil
            i = MenuLink.icon(category.iconID)
            c = MenuLink.color(category.colorID)
            t = category.trackTypes
        }

        var category: Category {
            var category = Category(name: n, isFavorites: f == true, entries: e.map(\.entry))
            category.iconID = MenuLink.icon(i)
            category.colorID = MenuLink.color(c)
            category.trackTypes = t
            return category
        }
    }

    struct PackedItem: Codable {
        let n: String
        var s: ItemSource?, p: [String]?, x: String?

        init(name: String, source: ItemSource, path: [String], format: String? = nil) {
            n = name
            s = source == .plugins ? nil : source
            // The folders of own presets are nobody else's business.
            p = path.isEmpty || source == .userLibrary || source == .userFolders ? nil : path
            x = format
        }

        var item: PluginItem { PluginItem(uri: "", name: n, source: s ?? .plugins, path: p ?? [], format: x) }
    }

    struct PackedEntry: Codable {
        let n: String
        var s: ItemSource?, p: [String]?, i: String?, d: String?, c: String?
        /// Folder contents, chain, action, separator line, track template.
        var k: [PackedEntry]?, h: [PackedItem]?, a: LiveAction?, l: Bool?, t: TrackTemplate?

        init(_ e: Entry) {
            let item = PackedItem(name: e.name, source: e.source, path: e.path)
            n = item.n; s = item.s; p = item.p
            i = e.iconID == IconCatalog.defaultID ? nil : MenuLink.icon(e.iconID)
            d = e.displayName
            c = MenuLink.color(e.colorID)
            k = e.children?.map(PackedEntry.init)
            h = e.chain?.map { PackedItem(name: $0.name, source: $0.source, path: $0.path, format: $0.format) }
            a = e.action
            l = e.isSeparator ? true : nil
            t = e.track
        }

        var entry: Entry {
            var e = Entry(item: PackedItem(name: n, source: s ?? .plugins, path: p ?? []).item, iconID: MenuLink.icon(i) ?? IconCatalog.defaultID)
            e.displayName = d
            e.colorID = MenuLink.color(c)
            // Folders hold no folders.
            e.children = k?.map(\.entry).filter { !$0.isFolder }
            e.chain = h?.map(\.item)
            e.action = a
            e.separator = l
            e.track = e.chain == nil ? nil : t
            return e
        }
    }

    /// Only what every copy of the app has: no icons and colours of the user's own.
    private static func icon(_ id: String?) -> String? { id.flatMap { id in IconCatalog.all.contains { $0.id == id } ? id : nil } }
    private static func color(_ id: String?) -> String? { id.flatMap { id in id == ColorPalette.noneID || ColorPalette.all.contains { $0.id == id } ? id : nil } }
}

public extension LauncherConfig {
    /// Adds the shared categories below the own ones; nothing that is there changes.
    mutating func add(_ menu: SharedMenu, in items: EntryResolver.Index) {
        for var c in menu.resolved(in: items) {
            if c.isFavorites { c.name = menu.name.isEmpty ? c.name : "\(c.name) (\(menu.name))" }
            c.isFavorites = false
            c.trackTypes = nil
            let name = c.name
            var n = 2
            while categories.contains(where: { $0.name.lowercased() == c.name.lowercased() }) { c.name = "\(name) \(n)"; n += 1 }
            categories.append(c)
        }
    }

    mutating func replaceMenu(with menu: SharedMenu, in items: EntryResolver.Index) { restoreMenu(menu.resolved(in: items)) }
}
