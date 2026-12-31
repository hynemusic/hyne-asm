import XCTest
@testable import HMLauncherCore

final class ProjectsTests: XCTestCase {
    var root: URL!
    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("hyne-projects-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func folder(_ path: String) throws -> String {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }
    /// An empty set file, changed `age` days ago.
    func file(_ path: String, age: Double = 0) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age * 86400)], ofItemAtPath: url.path)
    }
    func names(_ query: String, backups: Bool = false) -> [String] {
        ProjectIndex(Projects.scan([root.path]).sets).search(query, showBackups: backups).map(\.name)
    }

    // MARK: Adding folders

    func testSameFolderTwiceAlsoSpelledDifferently() throws {
        let sets = try folder("Sets")
        XCTAssertEqual(Projects.check(sets, in: []), .new)
        XCTAssertEqual(Projects.check(sets, in: [sets]), .alreadyIn(sets))
        XCTAssertEqual(Projects.check(sets + "/", in: [sets]), .alreadyIn(sets))
        XCTAssertEqual(Projects.check(sets + "/../Sets", in: [sets]), .alreadyIn(sets))
        let other = root.path + "/sets"
        if FileManager.default.fileExists(atPath: other) { XCTAssertEqual(Projects.check(other, in: [sets]), .alreadyIn(sets)) }
    }

    func testSameFolderThroughLink() throws {
        let sets = try folder("Sets"), link = root.path + "/Link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: sets)
        XCTAssertEqual(Projects.check(link, in: [sets]), .alreadyIn(sets))
        XCTAssertEqual(Projects.check(sets, in: [link]), .alreadyIn(link))
    }

    func testFolderInsideAndAroundExisting() throws {
        let a = try folder("Sets/A"), b = try folder("Sets/B"), sets = root.path + "/Sets"
        XCTAssertEqual(Projects.check(a, in: [sets]), .alreadyIn(sets))
        XCTAssertEqual(Projects.check(sets, in: [a, b]), .contains([a, b]))
        XCTAssertEqual(Projects.check("/", in: [a]), .contains([a]))
    }

    func testSimilarNameIsNotInside() throws {
        let sets = try folder("Sets"), other = try folder("Sets 2")
        XCTAssertEqual(Projects.check(other, in: [sets]), .new)
        XCTAssertEqual(Projects.check(sets, in: [other]), .new)
    }

    // MARK: Reading them

    func testFindsSetsInSubfoldersOnly() throws {
        try file("Demos/Summer Project/Summer.als")
        try file("Demos/Summer Project/Samples/kick.wav")
        try file("Demos/.hidden/Old.als")
        try file("Demos/Summer Project/._Summer.als")
        XCTAssertEqual(names(""), ["Summer"])
        let set = Projects.scan([root.path]).sets[0]
        XCTAssertEqual(set.project, "Summer Project")
        XCTAssertTrue(set.path.hasSuffix("Demos/Summer Project/Summer.als"))
    }

    func testProjectIsTheFolderLiveMade() throws {
        try file("Summer Project/Versions/Summer 2.als")
        try file("Loose/Idea.als")
        try file("Summer Project/Backup/Summer [2026-01-01 120000].als")
        let sets = Projects.scan([root.path]).sets.sorted { $0.name < $1.name }
        XCTAssertEqual(sets.map(\.project), ["Loose", "Summer Project", "Summer Project"])
    }

    func testFileListedOnce() throws {
        try file("Sets/A/Song.als")
        XCTAssertEqual(Projects.scan([root.path, root.path + "/Sets", root.path]).sets.count, 1)
    }

    func testSameNameInTwoPlacesListedTwice() throws {
        try file("A/Song.als"); try file("B/Song.als"); try file("B/Other.als")
        let index = ProjectIndex(Projects.scan([root.path]).sets)
        let found = index.search("song", showBackups: false)
        XCTAssertEqual(found.count, 2)
        XCTAssertTrue(found.allSatisfy(index.needsPath))
        XCTAssertFalse(index.needsPath(index.search("other", showBackups: false)[0]))
    }

    func testBackupHiddenAndShown() throws {
        try file("Song Project/Song.als"); try file("Song Project/Backup/Song [2026].als", age: 1)
        XCTAssertEqual(names("song"), ["Song"])
        XCTAssertEqual(names("song", backups: true), ["Song", "Song [2026]"])
    }

    func testFolderCalledBackupItselfIsNotHidden() throws {
        try file("Backup/Song.als")
        XCTAssertEqual(ProjectIndex(Projects.scan([root.path + "/Backup"]).sets).search("", showBackups: false).map(\.name), ["Song"])
    }

    func testNewestFirstWithoutText() throws {
        try file("Old.als", age: 9); try file("New.als", age: 1); try file("Mid.als", age: 4)
        XCTAssertEqual(names(""), ["New", "Mid", "Old"])
    }

    func testNameBeforeProjectThenNewest() throws {
        try file("Summer Project/Idea.als"); try file("X/Summer Nights.als", age: 5); try file("Y/Summer Demo.als", age: 2)
        XCTAssertEqual(names("summer"), ["Summer Demo", "Summer Nights", "Idea"])
        XCTAssertEqual(names("summer idea"), ["Idea"])
        XCTAssertEqual(names("winter"), [])
    }

    func testMissingDriveIsReported() throws {
        try file("Sets/Song.als")
        let result = Projects.scan([root.path + "/Sets", "/Volumes/not-there/Sets"])
        XCTAssertEqual(result.unreachable, ["/Volumes/not-there/Sets"])
        XCTAssertEqual(result.sets.map(\.name), ["Song"])
        XCTAssertEqual(Projects.check("/Volumes/not-there/Sets/A", in: ["/Volumes/not-there/Sets"]), .alreadyIn("/Volumes/not-there/Sets"))
    }

    func testSearchIsFastWithManySets() {
        let sets = (0..<20_000).map { LiveSet(path: "/s/\($0).als", name: "Song number \($0)", project: "Album \($0 % 300) Project", changed: Date(timeIntervalSince1970: Double($0)), isBackup: false) }
        let index = ProjectIndex(sets)
        let start = Date()
        for q in ["s", "so", "song 199", "album", "zzz"] { XCTAssertTrue(index.search(q, showBackups: false).count <= 30) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1, "five searches; a release build is far faster")
    }

    // MARK: Settings

    func testDefaultsLeftOutOfFile() throws {
        var c = LauncherConfig.makeDefault()
        XCTAssertEqual(c.projectSettings.trigger, "  ")
        c.projectSettings = ProjectSettings()
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(c), as: UTF8.self).contains("projects"))
        c.projectSettings.folders = ["/a"]
        c.projectSettings.trigger = ""
        let back = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.projectSettings, c.projectSettings)
        XCTAssertEqual(try JSONDecoder().decode(ProjectSettings.self, from: Data(#"{"folders":["/a"]}"#.utf8)).trigger, "  ")
    }

    func testTriggerLabelAndWarning() {
        func s(_ t: String) -> ProjectSettings { var p = ProjectSettings(); p.trigger = t; return p }
        XCTAssertEqual(s("  ").triggerLabel, "␣␣")
        XCTAssertEqual(s("p ").triggerLabel, "p␣")
        XCTAssertEqual(["  ", "/", "p ", ""].map { s($0).triggerHidesPlugins }, [false, false, false, false])
        XCTAssertEqual(["p", "p1", "ö"].map { s($0).triggerHidesPlugins }, [true, true, true])
    }

    func testShortcutHasAnOwner() {
        var c = LauncherConfig.makeDefault()
        let combo = KeyCombo(keyCode: 35, modifiers: [.ctrl])
        XCTAssertFalse(c.isSearchProjectsShortcut(keyCode: 35, modifiers: [.ctrl]))
        c.projectSettings.keys = [combo]
        XCTAssertTrue(c.isSearchProjectsShortcut(keyCode: 35, modifiers: [.ctrl]))
        XCTAssertEqual(c.shortcutOwner(of: combo), Loc.t("Projekte durchsuchen", "Search projects"))
    }

    // MARK: Switching in the quick search

    func state(trigger: String = "  ", mode: QuickSearchMode = .plugins, folders: [String] = ["/s"]) -> QuickSearchState {
        var settings = ProjectSettings()
        settings.trigger = trigger; settings.folders = folders
        let sets = ["Summer", "Winter"].enumerated().map { LiveSet(path: "/s/\($1).als", name: $1, project: "P", changed: Date(timeIntervalSince1970: Double(-$0)), isBackup: false) }
        return QuickSearchState(search: QuickSearch(config: .makeDefault(), items: [item("FabFilter")], usage: [:]),
                                projects: ProjectIndex(sets), settings: settings, mode: mode)
    }
    func type(_ s: inout QuickSearchState, _ text: String) { for ch in text { _ = s.handle(.character(ch)) } }

    func testTwoSpacesSwitchInEmptyField() {
        var s = state()
        type(&s, " ")
        XCTAssertEqual(s.mode, .plugins)
        type(&s, " ")
        XCTAssertEqual(s.mode, .projects)
        XCTAssertEqual(s.query, "")
        XCTAssertEqual(s.setResults.map(\.name), ["Summer", "Winter"])
        type(&s, "win")
        XCTAssertEqual(s.setResults.map(\.name), ["Winter"])
    }

    func testFabWithTwoSpacesStaysWithPlugins() {
        var s = state()
        type(&s, "fab  ")
        XCTAssertEqual(s.mode, .plugins)
        XCTAssertEqual(s.query, "fab  ")
        for _ in 0..<3 { _ = s.handle(.left) }
        type(&s, "  ")
        XCTAssertEqual(s.mode, .plugins, "in front of other text neither")
    }

    func testDeletingDownToTheTriggerDoesNotSwitch() {
        var s = state()
        type(&s, " x")
        _ = s.handle(.left)
        type(&s, " ")
        XCTAssertEqual(s.query, "  x")
        _ = s.handle(.deleteForward)
        XCTAssertEqual(s.query, "  ")
        XCTAssertEqual(s.mode, .plugins)
    }

    func testOwnTrigger() {
        var slash = state(trigger: "/")
        type(&slash, "/")
        XCTAssertEqual(slash.mode, .projects)
        var p = state(trigger: "p ")
        type(&p, "p")
        XCTAssertEqual(p.mode, .plugins)
        type(&p, " ")
        XCTAssertEqual(p.mode, .projects)
        var digit = state(trigger: "1")
        _ = digit.handle(.digit(1))
        XCTAssertEqual(digit.mode, .projects)
    }

    func testEmptyTriggerNeverSwitchesAndHasNoHint() {
        var s = state(trigger: "")
        XCTAssertNil(s.hint)
        type(&s, "  ")
        XCTAssertEqual(s.mode, .plugins)
    }

    func testHintOnlyInTheEmptyPluginField() {
        var s = state()
        XCTAssertEqual(s.hint, "␣␣")
        type(&s, "a")
        XCTAssertNil(s.hint)
        XCTAssertNil(state(mode: .projects).hint)
    }

    func testBackspaceInEmptyProjectFieldGoesBack() {
        var s = state(mode: .projects)
        type(&s, "w")
        _ = s.handle(.backspace)
        XCTAssertEqual(s.mode, .projects, "deletes the letter first")
        _ = s.handle(.backspace)
        XCTAssertEqual(s.mode, .plugins)
        type(&s, "fab")
        XCTAssertEqual(s.results.first?.row.title, "FabFilter")
    }

    func testReturnOpensHighlightedSet() {
        var s = state(mode: .projects)
        _ = s.handle(.down)
        guard case .openSet(let set) = s.handle(.returnKey) else { return XCTFail() }
        XCTAssertEqual(set.name, "Winter")
        type(&s, "zzz")
        XCTAssertEqual(s.handle(.returnKey), .none)
    }

    func testTwoSpacesInTheProjectSearchAreJustText() {
        var s = state(mode: .projects)
        type(&s, "  ")
        XCTAssertEqual(s.mode, .projects)
        XCTAssertEqual(s.query, "  ")
    }

    func testNoFolderOffersToChooseOne() {
        var s = state(mode: .projects, folders: [])
        XCTAssertTrue(s.needsProjectFolder)
        XCTAssertEqual(s.setResults, [])
        XCTAssertEqual(s.handle(.returnKey), .chooseProjectFolder)
    }

    func testNewListKeepsTypedText() {
        var s = state(mode: .projects)
        type(&s, "aut")
        s.update(projects: ProjectIndex([LiveSet(path: "/s/Autumn.als", name: "Autumn", project: "P", changed: Date(), isBackup: false)]))
        XCTAssertEqual(s.query, "aut")
        XCTAssertEqual(s.setResults.map(\.name), ["Autumn"])
    }
}
