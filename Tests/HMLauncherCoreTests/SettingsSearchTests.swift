import XCTest
@testable import HMLauncherCore

final class SettingsSearchTests: XCTestCase {
    private var language: Language!
    override func setUp() { language = Loc.language; Loc.language = .en }
    override func tearDown() { Loc.language = language }

    func first(_ query: String) -> SettingID? { SettingsSearch.results(query).first?.id }

    func testPagesInOrderWithGroups() {
        XCTAssertEqual(SettingsPage.allCases.map(\.title), ["Library", "Profiles", "Appearance", "Open & Shortcuts", "Insert & Windows", "Search & Projects", "Stats", "Connection"])
        XCTAssertEqual(SettingsGroup.allCases.map(\.title), ["Your Menu", "In Live", "App"])
        XCTAssertEqual(SettingsGroup.allCases.flatMap(\.pages), SettingsPage.allCases)
        XCTAssertEqual(SettingsGroup.allCases.map(\.pages.count), [3, 3, 2])
    }

    func testStreamFindsStreamDeck() {
        XCTAssertEqual(Set(SettingsSearch.results("stream").map(\.id)), [.streamDeck, .streamDeckLinks])
    }

    func testCollapseFindsInsertFolded() {
        XCTAssertEqual(first("collapse"), .insertFolded)
        XCTAssertNotNil(SettingsSearch.results("collapse").first?.rightClickHint)
    }

    func testSkinFindsTheme() { XCTAssertEqual(first("skin"), .theme) }

    func testGermanWordsWorkInEnglish() {
        XCTAssertEqual(first("projektordner"), .projectFolders)
        XCTAssertEqual(first("sprache"), .language)
        Loc.language = .de
        XCTAssertEqual(first("project folders"), .projectFolders)
        XCTAssertEqual(SettingsSearch.results("projektordner").first?.title, "Projektordner")
    }

    func testSmallTypo() { XCTAssertEqual(first("abreviations"), .abbreviations) }

    func testNoMatch() {
        XCTAssertTrue(SettingsSearch.results("qqxz").isEmpty)
        XCTAssertTrue(SettingsSearch.results("  ").isEmpty)
    }

    func testEverySettingHasAnEntryAndFindsItself() {
        XCTAssertEqual(SettingsSearch.table.map(\.id), SettingID.allCases)
        for info in SettingsSearch.all {
            for name in [info.en, info.de] {
                XCTAssertTrue(SettingsSearch.results(name).prefix(3).contains { $0.id == info.id }, "\(name) finds \(SettingsSearch.results(name).map(\.id))")
            }
        }
    }

    /// The jump needs the marker on the page itself.
    func testEverySettingIsMarkedInTheApp() throws {
        let folder = Self.root.appendingPathComponent("Sources/HMLauncherApp")
        let code = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        let missing = SettingsSearch.all.filter { $0.rightClickHint == nil && !code.contains("setting: .\($0.id.rawValue)") && !code.contains(".setting(.\($0.id.rawValue))") }
        XCTAssertEqual(missing.map(\.id.rawValue), [])
    }

    func testRestoringPluginWindowKeysKeepsQuickSearch() {
        var c = LauncherConfig.makeDefault()
        let own = [KeyCombo(keyCode: 35, modifiers: [.ctrl])]
        c.shortcuts.quickSearch = own; c.shortcuts.nextProfile = own; c.shortcuts.closeAll = own; c.shortcuts.closeFocused = own[0]
        c.pluginWindowSettings.xyClick = false
        c.pluginWindowSettings.openAll = own
        c.resetPluginWindowKeys()
        XCTAssertEqual(c.shortcuts.quickSearch, own)
        XCTAssertEqual(c.shortcuts.nextProfile, own)
        XCTAssertFalse(c.pluginWindowSettings.xyClick)
        XCTAssertEqual(c.shortcuts.closeAll, ShortcutSettings.default.closeAll)
        XCTAssertEqual(c.shortcuts.closeFocused, ShortcutSettings.default.closeFocused)
        XCTAssertEqual(c.pluginWindowSettings.openAll, PluginWindowSettings().openAll)
    }

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}
