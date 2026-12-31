import Foundation

/// The Live script ASMbridge inside a User Library ("Remote Scripts/ASMbridge").
public enum LiveScript {
    public static let name = "ASMbridge"

    /// The version of the script that comes with this app.
    public static let version = 10
    /// Live still runs an older script than this app's: after an update until Live is restarted. Nil = not known yet.
    public static func isOutdated(running: String?) -> Bool { running.map { (Int($0) ?? 0) < version } ?? false }

    public enum State: Sendable { case missing, outdated, installed }

    public struct LibraryMissing: LocalizedError {
        let path: String
        public var errorDescription: String? {
            Loc.t("Live's User Library wurde nicht gefunden: \(path)\nLiegt sie auf einem externen Laufwerk? Schließ es an und versuch es noch einmal.",
                  "Live's User Library wasn't found: \(path)\nIs it on an external drive? Connect it and try again.")
        }
    }

    public static func scriptsFolder(in library: URL) -> URL { library.appendingPathComponent("Remote Scripts") }
    public static func folder(in library: URL) -> URL { scriptsFolder(in: library).appendingPathComponent(name) }

    /// Compares the installed files with the app's own (`source`). Extra files, like Python's caches, don't matter.
    public static func state(source: URL, library: URL, fileManager fm: FileManager = .default) -> State {
        let target = folder(in: library)
        guard fm.fileExists(atPath: target.appendingPathComponent("__init__.py").path) else { return .missing }
        let files = ((try? fm.contentsOfDirectory(atPath: source.path)) ?? []).filter { $0.hasSuffix(".py") }
        let same = files.allSatisfy {
            fm.contentsEqual(atPath: source.appendingPathComponent($0).path, andPath: target.appendingPathComponent($0).path)
        }
        return same ? .installed : .outdated
    }

    /// Puts a fresh copy into "<folder>/Manual Install", for copying it into Live by hand.
    public static func export(from source: URL, to folder: URL, fileManager fm: FileManager = .default) throws -> URL {
        guard fm.fileExists(atPath: source.path) else { throw CocoaError(.fileNoSuchFile) }
        let parent = folder.appendingPathComponent("Manual Install"), copy = parent.appendingPathComponent(name)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: copy.path) { try fm.removeItem(at: copy) }
        try fm.copyItem(at: source, to: copy)
        return copy
    }

    /// Copies the script into the library, replacing an older copy.
    public static func install(from source: URL, into library: URL, fileManager fm: FileManager = .default) throws {
        guard fm.fileExists(atPath: source.path) else { throw CocoaError(.fileNoSuchFile) }
        // Live's default folder may not exist yet. Any other one was chosen in Live, so it has to be there.
        guard library == PresetImport.userLibraryURL || fm.fileExists(atPath: library.path) else { throw LibraryMissing(path: library.path) }
        let target = folder(in: library)
        try fm.createDirectory(at: scriptsFolder(in: library), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.copyItem(at: source, to: target)
        // The name before the rename: removed so Live lists only one.
        let legacy = scriptsFolder(in: library).appendingPathComponent("HMLauncherBridge")
        if fm.fileExists(atPath: legacy.path) { try? fm.removeItem(at: legacy) }
    }
}
