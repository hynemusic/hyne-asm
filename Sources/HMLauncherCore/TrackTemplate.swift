import Foundation

/// How much goes to a return track, found by its name ("Reverb"): every set has its returns in another order.
public struct TrackSend: Codable, Hashable, Sendable {
    public var name: String
    /// Live's value, 0…1.
    public var level: Double
    public init(name: String, level: Double) { self.name = name; self.level = level }
}

/// Makes a chain entry a track template: it creates a track (named like the entry) and puts the chain on it.
public struct TrackTemplate: Codable, Hashable, Sendable {
    /// Group tracks can't be created through Live's script interface.
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case midi, audio, `return`

        public var label: String {
            switch self {
            case .midi: return Loc.t("MIDI-Spur", "MIDI Track")
            case .audio: return Loc.t("Audiospur", "Audio Track")
            case .return: return Loc.t("Return-Spur", "Return Track")
            }
        }
        public var iconID: String {
            switch self {
            case .midi: return "midi"
            case .audio: return "sampler"
            case .return: return "space"
            }
        }
    }

    public var kind: Kind
    /// Red, green and blue as one number, like Live has it; nil = the colour Live picks.
    public var color: Int?
    public var sends: [TrackSend]

    public init(kind: Kind, color: Int? = nil, sends: [TrackSend] = []) { self.kind = kind; self.color = color; self.sends = sends }

    /// Never fails: a damaged template must not keep the menu it sits in from loading.
    public init(from decoder: Decoder) {
        let c = try? decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c?.decodeIfPresent(Kind.self, forKey: .kind)) ?? .midi
        color = (try? c?.decodeIfPresent(Int.self, forKey: .color)) ?? nil
        sends = (try? c?.decodeIfPresent([TrackSend].self, forKey: .sends)) ?? []
    }

    /// The first row of Live's colour palette, for the editor (Live takes the nearest colour it has).
    public static let colors = [0xFF94A6, 0xFFA529, 0xCC9927, 0xF7F47C, 0xBFFB00, 0x1AFF2F, 0x25FFA8, 0x5CFFE8, 0x8BC5FF,
                                0x5480E4, 0x92A7FF, 0xD86CE4, 0xE553A0, 0xFFFFFF]
}

/// The track selected in Live, as the script reads it. Live names the devices, not their presets or settings.
public struct TrackReading: Decodable, Equatable, Sendable {
    public struct Device: Decodable, Equatable, Sendable {
        public let name: String
        /// Live's own name for the kind of device ("Glue Compressor"), also when the user renamed it or loaded a preset.
        public let device: String
        public let plugin: Bool
        public init(name: String, device: String, plugin: Bool) { self.name = name; self.device = device; self.plugin = plugin }
    }

    public let name: String
    public let kind: TrackTemplate.Kind
    public let color: Int?
    public let sends: [TrackSend]
    public let devices: [Device]

    public init(name: String, kind: TrackTemplate.Kind, color: Int?, sends: [TrackSend], devices: [Device]) {
        self.name = name; self.kind = kind; self.color = color; self.sends = sends; self.devices = devices
    }

    public var template: TrackTemplate { TrackTemplate(kind: kind, color: color, sends: sends) }

    /// The devices found in the plugin list, in order, and the names of the others.
    public func steps(in items: [PluginItem]) -> (steps: [PluginItem], missing: [String]) {
        var steps: [PluginItem] = [], missing: [String] = []
        for d in devices {
            if let item = Self.find(d, in: items) { steps.append(item) } else { missing.append(d.name) }
        }
        return (steps, missing)
    }

    private static func find(_ d: Device, in items: [PluginItem]) -> PluginItem? {
        func named(_ name: String, _ sources: [ItemSource]) -> [PluginItem] {
            let wanted = name.lowercased()
            return items.filter { sources.contains($0.source) && $0.name.lowercased() == wanted }
        }
        if d.plugin { return named(d.name, [.plugins]).enumerated().min { (PluginVariants.rank($0.element), $0.offset) < (PluginVariants.rank($1.element), $1.offset) }?.element }
        let devices: [ItemSource] = [.instruments, .audioEffects, .midiEffects, .maxForLive]
        if d.name.lowercased() != d.device.lowercased() {
            // Live renames a device to the preset loaded into it.
            if let preset = named(d.name, [.userLibrary]).first ?? named(d.name, [.userFolders]).first
                ?? named(d.name, [.livePresets]).first(where: { $0.path.first == d.device }) { return preset }
            if let device = named(d.name, devices).first { return device }
        }
        return named(d.device, devices).first
    }
}
