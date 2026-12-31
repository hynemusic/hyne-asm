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
        let names = inserted.map { $0.name.lowercased() }
        return now.filter { window in
            guard !before.contains(window.id) else { return false }
            let title = window.title.lowercased()
            var matches = names.indices.filter { !names[$0].isEmpty && (title == names[$0] || title.hasPrefix(names[$0] + "/")) }
            // "Diva (x64)/Bass": the name with something added to it.
            if matches.isEmpty { matches = names.indices.filter { !names[$0].isEmpty && title.hasPrefix(names[$0] + " (") } }
            return !matches.isEmpty && matches.allSatisfy { inserted[$0].keepClosed }
        }.map(\.id)
    }
}

public extension SearchIndex {
    /// The plugin's name in Live's browser.
    func name(ofURI uri: String) -> String {
        resolver.resolve(Entry(item: PluginItem(uri: uri, name: "", source: .plugins, path: [])))?.name ?? ""
    }
}
