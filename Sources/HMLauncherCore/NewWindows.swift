import Foundation

/// Picks the plugin windows Live opened for devices inserted with "Keep Plugin Window Closed". A window that can't
/// be matched for certain stays open.
public enum NewWindows {
    public struct Window: Equatable, Sendable {
        public let id: String, title: String
        public init(id: String, title: String) { self.id = id; self.title = title }
    }
    public struct Item: Equatable, Sendable {
        public let name: String, keepClosed: Bool
        public init(name: String, keepClosed: Bool) { self.name = name; self.keepClosed = keepClosed }
    }

    /// Ids of the windows to close now; `before` = windows that were open before inserting, never returned.
    /// Live titles a plugin window "Plugin/Track".
    public static func toClose(before: Set<String>, now: [Window], inserted: [Item]) -> [String] {
        now.filter { !before.contains($0.id) && tickedName(of: $0, in: inserted) != nil }.map(\.id)
    }

    /// The inserted plugin the window belongs to, when all of that name have the tick.
    private static func tickedName(of window: Window, in inserted: [Item]) -> String? {
        let names = inserted.map { $0.name.lowercased() }, title = window.title.lowercased()
        var matches = names.indices.filter { !names[$0].isEmpty && (title == names[$0] || title.hasPrefix(names[$0] + "/")) }
        // "Diva (x64)/Bass": the name with something added to it.
        if matches.isEmpty { matches = names.indices.filter { !names[$0].isEmpty && title.hasPrefix(names[$0] + " (") } }
        guard let first = matches.first, matches.allSatisfy({ inserted[$0].keepClosed }) else { return nil }
        return names[first]
    }

    /// Counts along while the windows come: every ticked plugin closes one window (on all tracks: one per track), so the
    /// same plugin opened by hand afterwards stays open.
    public struct Closing: Sendable {
        private let inserted: [Item], allTracks: Bool
        /// What was closed so far, by plugin name (on all tracks: by window title).
        private var used: [String: Int] = [:]

        public init(_ inserted: [Item], allTracks: Bool) { self.inserted = inserted; self.allTracks = allTracks }

        public func next(before: Set<String>, now: [Window]) -> [Window] {
            var used = used
            return now.filter { window in
                guard !before.contains(window.id), let name = NewWindows.tickedName(of: window, in: inserted) else { return false }
                let key = key(window, name)
                guard used[key, default: 0] < count(name) else { return false }
                used[key, default: 0] += 1
                return true
            }
        }

        public mutating func closed(_ window: Window) {
            if let name = NewWindows.tickedName(of: window, in: inserted) { used[key(window, name), default: 0] += 1 }
        }

        /// Nothing more to wait for. Never on all tracks: the app doesn't know how many there are.
        public var isDone: Bool {
            !allTracks && inserted.allSatisfy { !$0.keepClosed || used[$0.name.lowercased(), default: 0] >= count($0.name.lowercased()) }
        }

        private func key(_ window: Window, _ name: String) -> String { allTracks ? window.title.lowercased() : name }
        private func count(_ name: String) -> Int { inserted.filter { $0.name.lowercased() == name }.count }
    }
}

public extension SearchIndex {
    /// The plugin's name in Live's browser.
    func name(ofURI uri: String) -> String {
        resolver.resolve(Entry(item: PluginItem(uri: uri, name: "", source: .plugins, path: [])))?.name ?? ""
    }
}
