import Foundation

@MainActor
public final class PluginCatalog: ObservableObject {
    @Published public private(set) var items: [PluginItem] = [] { didSet { builtIndex = nil } }
    /// Built once per plugin list, when first needed; use it to resolve entries while drawing.
    public var index: EntryResolver.Index {
        if let builtIndex { return builtIndex }
        let index = EntryResolver.Index(items)
        builtIndex = index
        return index
    }
    private var builtIndex: EntryResolver.Index?
    private let cacheURL: URL
    private let client: BridgeClient

    public init(cacheURL: URL, client: BridgeClient) {
        self.cacheURL = cacheURL
        self.client = client
    }

    public static var defaultCacheURL: URL {
        ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("catalog-cache.json")
    }

    public func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let cached = try? JSONDecoder().decode([PluginItem].self, from: data) else { return }
        items = showsLivePresets ? cached : cached.filter { $0.source != .livePresets }
    }

    /// Whether Live's own presets belong in the list. Switched off, they go at once and Live isn't asked for them.
    public var showsLivePresets = true {
        didSet {
            guard oldValue, !showsLivePresets, items.contains(where: { $0.source == .livePresets }) else { return }
            store(items.filter { $0.source != .livePresets })
        }
    }

    /// Reads Live's own presets, which takes Live a while; the rest of the list is untouched. On failure the current
    /// ones are kept, except with a script that doesn't know them: it couldn't insert them either.
    public func refreshLivePresets(rescan: Bool = false) async throws {
        guard showsLivePresets else { return }
        let fresh: [PluginItem]
        do {
            fresh = try await client.listLivePresets(refresh: rescan).filter { $0.source == .livePresets }
        } catch BridgeError.remote(let code) where code == "unknown_cmd" {
            fresh = []
        }
        guard showsLivePresets else { return } // switched off meanwhile
        store(items.filter { $0.source != .livePresets } + fresh)
    }

    /// Everything but Live's own presets. On failure the current items are kept. `rescan`: Live walks its browser again (new plugins, new presets).
    public func refresh(rescan: Bool = false) async throws {
        let own = try await client.listItems(refresh: rescan)
        store(own + items.filter { $0.source == .livePresets })
    }

    private func store(_ fresh: [PluginItem]) {
        guard fresh != items else { return } // nothing changed: no redraws, no index rebuild
        items = fresh
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(fresh).write(to: cacheURL, options: .atomic)
    }
}
