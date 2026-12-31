import Foundation

/// What happens to a device right after it was inserted. Both are off unless the user ticked them.
public struct InsertStyle: Codable, Hashable, Sendable {
    /// Folds the device in Live's device view.
    public var fold = false
    /// Closes the plugin window Live opens for it.
    public var keepClosed = false

    public init(fold: Bool = false, keepClosed: Bool = false) { self.fold = fold; self.keepClosed = keepClosed }

    /// Never fails: a damaged tick is no tick, and the menu it sits in still loads.
    public init(from decoder: Decoder) {
        let c = try? decoder.container(keyedBy: CodingKeys.self)
        fold = (try? c?.decodeIfPresent(Bool.self, forKey: .fold)) ?? false
        keepClosed = (try? c?.decodeIfPresent(Bool.self, forKey: .keepClosed)) ?? false
    }

    public var isEmpty: Bool { !fold && !keepClosed }

    public func union(_ other: InsertStyle?) -> InsertStyle {
        InsertStyle(fold: fold || other?.fold == true, keepClosed: keepClosed || other?.keepClosed == true)
    }

    /// The tick as stored: nothing when it is empty.
    var stored: InsertStyle? { isEmpty ? nil : self }

    /// One tick per chain step as stored: nothing when all are empty, filled up when some are missing.
    static func stored(_ styles: [InsertStyle], count: Int) -> [InsertStyle]? {
        let padded = (0..<count).map { styles.indices.contains($0) ? styles[$0] : InsertStyle() }
        return padded.allSatisfy(\.isEmpty) ? nil : padded
    }
}

/// Something with a tick, for the "Folded & Closed" list in the settings.
public struct StyledItem: Equatable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case plugin(key: String), category(UUID), folder(UUID)
        case chain(UUID, category: UUID)
    }
    public let kind: Kind
    public let title: String
    /// A chain: the ticks of its steps together.
    public let style: InsertStyle
    public var id: Kind { kind }
}

/// The steps of a chain while it is being edited: a tick stays with its step.
public struct ChainDraft: Equatable, Sendable {
    public private(set) var steps: [PluginItem]
    public var styles: [InsertStyle]

    public init(steps: [PluginItem] = [], styles: [InsertStyle] = []) {
        self.steps = steps
        self.styles = steps.indices.map { styles.indices.contains($0) ? styles[$0] : InsertStyle() }
    }

    public mutating func append(_ item: PluginItem) {
        steps.append(item)
        styles.append(InsertStyle())
    }

    public mutating func remove(_ index: Int) {
        guard steps.indices.contains(index) else { return }
        steps.remove(at: index)
        styles.remove(at: index)
    }

    public mutating func move(_ index: Int, by offset: Int) {
        guard steps.indices.contains(index), steps.indices.contains(index + offset) else { return }
        steps.swapAt(index, index + offset)
        styles.swapAt(index, index + offset)
    }
}

public extension LauncherConfig {
    /// The plugin's own tick (shared by its formats).
    func insertStyle(usageKey: String) -> InsertStyle { insertStyles?[usageKey] ?? InsertStyle() }

    mutating func setInsertStyle(_ style: InsertStyle, usageKeys: [String]) {
        var all = insertStyles ?? [:]
        for key in usageKeys where !key.isEmpty { all[key] = style.stored }
        insertStyles = all.isEmpty ? nil : all
    }

    mutating func setInsertStyle(_ style: InsertStyle, folderOrCategory id: UUID) {
        for c in categories.indices {
            if categories[c].id == id { categories[c].insertStyle = style.stored }
            for e in categories[c].entries.indices where categories[c].entries[e].id == id {
                categories[c].entries[e].insertStyle = style.stored
            }
        }
    }

    /// What to do with each device the row inserts, in order: the plugin's own tick, plus the ones of the place it
    /// was picked from and of its chain step (see `PanelRow`).
    func insertStyles(for row: PanelRow, index: SearchIndex) -> [InsertStyle] {
        (row.chain ?? [row.uri]).enumerated().map { i, uri in
            insertStyle(uri: uri, index: index).union(row.placeStyle)
                .union(row.stepStyles.indices.contains(i) ? row.stepStyles[i] : nil)
        }
    }

    /// The plugin's own tick, looked up by the address in Live's browser.
    func insertStyle(uri: String, index: SearchIndex) -> InsertStyle {
        guard insertStyles != nil else { return InsertStyle() }
        return insertStyle(usageKey: index.usageKey(uri: uri, source: .plugins))
            .union(insertStyle(usageKey: index.usageKey(uri: uri, source: .livePresets)))
    }

    /// Everything with a tick: plugins by name, then the menu from top to bottom.
    func styledItems(index: SearchIndex) -> [StyledItem] {
        var result = (insertStyles ?? [:]).map { key, style in
            StyledItem(kind: .plugin(key: key), title: index.globalRow(forKey: key)?.title ?? key, style: style)
        }.sorted { ($0.title.lowercased(), $0.title) < ($1.title.lowercased(), $1.title) }
        for category in categories {
            if let style = category.insertStyle?.stored {
                result.append(StyledItem(kind: .category(category.id), title: category.name, style: style))
            }
            for entry in category.entries {
                if entry.isFolder, let style = entry.insertStyle?.stored {
                    result.append(StyledItem(kind: .folder(entry.id), title: entry.title, style: style))
                }
                for e in [entry] + (entry.children ?? []) {
                    guard let style = e.chainStyles?.reduce(InsertStyle(), { $0.union($1) }).stored else { continue }
                    result.append(StyledItem(kind: .chain(e.id, category: category.id), title: e.title, style: style))
                }
            }
        }
        return result
    }
}
