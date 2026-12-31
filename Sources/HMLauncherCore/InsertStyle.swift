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
            StyledItem(kind: .plugin(key: key), title: index.globalRow(forKey: key)?.title ?? UsageStats.readableName(key), style: style)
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

/// What a tick in a menu applies to: a plugin (all its formats) or a folder / category.
public struct StyleTarget: Equatable, Sendable {
    let usageKey: String?
    let place: UUID?
    /// Live's own devices have no window to keep closed, and presets don't tell which plugin's window opens.
    public let hasWindow: Bool

    public static func place(_ id: UUID) -> StyleTarget { StyleTarget(usageKey: nil, place: id, hasWindow: true) }

    public static func item(_ item: PluginItem, index: SearchIndex) -> StyleTarget {
        StyleTarget(usageKey: index.usageKey(uri: item.uri, source: item.source), place: nil, hasWindow: item.source == .plugins)
    }

    /// Separator lines, Live actions and chains have no tick of their own and are left out.
    public static func of(_ entries: [Entry], index: SearchIndex) -> [StyleTarget] {
        entries.compactMap { e in
            if e.isFolder { return place(e.id) }
            guard !e.isSeparator, e.action == nil, e.chain == nil else { return nil }
            let item = PluginItem(uri: e.uri, name: e.name, source: e.source, path: e.path)
            return .item(index.resolver.resolve(e) ?? item, index: index)
        }
    }
}

public extension LauncherConfig {
    /// On when everything it can apply to has it.
    func hasInsertStyle(_ tick: KeyPath<InsertStyle, Bool>, _ targets: [StyleTarget]) -> Bool {
        let targets = relevant(tick, targets)
        return !targets.isEmpty && targets.allSatisfy { style(of: $0)[keyPath: tick] }
    }

    /// Sets one of the two ticks and leaves the other as it is.
    mutating func setInsertStyle(_ tick: WritableKeyPath<InsertStyle, Bool>, _ on: Bool, for targets: [StyleTarget]) {
        for target in relevant(tick, targets) {
            var style = style(of: target)
            style[keyPath: tick] = on
            if let id = target.place { setInsertStyle(style, folderOrCategory: id) } else { setInsertStyle(style, usageKeys: [target.usageKey ?? ""]) }
        }
    }

    private func relevant(_ tick: KeyPath<InsertStyle, Bool>, _ targets: [StyleTarget]) -> [StyleTarget] {
        tick == \.keepClosed ? targets.filter(\.hasWindow) : targets
    }

    private func style(of target: StyleTarget) -> InsertStyle {
        guard let id = target.place else { return insertStyle(usageKey: target.usageKey ?? "") }
        return categories.first { $0.id == id }?.insertStyle
            ?? categories.lazy.compactMap { $0.entries.first { $0.id == id } }.first?.insertStyle ?? InsertStyle()
    }
}
