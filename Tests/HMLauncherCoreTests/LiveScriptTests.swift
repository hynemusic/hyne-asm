import XCTest
@testable import HMLauncherCore

/// The Live script has to land in the User Library Live really uses, or Live never lists it.
final class LiveScriptTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let fm = FileManager.default

    private func write(_ text: String, _ path: String) throws {
        let file = root.appendingPathComponent(path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func config(_ parent: String) -> String {
        "<Ableton><UserLibrary><LibraryProject Id=\"0\"><ProjectName Value=\"My Library\" /><ProjectPath Value=\"\(parent)\" /></LibraryProject></UserLibrary></Ableton>"
    }

    func testUserLibraryFollowsLivesSettings() throws {
        defer { try? fm.removeItem(at: root) }
        try write(config("/Volumes/Audio &amp; More"), "prefs/Live 12.4/Library.cfg")
        XCTAssertEqual(LibraryLocations.userLibrary(liveVersion: "12.4", root: root.appendingPathComponent("prefs")).path,
                       "/Volumes/Audio & More/My Library")
        XCTAssertEqual(LibraryLocations.userLibrary(liveVersion: nil, root: root.appendingPathComponent("nothing")), PresetImport.userLibraryURL)
    }

    func testInstallUpdateAndState() throws {
        defer { try? fm.removeItem(at: root) }
        try write("new", "app/ASMbridge/__init__.py")
        try write("x", "library/keep.txt")
        try write("old name", "library/Remote Scripts/HMLauncherBridge/__init__.py")
        try write("other", "library/Remote Scripts/Someone/__init__.py")
        let source = root.appendingPathComponent("app/ASMbridge"), library = root.appendingPathComponent("library")
        XCTAssertEqual(LiveScript.state(source: source, library: library), .missing)
        try LiveScript.install(from: source, into: library)
        XCTAssertEqual(LiveScript.state(source: source, library: library), .installed)
        XCTAssertFalse(fm.fileExists(atPath: library.appendingPathComponent("Remote Scripts/HMLauncherBridge").path))
        XCTAssertTrue(fm.fileExists(atPath: library.appendingPathComponent("Remote Scripts/Someone/__init__.py").path))
        try write("cache", "library/Remote Scripts/ASMbridge/__pycache__/a.pyc")   // written by Live
        XCTAssertEqual(LiveScript.state(source: source, library: library), .installed)
        try write("newer", "app/ASMbridge/__init__.py")
        XCTAssertEqual(LiveScript.state(source: source, library: library), .outdated)
        try LiveScript.install(from: source, into: library)
        XCTAssertEqual(LiveScript.state(source: source, library: library), .installed)
    }

    func testExportsAFreshCopy() throws {
        defer { try? fm.removeItem(at: root) }
        try write("new", "app/ASMbridge/__init__.py")
        try write("stale", "support/Manual Install/ASMbridge/old.py")
        let copy = try LiveScript.export(from: root.appendingPathComponent("app/ASMbridge"), to: root.appendingPathComponent("support"))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: copy.path), ["__init__.py"])
        XCTAssertEqual(copy.lastPathComponent, "ASMbridge")
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("app/ASMbridge/__init__.py").path))
    }

    /// macOS 27.3 moved the permission; the texts have to follow.
    func testPermissionPaneByVersion() {
        func pane(_ major: Int, _ minor: Int) -> ClickPermission {
            .pane(for: OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
        }
        XCTAssertEqual([pane(13, 0), pane(26, 5), pane(27, 2)], [.accessibility, .accessibility, .accessibility])
        XCTAssertEqual([pane(27, 3), pane(27, 10), pane(28, 0)], [.protectionOverride, .protectionOverride, .protectionOverride])
    }

    /// A library on a drive that isn't connected: say so instead of installing where Live doesn't look.
    func testMissingLibraryIsAnError() throws {
        defer { try? fm.removeItem(at: root) }
        try write("new", "app/ASMbridge/__init__.py")
        let gone = root.appendingPathComponent("gone/User Library")
        XCTAssertThrowsError(try LiveScript.install(from: root.appendingPathComponent("app/ASMbridge"), into: gone)) {
            XCTAssertTrue($0.localizedDescription.contains(gone.path))
        }
        XCTAssertFalse(fm.fileExists(atPath: gone.path))
    }

    func testLiveStillRunsAnOlderScript() throws {
        XCTAssertTrue(LiveScript.isOutdated(running: "8"))
        XCTAssertTrue(LiveScript.isOutdated(running: "?"))
        XCTAssertFalse(LiveScript.isOutdated(running: String(LiveScript.version)))
        XCTAssertFalse(LiveScript.isOutdated(running: nil), "not known yet")
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("bridge/ASMbridge/protocol.py")
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("SCRIPT_VERSION = \"\(LiveScript.version)\""), "same number as the script")
    }
}
