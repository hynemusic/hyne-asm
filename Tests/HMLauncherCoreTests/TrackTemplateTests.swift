import XCTest
@testable import HMLauncherCore

final class TrackTemplateTests: XCTestCase {
    let proQ = item("Pro-Q 4", uri: "u:q3", path: ["VST3", "FabFilter"])
    let proQAU = item("Pro-Q 4", uri: "u:qau", path: ["AUv2", "FabFilter"])
    let glue = PluginItem(uri: "u:glue", name: "Glue Compressor", source: .audioEffects, path: [])
    let warm = PluginItem(uri: "u:warm", name: "Warm Glue", source: .userLibrary, path: ["Presets"], format: "adv")
    let factory = PluginItem(uri: "u:fac", name: "Warm Glue", source: .livePresets, path: ["Saturator"], format: "adv")
    let lfo = PluginItem(uri: "u:lfo", name: "LFO", source: .maxForLive, path: ["Max Audio Effect"])
    let vocal = TrackTemplate(kind: .audio, color: 0xFF94A6, sends: [TrackSend(name: "Reverb", level: 0.5)])

    func config(_ steps: [PluginItem], _ track: TrackTemplate) -> LauncherConfig {
        var c = LauncherConfig.makeDefault()
        c.addChain(named: "Vocal", steps: steps, track: track, to: c.favoritesID)
        return c
    }

    func testEntryKeepsItsTemplate() throws {
        let c = config([proQ], vocal)
        let back = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.categories[0].entries[0].track, vocal)
        XCTAssertEqual(back.categories[0].entries[0].iconID, "sampler")
    }

    /// A damaged template must not take the whole menu with it.
    func testDamagedTemplateStillLoads() throws {
        let t = try JSONDecoder().decode(TrackTemplate.self, from: Data(#"{"kind":"hologram","color":"red","sends":[{"name":"A"}]}"#.utf8))
        XCTAssertEqual(t, TrackTemplate(kind: .midi))
    }

    func testRowInsertsTheTemplate() {
        let c = config([proQ], vocal)
        let row = PanelState(config: c, items: [proQ]).rows[0]
        XCTAssertEqual(row.track, vocal)
        XCTAssertEqual(row.chain, ["u:q3"])
        XCTAssertTrue(row.isAvailable)
        XCTAssertFalse(PanelState(config: c, items: [glue]).rows[0].isAvailable, "a missing plugin greys it out")
    }

    func testTemplateWithoutPluginsWorksButAnEmptyChainDoesNot() {
        XCTAssertTrue(PanelState(config: config([], TrackTemplate(kind: .midi)), items: [proQ]).rows[0].isAvailable)
        var c = LauncherConfig.makeDefault()
        c.addChain(named: "Empty", steps: [], to: c.favoritesID)
        XCTAssertFalse(PanelState(config: c, items: [proQ]).rows[0].isAvailable)
    }

    func testEditingKeepsOrRemovesTheTemplate() {
        var c = config([proQ], vocal)
        let id = c.categories[0].entries[0].id
        c.updateChain(id, in: c.favoritesID, name: "Keys", steps: [glue], track: TrackTemplate(kind: .return))
        XCTAssertEqual(c.categories[0].entries[0].track?.kind, .return)
        XCTAssertEqual(c.categories[0].entries[0].name, "Keys")
    }

    func testReadingFindsPluginsDevicesAndOwnPresets() {
        let reading = TrackReading(name: "Vocal", kind: .audio, color: 5, sends: [], devices: [
            .init(name: "Pro-Q 4", device: "", plugin: true),
            .init(name: "Glue Compressor", device: "Glue Compressor", plugin: false),
            .init(name: "Warm Glue", device: "Glue Compressor", plugin: false),
            .init(name: "My renamed glue", device: "Glue Compressor", plugin: false),
            .init(name: "LFO", device: "Max Audio Effect", plugin: false),
            .init(name: "Gone", device: "", plugin: true)])
        let found = reading.steps(in: [factory, proQAU, proQ, glue, warm, lfo])
        XCTAssertEqual(found.steps.map(\.uri), ["u:q3", "u:glue", "u:warm", "u:glue", "u:lfo"])
        XCTAssertEqual(found.missing, ["Gone"])
        XCTAssertEqual(reading.template, TrackTemplate(kind: .audio, color: 5, sends: []))
    }

    /// Live's presets only count for their own device.
    func testFactoryPresetOfAnotherDeviceIsNotTaken() {
        let reading = TrackReading(name: "", kind: .audio, color: nil, sends: [], devices: [.init(name: "Warm Glue", device: "Glue Compressor", plugin: false)])
        XCTAssertEqual(reading.steps(in: [factory, glue]).steps.map(\.uri), ["u:glue"])
    }

    func testBridgeSendsAndReads() async throws {
        let server = FakeBridgeServer()
        nonisolated(unsafe) var got: [String: Any] = [:]
        server.respond = { req in
            if req["cmd"] as? String == "read_track" {
                return ok(req, ["name": "Vocal", "kind": "audio", "color": 7, "sends": [["name": "Reverb", "level": 0.25]],
                                "devices": [["name": "Pro-Q 4", "device": "", "plugin": true]]])
            }
            got = req
            return ok(req)
        }
        try server.start()
        defer { server.stop() }
        let client = BridgeClient(port: server.port)
        await client.start()
        for _ in 0..<100 { if await client.isConnected { break }; try await Task.sleep(nanoseconds: 20_000_000) }
        try await client.newTrack(vocal, name: "Vocal", uris: ["u:q3"], fold: [true])
        XCTAssertEqual(got["cmd"] as? String, "new_track")
        XCTAssertEqual(got["kind"] as? String, "audio")
        XCTAssertEqual(got["name"] as? String, "Vocal")
        XCTAssertEqual(got["color"] as? Int, 0xFF94A6)
        XCTAssertEqual(got["uris"] as? [String], ["u:q3"])
        XCTAssertEqual(got["fold"] as? [Bool], [true])
        XCTAssertEqual((got["sends"] as? [[String: Any]])?.first?["level"] as? Double, 0.5)
        let reading = try await client.readTrack()
        XCTAssertEqual(reading.sends, [TrackSend(name: "Reverb", level: 0.25)])
        XCTAssertEqual(reading.devices.map(\.name), ["Pro-Q 4"])
        await client.stop()
    }
}
