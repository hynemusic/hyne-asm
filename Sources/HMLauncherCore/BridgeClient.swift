import Foundation
import Network

public struct HelloResult: Decodable, Sendable {
    public let scriptVersion: String
    public let liveVersion: String
    /// Missing on scripts before version 4: nothing beyond the basics.
    public let capabilities: BridgeCapabilities
    /// Kind of the track selected in Live; nil on scripts before version 6 or when Live couldn't tell.
    public let trackType: TrackType?

    enum CodingKeys: String, CodingKey { case scriptVersion, liveVersion, capabilities, trackType, trackInstrument }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scriptVersion = try c.decode(String.self, forKey: .scriptVersion)
        liveVersion = try c.decode(String.self, forKey: .liveVersion)
        capabilities = try c.decodeIfPresent(BridgeCapabilities.self, forKey: .capabilities)
            ?? BridgeCapabilities(moveDevice: false, multiSelect: false)
        trackType = TrackType(script: (try? c.decodeIfPresent(String.self, forKey: .trackType)).flatMap { $0 },
                              instrument: (try? c.decodeIfPresent(Bool.self, forKey: .trackInstrument)).flatMap { $0 })
    }
}

public enum BridgeError: Error, Equatable, Sendable {
    case notConnected, timeout
    case remote(String)
}

private struct Envelope<R: Decodable>: Decodable {
    let ok: Bool
    let result: R?
    let error: String?
}

private struct Empty: Decodable {}
/// Lossy: an item the app can't decode (e.g. a source a newer bridge adds) is skipped instead of failing the list.
private struct ItemsResult: Decodable {
    let items: [PluginItem]

    private struct Lossy: Decodable {
        let item: PluginItem?
        init(from decoder: Decoder) throws { item = try? PluginItem(from: decoder) }
    }
    private enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode([Lossy].self, forKey: .items).compactMap(\.item)
    }
}
private struct IDOnly: Decodable { let id: Int? }
/// A line the script sends by itself (no id): `{"event": "track", "type": "midi"}`; type null = Live couldn't tell.
private struct EventLine: Decodable { let event: String; let type: String?; let instrument: Bool? }

