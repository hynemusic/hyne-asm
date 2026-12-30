import XCTest
@testable import HMLauncherCore

final class OpenMenuTests: XCTestCase {
    func testStoredOnlyWhenChanged() throws {
        var config = LauncherConfig.makeDefault()
        XCTAssertEqual(config.openMenuSettings.click, .doubleRight)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(config), as: UTF8.self).contains("openMenu"))
        config.openMenuSettings.click = .off
        config.openMenuSettings.keys = [KeyCombo(keyCode: 49, modifiers: [.alt])]
        let back = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(back.openMenu, config.openMenu)
        XCTAssertTrue(back.isOpenMenuShortcut(keyCode: 49, modifiers: [.alt]))
        XCTAssertFalse(back.isOpenMenuShortcut(keyCode: 49, modifiers: [.ctrl]))
        XCTAssertNotNil(back.shortcutOwner(of: KeyCombo(keyCode: 49, modifiers: [.alt])))
        config.openMenuSettings = .default
        XCTAssertNil(config.openMenu)
    }

    func testMatches() {
        XCTAssertTrue(MenuClick.doubleRight.matches(button: 1, modifiers: [.shift]))
        XCTAssertFalse(MenuClick.off.matches(button: 1, modifiers: []))
        XCTAssertTrue(MenuClick.altRight.matches(button: 1, modifiers: [.alt]))
        XCTAssertFalse(MenuClick.altRight.matches(button: 1, modifiers: []))
        XCTAssertTrue(MenuClick.middle.matches(button: 2, modifiers: []))
        XCTAssertFalse(MenuClick.middle.matches(button: 2, modifiers: [.alt, .cmd]), "Live's own ⌥⌘ drag")
        XCTAssertEqual([MenuClick.button4, .button5].map(\.button), [3, 4])
    }

    func testSummary() {
        var s = OpenMenuSettings()
        s.keys = [KeyCombo(keyCode: 96, modifiers: [])]
        XCTAssertEqual(s.summary { _ in "F5" }, MenuClick.doubleRight.label + " / F5")
        s.click = .off
        s.keys = []
        XCTAssertNil(s.summary { _ in "" })
    }
}
