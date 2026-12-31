import Foundation

/// Searching Live sets from the quick search. Stored as an optional block in the config.
public struct ProjectSettings: Codable, Equatable, Sendable {
    /// Subfolders are included.
    public var folders: [String] = []
    /// What to type in the empty quick search to switch to projects; empty = off.
    public var trigger = "  "
    public var showBackups = false
    /// Opens the quick search right in the projects; empty = off (the default).
    public var keys: [KeyCombo] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        folders = try c.decodeIfPresent([String].self, forKey: .folders) ?? []
        trigger = try c.decodeIfPresent(String.self, forKey: .trigger) ?? "  "
        showBackups = try c.decodeIfPresent(Bool.self, forKey: .showBackups) ?? false
        keys = try c.decodeIfPresent([KeyCombo].self, forKey: .keys) ?? []
    }

    /// The trigger with its spaces made visible.
    public var triggerLabel: String { trigger.replacingOccurrences(of: " ", with: "␣") }

    /// Only letters or digits: plugins that start with them can't be typed any more.
    public var triggerHidesPlugins: Bool { !trigger.isEmpty && trigger.allSatisfy { $0.isLetter || $0.isNumber } }
}

/// One set file (.als) in the user's project folders.
public struct LiveSet: Codable, Equatable, Hashable, Sendable {
    public let path: String
    /// File name without ".als".
    public let name: String
    public let project: String
    public let changed: Date
    /// In one of the "Backup" folders Live makes.
    public let isBackup: Bool

    public init(path: String, name: String, project: String, changed: Date, isBackup: Bool) {
        self.path = path; self.name = name; self.project = project; self.changed = changed; self.isBackup = isBackup
    }
}

/// Whether a folder can be added to the list; the texts are entries of the list.
public enum FolderCheck: Equatable, Sendable {
    case new, alreadyIn(String)
    /// The new folder is around these.
    case contains([String])
}

public enum Projects {
    public static func check(_ folder: String, in folders: [String]) -> FolderCheck {
        let new = real(folder)
        let known = folders.map { (entry: $0, path: real($0)) }
        if let around = known.first(where: { isInside(new, $0.path) }) { return .alreadyIn(around.entry) }
        let inside = known.filter { isInside($0.path, new) }
        return inside.isEmpty ? .new : .contains(inside.map(\.entry))
    }

    /// Every set in the folders, each file once, plus the folders that can't be read right now (drive not connected).
    /// Hidden files and folders are skipped, links inside the folders aren't followed.
    public static func scan(_ folders: [String]) -> (sets: [LiveSet], unreachable: [String]) {
        var sets: [LiveSet] = [], seen = Set<String>(), unreachable: [String] = []
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        for folder in folders {
            let root = real(folder)
            guard (try? FileManager.default.contentsOfDirectory(atPath: root)) != nil,
                  let files = FileManager.default.enumerator(at: URL(fileURLWithPath: root, isDirectory: true), includingPropertiesForKeys: Array(keys),
                                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                unreachable.append(folder)
                continue
            }
            let depth = URL(fileURLWithPath: root).pathComponents.count
            for case let url as URL in files where url.pathExtension.lowercased() == "als" {
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true, seen.insert(url.path).inserted else { continue }
                let parts = url.pathComponents, name = url.deletingPathExtension().lastPathComponent
                // Folders below the one in the list; a folder the user picked themself is never "a backup".
                let inner = Array(parts[min(depth, parts.count - 1)..<(parts.count - 1)])
                let around = parts[..<(parts.count - 1)].last { !isBackup($0) } ?? ""
                sets.append(LiveSet(path: url.path, name: name, project: inner.last { $0.lowercased().hasSuffix(" project") } ?? around,
                                    changed: values.contentModificationDate ?? .distantPast, isBackup: inner.contains(where: isBackup)))
            }
        }
        return (sets, unreachable)
    }

    private static func isBackup(_ folder: String) -> Bool { folder.lowercased() == "backup" }

    private static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    /// The path without links, "..", a trailing slash, and in the spelling the disk uses.
    private static func real(_ path: String) -> String {
        // realpath follows the links, the canonical path then gives the spelling on disk.
        let resolved = realpath(path, nil).map { p -> String in defer { free(p) }; return String(cString: p) }
        let url = resolved.map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: path).standardizedFileURL
        return (try? url.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? url.resolvingSymlinksInPath().path
    }
}

/// The sets prepared for searching (built once per reading, then used for every typed letter).
public struct ProjectIndex: Sendable {
    public static let maxResults = 30

    /// Newest first.
    public let sets: [LiveSet]
    private let names: [SearchMatcher.Prepared]
    /// Name and project folder together, for words from both.
    private let both: [SearchMatcher.Prepared]
    private let repeated: Set<String>

    public init(_ sets: [LiveSet] = []) {
        self.sets = sets.sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.path < $1.path }
        names = self.sets.map { SearchMatcher.Prepared($0.name) }
        both = self.sets.map { SearchMatcher.Prepared($0.name + " " + $0.project) }
        repeated = Set(Dictionary(grouping: self.sets) { $0.name.lowercased() }.filter { $0.value.count > 1 }.keys)
    }

    /// Hits in the name first, then in the project folder; equal ones newest first.
    public func search(_ text: String, showBackups: Bool) -> [LiveSet] {
        let query = SearchMatcher.Prepared(text)
        let isEmpty = text.trimmingCharacters(in: .whitespaces).isEmpty
        var hits: [(index: Int, score: Int)] = []
        for i in sets.indices where showBackups || !sets[i].isBackup {
            if isEmpty { hits.append((i, 0)) } else if let s = SearchMatcher.score(names[i], query) { hits.append((i, 1000 + s)) }
            else if let s = SearchMatcher.score(both[i], query) { hits.append((i, s)) }
            if isEmpty, hits.count == Self.maxResults { break }
        }
        hits.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return hits.prefix(Self.maxResults).map { sets[$0.index] }
    }

    /// Another set has the same name: show where this one is.
    public func needsPath(_ set: LiveSet) -> Bool { repeated.contains(set.name.lowercased()) }
}

public extension LauncherConfig {
    /// `projects` with its defaults filled in.
    var projectSettings: ProjectSettings {
        get { projects ?? ProjectSettings() }
        set { projects = newValue == ProjectSettings() ? nil : newValue }
    }

    func isSearchProjectsShortcut(keyCode: UInt16, modifiers: ModifierSet) -> Bool {
        projectSettings.keys.contains(KeyCombo(keyCode: keyCode, modifiers: modifiers))
    }
}
