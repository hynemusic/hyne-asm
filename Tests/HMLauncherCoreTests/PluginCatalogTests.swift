import XCTest
@testable import HMLauncherCore

private final class Flag: @unchecked Sendable { var value = false }

@MainActor
final class PluginCatalogTests: XCTestCase {
    func testCatalogRefreshWritesCacheAndLoadCacheRestores() async throws {
        let server = FakeBridgeServer()
        try server.start()
        defer { server.stop() }
        server.respond = { ok($0, ["items": [["uri": "u:eq", "name": "EQ Eight", "source": "audio_effects", "path": [] as [String]]]]) }
        let client = BridgeClient(port: server.port)
        await client.start()
        _ = await waitUntil { await client.isConnected }
        let cache = tempDir().appendingPathComponent("catalog-cache.json")

        let catalog = PluginCatalog(cacheURL: cache, client: client)
        try await catalog.refresh()
        XCTAssertEqual(catalog.items.map(\.name), ["EQ Eight"])

        let restored = PluginCatalog(cacheURL: cache, client: client)
        restored.loadCache()
        XCTAssertEqual(restored.items, catalog.items)
        await client.stop()
    }

    func testCatalogRefreshFailureKeepsItems() async throws {
        let cache = tempDir().appendingPathComponent("catalog-cache.json")
        let items = [PluginItem(uri: "u:1", name: "Utility", source: .audioEffects, path: [])]
        try JSONEncoder().encode(items).write(to: cache)
        let catalog = PluginCatalog(cacheURL: cache, client: BridgeClient(port: 1))
        catalog.loadCache()
        do { try await catalog.refresh(); XCTFail("expected error") } catch {}
        XCTAssertEqual(catalog.items, items)
    }

    func testLivePresetsJoinTheListAndLeaveWhenSwitchedOff() async throws {
        let server = FakeBridgeServer()
        try server.start()
        defer { server.stop() }
        let oldScript = Flag()
        server.respond = { req in
            if req["cmd"] as? String == "live_presets" {
                if oldScript.value { return ["id": req["id"] ?? 0, "ok": false, "result": NSNull(), "error": "unknown_cmd"] }
                return ok(req, ["items": [["uri": "s1", "name": "Warm Up Highs", "source": "live_presets", "path": ["Saturator"], "format": "adv"]]])
            }
            return ok(req, ["items": [["uri": "u:eq", "name": "EQ Eight", "source": "audio_effects", "path": [] as [String]]]])
        }
        let client = BridgeClient(port: server.port)
        await client.start()
        _ = await waitUntil { await client.isConnected }
        let cache = tempDir().appendingPathComponent("catalog-cache.json")
        let catalog = PluginCatalog(cacheURL: cache, client: client)

        try await catalog.refresh()
        try await catalog.refreshLivePresets()
        try await catalog.refresh(rescan: true) // keeps them
        XCTAssertEqual(catalog.items.map(\.uri), ["u:eq", "s1"])

        catalog.showsLivePresets = false
        XCTAssertEqual(catalog.items.map(\.uri), ["u:eq"])
        try await catalog.refreshLivePresets()
        XCTAssertEqual(catalog.items.map(\.uri), ["u:eq"])
        let restored = PluginCatalog(cacheURL: cache, client: client)
        restored.loadCache()
        XCTAssertEqual(restored.items.map(\.uri), ["u:eq"])

        catalog.showsLivePresets = true
        try await catalog.refreshLivePresets()
        XCTAssertEqual(catalog.items.count, 2)
        oldScript.value = true // a script that can't list them can't insert them either
        try await catalog.refreshLivePresets()
        XCTAssertEqual(catalog.items.map(\.uri), ["u:eq"])
        await client.stop()
    }
}