/// TCP client for the ASMbridge remote script (newline-delimited JSON on 127.0.0.1:47820).
/// Reconnects automatically while started.
public actor BridgeClient {
    private let host: String
    private let port: UInt16
    private let requestTimeout: TimeInterval
    /// load replies only after Live finished loading (heavy M4L/instruments take seconds).
    private let loadTimeout: TimeInterval
    /// The plugin list: Live walks its whole browser first, which takes many seconds with big libraries.
    private let listTimeout: TimeInterval
    private let livePresetsTimeout: TimeInterval
    private let reconnectInterval: TimeInterval
    private let queue = DispatchQueue(label: "hm.bridge.client")

    private var connection: NWConnection?
    private var started = false
    private var buffer = Data()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var handler: (@Sendable (Bool) -> Void)?
    private var trackHandler: (@Sendable (TrackType?) -> Void)?
    public private(set) var isConnected = false

    public init(host: String = "127.0.0.1", port: UInt16 = 47820, requestTimeout: TimeInterval = 3, loadTimeout: TimeInterval = 30, listTimeout: TimeInterval = 90, livePresetsTimeout: TimeInterval = 600, reconnectInterval: TimeInterval = 2) {
        self.host = host
        self.port = port
        self.requestTimeout = requestTimeout
        self.loadTimeout = loadTimeout
        self.listTimeout = listTimeout
        self.livePresetsTimeout = livePresetsTimeout
        self.reconnectInterval = reconnectInterval
    }

    public func setConnectionHandler(_ h: @Sendable @escaping (Bool) -> Void) { handler = h }
    /// Called whenever a track of another kind gets selected in Live (script version 6 and later).
    public func setTrackHandler(_ h: @Sendable @escaping (TrackType?) -> Void) { trackHandler = h }

    public func start() {
        guard !started else { return }
        started = true
        connect()
    }

    public func stop() {
        started = false
        teardown()
    }

    public func hello() async throws -> HelloResult {
        try decode(HelloResult.self, try await request(["cmd": "hello"]))
    }

    /// `refresh`: make Live walk its browser again (blocks Live ~1 s, longer with big libraries). Otherwise the bridge
    /// answers from its last walk; the first list after Live starts always walks.
    public func listItems(refresh: Bool = false) async throws -> [PluginItem] {
        try decode(ItemsResult.self, try await request(["cmd": "list", "refresh": refresh], timeout: listTimeout)).items
    }

    /// The presets that ship with Live (script version 7 and later). Live reads them in small steps while it keeps
    /// running, so the first answer can take a while; later ones come from the last walk unless `refresh` is set.
    public func listLivePresets(refresh: Bool = false) async throws -> [PluginItem] {
        try decode(ItemsResult.self, try await request(["cmd": "live_presets", "refresh": refresh], timeout: livePresetsTimeout)).items
    }

    /// One item or a chain, loaded in order where the options say.
    /// `fold`: one per item; script version 9 folds those in the device view, older ones ignore it.
    public func load(uris: [String], options: InsertOptions, fold: [Bool] = []) async throws {
        var body: [String: Any] = ["cmd": "load", "uris": uris, "position": options.position.rawValue,
                                   "all_selected": options.allSelectedTracks]
        // Scripts before version 4 only read "uri": they still load the (first) item.
        if let first = uris.first { body["uri"] = first }
        if fold.contains(true) { body["fold"] = fold }
        _ = try decode(Empty.self, try await request(body, timeout: loadTimeout * Double(max(uris.count, 1))), resultOptional: true)
    }

    public func run(_ action: LiveAction) async throws {
        var body: [String: Any] = ["cmd": "action", "name": action.kind.rawValue]
        if let v = action.value { body["value"] = v }
        if let v = action.value2 { body["value2"] = v }
        _ = try decode(Empty.self, try await request(body), resultOptional: true)
    }

    /// Creates a track from a template (script version 10 and later).
    public func newTrack(_ track: TrackTemplate, name: String, uris: [String], fold: [Bool] = []) async throws {
        var body: [String: Any] = ["cmd": "new_track", "kind": track.kind.rawValue, "name": name, "uris": uris,
                                   "sends": track.sends.map { ["name": $0.name, "level": $0.level] as [String: Any] }]
        if let color = track.color { body["color"] = color }
        if fold.contains(true) { body["fold"] = fold }
        _ = try decode(Empty.self, try await request(body, timeout: loadTimeout * Double(max(uris.count, 1))), resultOptional: true)
    }

    /// The track selected in Live (script version 10 and later).
    public func readTrack() async throws -> TrackReading { try decode(TrackReading.self, try await request(["cmd": "read_track"])) }

    public func load(uri: String) async throws {
        _ = try decode(Empty.self, try await request(["cmd": "load", "uri": uri], timeout: loadTimeout), resultOptional: true)
    }

    // MARK: - Requests

    private func request(_ body: [String: Any], timeout: TimeInterval? = nil) async throws -> Data {
        guard isConnected, let connection else { throw BridgeError.notConnected }
        let id = nextID
        nextID += 1
        var message = body
        message["id"] = id
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(0x0A)
        let timeout = timeout ?? requestTimeout
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            connection.send(content: data, completion: .contentProcessed { _ in })
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                await self?.fail(id, with: .timeout)
            }
        }
    }

    private func fail(_ id: Int, with error: BridgeError) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
    }

    private func decode<R: Decodable>(_ type: R.Type, _ line: Data, resultOptional: Bool = false) throws -> R {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let env = try decoder.decode(Envelope<R>.self, from: line)
        guard env.ok else { throw BridgeError.remote(env.error ?? "unknown") }
        if let result = env.result { return result }
        if resultOptional, let empty = Empty() as? R { return empty }
        throw BridgeError.remote("missing_result")
    }

    // MARK: - Connection

    private func connect() {
        guard started, connection == nil, let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            Task { await self?.handle(state, of: conn) }
        }
        conn.start(queue: queue)
    }

    private func handle(_ state: NWConnection.State, of conn: NWConnection) {
        guard conn === connection else { return }
        switch state {
        case .ready:
            setConnected(true)
            receive(on: conn)
        case .failed, .waiting, .cancelled:
            teardown()
            scheduleReconnect()
        default:
            break
        }
    }

    private func receive(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            Task { await self?.didReceive(data, complete: isComplete || error != nil, on: conn) }
        }
    }

    private func didReceive(_ data: Data?, complete: Bool, on conn: NWConnection) {
        guard conn === connection else { return }
        // Only the new part can hold a line end: the plugin list arrives as one line of over a megabyte.
        var searchFrom = buffer.endIndex
        if let data { buffer.append(data) }
        while let nl = buffer[searchFrom...].firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<nl])
            buffer = Data(buffer[buffer.index(after: nl)...])
            searchFrom = buffer.startIndex
            if let id = (try? JSONDecoder().decode(IDOnly.self, from: line))?.id {
                pending.removeValue(forKey: id)?.resume(returning: line)
            } else if let e = try? JSONDecoder().decode(EventLine.self, from: line), e.event == "track" {
                trackHandler?(TrackType(script: e.type, instrument: e.instrument))
            }
        }
        if complete {
            teardown()
            scheduleReconnect()
        } else {
            receive(on: conn)
        }
    }

    private func teardown() {
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        buffer = Data()
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(throwing: BridgeError.notConnected) }
        setConnected(false)
    }

    private func scheduleReconnect() {
        guard started else { return }
        let delay = reconnectInterval
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            await self?.connect()
        }
    }

    private func setConnected(_ value: Bool) {
        guard value != isConnected else { return }
        isConnected = value
        handler?(value)
    }
}
