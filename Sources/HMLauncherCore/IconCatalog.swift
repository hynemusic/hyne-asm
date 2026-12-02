public struct IconDef: Hashable, Sendable {
    public let id: String
    let labelDE: String
    let labelEN: String
    public let symbolName: String
    public var label: String { Loc.t(labelDE, labelEN) }

    init(id: String, label: String, en: String? = nil, symbolName: String) {
        self.id = id
        labelDE = label
        labelEN = en ?? label
        self.symbolName = symbolName
    }
}

/// SF Symbols available on macOS 13. Ids are stored in the config — never rename an existing id.
public enum IconCatalog {
    public static let defaultID = "generic"
    public static let folderID = "folder"

    public static let all: [IconDef] = [
        IconDef(id: "generic", label: "Plugin", symbolName: "puzzlepiece.extension"),
        IconDef(id: "folder", label: "Ordner", en: "Folder", symbolName: "folder"),
        // Dynamics & EQ
        IconDef(id: "eq", label: "EQ", symbolName: "slider.vertical.3"),
        IconDef(id: "eq-curve", label: "EQ-Kurve", en: "EQ curve", symbolName: "point.topleft.down.curvedto.point.bottomright.up"),
        IconDef(id: "filter", label: "Filter", symbolName: "line.diagonal"),
        IconDef(id: "compressor", label: "Kompressor", en: "Compressor", symbolName: "arrow.down.right.and.arrow.up.left"),
        IconDef(id: "glue", label: "Bus-Comp", symbolName: "rectangle.compress.vertical"),
        IconDef(id: "limiter", label: "Limiter", symbolName: "arrow.down.to.line"),
        IconDef(id: "gate", label: "Gate", symbolName: "door.left.hand.closed"),
        IconDef(id: "deesser", label: "De-Esser", symbolName: "mouth"),
        IconDef(id: "transient", label: "Transient", symbolName: "bolt"),
        // Space & time
        IconDef(id: "reverb", label: "Reverb", symbolName: "dot.radiowaves.left.and.right"),
        IconDef(id: "delay", label: "Delay", symbolName: "repeat"),
        IconDef(id: "echo", label: "Echo", symbolName: "wave.3.right"),
        IconDef(id: "stereo", label: "Stereo", symbolName: "arrow.left.and.right"),
        IconDef(id: "space", label: "Raum", en: "Room", symbolName: "cube.transparent"),
        // Color
        IconDef(id: "saturation", label: "Sättigung", en: "Saturation", symbolName: "flame"),
        IconDef(id: "distortion", label: "Distortion", symbolName: "waveform.badge.exclamationmark"),
        IconDef(id: "bitcrush", label: "Bitcrush", symbolName: "square.grid.3x3"),
        IconDef(id: "tape", label: "Tape", symbolName: "recordingtape"),
        IconDef(id: "console", label: "Konsole", en: "Console", symbolName: "dial.high"),
        IconDef(id: "texture", label: "Textur", en: "Texture", symbolName: "circle.hexagongrid"),
        // Modulation & pitch
        IconDef(id: "modulation", label: "Modulation", symbolName: "waveform.path.ecg"),
        IconDef(id: "chorus", label: "Chorus", symbolName: "water.waves"),
        IconDef(id: "phaser", label: "Phaser", symbolName: "circle.lefthalf.filled"),
        IconDef(id: "pitch", label: "Pitch", symbolName: "tuningfork"),
        IconDef(id: "vocal", label: "Vocal", symbolName: "music.mic"),
        // Instruments
        IconDef(id: "synth", label: "Synth", symbolName: "waveform"),
        IconDef(id: "sine", label: "Sinus", en: "Sine", symbolName: "alternatingcurrent"),
        IconDef(id: "keys", label: "Keys", symbolName: "pianokeys"),
        IconDef(id: "sampler", label: "Sampler", symbolName: "waveform.path"),
        IconDef(id: "drums", label: "Drums", symbolName: "circle.grid.3x3"),
        IconDef(id: "bass", label: "Bass", symbolName: "speaker.wave.3"),
        IconDef(id: "strings", label: "Strings", symbolName: "music.quarternote.3"),
        IconDef(id: "pad", label: "Pad", symbolName: "cloud"),
        // Tools
        IconDef(id: "utility", label: "Utility", symbolName: "dial.medium"),
        IconDef(id: "meter", label: "Meter", symbolName: "chart.bar"),
        IconDef(id: "analyzer", label: "Analyzer", symbolName: "waveform.badge.magnifyingglass"),
        IconDef(id: "tuner", label: "Tuner", symbolName: "gauge.medium"),
        IconDef(id: "midi", label: "MIDI", symbolName: "pianokeys.inverse"),
        IconDef(id: "arp", label: "Arp", symbolName: "arrow.up.right"),
        IconDef(id: "chord", label: "Chord", symbolName: "music.note.list"),
        IconDef(id: "rack", label: "Rack", symbolName: "square.stack.3d.up"),
        // Added after researching what common plugins do
        IconDef(id: "amp", label: "Amp", symbolName: "guitars"),
        IconDef(id: "mic", label: "Mikrofon", en: "Mic", symbolName: "mic"),
        IconDef(id: "repair", label: "Reparatur", en: "Repair", symbolName: "bandage"),
        IconDef(id: "headphones", label: "Kopfhörer", en: "Headphones", symbolName: "headphones"),
        IconDef(id: "mastering", label: "Mastering", symbolName: "crown"),
        IconDef(id: "resonance", label: "Resonanzen", en: "Resonance", symbolName: "waveform.badge.minus"),
        IconDef(id: "sidechain", label: "Sidechain", symbolName: "chart.line.downtrend.xyaxis"),
        IconDef(id: "granular", label: "Granular", symbolName: "circle.dotted"),
        IconDef(id: "star", label: "Favorit", en: "Favorite", symbolName: "star"),
        IconDef(id: "heart", label: "Herz", en: "Heart", symbolName: "heart"),
        IconDef(id: "sparkles", label: "Magic", symbolName: "sparkles"),
        // Added in 1.3: sound design, instruments, tools and plain markers (also for categories)
        IconDef(id: "hardware", label: "Hardware", symbolName: "cpu"),
        IconDef(id: "vintage", label: "Vintage", symbolName: "radio"),
        IconDef(id: "lofi", label: "Lo-Fi", symbolName: "hifispeaker"),
        IconDef(id: "glitch", label: "Glitch", symbolName: "bolt.horizontal"),
        IconDef(id: "looper", label: "Looper", symbolName: "arrow.triangle.2.circlepath"),
        IconDef(id: "vocoder", label: "Vocoder", symbolName: "person.wave.2"),
        IconDef(id: "drum-machine", label: "Drumcomputer", en: "Drum machine", symbolName: "square.grid.4x3.fill"),
        IconDef(id: "guitar", label: "Gitarre", en: "Guitar", symbolName: "guitars.fill"),
        IconDef(id: "brass", label: "Bläser", en: "Brass", symbolName: "megaphone"),
        IconDef(id: "wind", label: "Wind", symbolName: "wind"),
        IconDef(id: "bell", label: "Glocke", en: "Bell", symbolName: "bell"),
        IconDef(id: "field", label: "Field Recording", en: "Field recording", symbolName: "leaf"),
        IconDef(id: "spectral", label: "Spektral", en: "Spectral", symbolName: "chart.bar.xaxis"),
        IconDef(id: "multiband", label: "Multiband", symbolName: "slider.horizontal.3"),
        IconDef(id: "clipper", label: "Clipper", symbolName: "scissors"),
        IconDef(id: "exciter", label: "Exciter", symbolName: "sun.max"),
        IconDef(id: "imager", label: "Imager", symbolName: "circle.circle"),
        IconDef(id: "envelope", label: "Hüllkurve", en: "Envelope", symbolName: "chart.line.uptrend.xyaxis"),
        IconDef(id: "sequencer", label: "Sequencer", symbolName: "rectangle.split.3x1"),
        IconDef(id: "metronome", label: "Metronom", en: "Metronome", symbolName: "metronome"),
        IconDef(id: "clock", label: "Zeit", en: "Time", symbolName: "clock"),
        IconDef(id: "freeze", label: "Freeze", symbolName: "snowflake"),
        IconDef(id: "random", label: "Zufall", en: "Random", symbolName: "dice"),
        IconDef(id: "noise", label: "Rauschen", en: "Noise", symbolName: "aqi.medium"),
        IconDef(id: "vinyl", label: "Vinyl", symbolName: "record.circle"),
        IconDef(id: "radio", label: "Funk", en: "Radio", symbolName: "antenna.radiowaves.left.and.right"),
        IconDef(id: "speaker", label: "Lautsprecher", en: "Speaker", symbolName: "speaker.wave.2"),
        IconDef(id: "water", label: "Wasser", en: "Water", symbolName: "drop"),
        IconDef(id: "ambient", label: "Ambient", symbolName: "moon.stars"),
        IconDef(id: "infinity", label: "Unendlich", en: "Infinity", symbolName: "infinity"),
        IconDef(id: "atom", label: "Experimentell", en: "Experimental", symbolName: "atom"),
        IconDef(id: "target", label: "Ziel", en: "Target", symbolName: "scope"),
        IconDef(id: "idea", label: "Idee", en: "Idea", symbolName: "lightbulb"),
        IconDef(id: "wand", label: "Zauberstab", en: "Wand", symbolName: "wand.and.stars"),
        IconDef(id: "paint", label: "Pinsel", en: "Brush", symbolName: "paintbrush"),
        IconDef(id: "hammer", label: "Werkzeug", en: "Tool", symbolName: "hammer"),
        IconDef(id: "gear", label: "Zahnrad", en: "Gear", symbolName: "gearshape"),
        IconDef(id: "game", label: "Chiptune", symbolName: "gamecontroller"),
        IconDef(id: "film", label: "Film", symbolName: "film"),
        IconDef(id: "globe", label: "Welt", en: "World", symbolName: "globe"),
        IconDef(id: "tag", label: "Etikett", en: "Tag", symbolName: "tag"),
        IconDef(id: "flag", label: "Flagge", en: "Flag", symbolName: "flag"),
        IconDef(id: "bookmark", label: "Lesezeichen", en: "Bookmark", symbolName: "bookmark"),
    ]

    /// Icons the user added (`UserIcons`) are stored as "user:<file name>".
    public static let userPrefix = "user:"

    public static func isUser(_ id: String) -> Bool { id.hasPrefix(userPrefix) }

    /// The SF Symbol for a built-in icon. A user icon's id comes back unchanged (the app draws its image file).
    public static func symbolName(for id: String) -> String {
        if isUser(id) { return id }
        return all.first { $0.id == id }?.symbolName ?? all[0].symbolName
    }
}
