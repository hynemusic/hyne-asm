import XCTest
@testable import HMLauncherCore

final class UpdatesTests: XCTestCase {
    func release(_ tag: String, _ file: String, digest: String? = "sha256:" + String(repeating: "a", count: 64), draft: Bool = false, pre: Bool = false,
                 body: String = "", host: String = "https://github.com/hynemusic/hyne-asm/releases/download") -> [String: Any] {
        ["tag_name": tag, "draft": draft, "prerelease": pre, "body": body, "html_url": "https://github.com/hynemusic/hyne-asm/releases/tag/\(tag)",
         "assets": [["name": file, "size": 10, "digest": digest as Any? ?? NSNull(), "browser_download_url": "\(host)/\(tag)/\(file)"],
                    ["name": file + ".sha256", "size": 1, "digest": NSNull(), "browser_download_url": "\(host)/\(tag)/\(file).sha256"]]]
    }
    func newest(_ list: [[String: Any]], _ platform: Updates.Platform = .mac, current: String = "1.4.0") throws -> AppUpdate? {
        try Updates.newest(in: JSONSerialization.data(withJSONObject: list), for: platform, current: current)
    }

    func testPicksTheNewestForThePlatform() throws {
        let list = [release("win-v1.6.0", "HYNE-ASM-Windows-Setup-1.6.0.exe"), release("v1.4.1", "HYNE-ASM-1.4.1.dmg"), release("v1.10.0", "HYNE-ASM-1.10.0.dmg"), release("v1.5.0", "HYNE-ASM-1.5.0.dmg")]
        XCTAssertEqual(try newest(list)?.version, "1.10.0")
        XCTAssertEqual(try newest(list)?.sha256, String(repeating: "a", count: 64))
        XCTAssertEqual(try newest(list, .windows)?.version, "1.6.0")
    }

    func testNothingNew() throws {
        XCTAssertNil(try newest([release("v1.4.0", "HYNE-ASM-1.4.0.dmg"), release("v1.3.9", "HYNE-ASM-1.3.9.dmg")]))
        XCTAssertNil(try newest([]))
        XCTAssertThrowsError(try Updates.newest(in: Data("{\"message\":\"rate limit\"}".utf8), for: .mac, current: "1.4.0"))
    }

    func testSkipsWhatCantBeTrusted() throws {
        XCTAssertNil(try newest([release("v1.5.0", "HYNE-ASM-1.5.0.dmg", digest: nil)]), "no checksum")
        XCTAssertNil(try newest([release("v1.5.0", "HYNE-ASM-1.5.0.dmg", digest: "sha256:12")]), "damaged checksum")
        XCTAssertNil(try newest([release("v1.5.0", "HYNE-ASM-1.5.0.dmg", draft: true), release("v1.5.0", "HYNE-ASM-1.5.0.dmg", pre: true)]))
        XCTAssertNil(try newest([release("v1.5.0", "HYNE-ASM-1.5.0.dmg", host: "https://example.com")]), "other address")
        XCTAssertNil(try newest([release("v1.5.0", "HYNE-ASM-1.4.9.dmg")]), "file of another version")
        XCTAssertNil(try newest([release("v1.5", "HYNE-ASM-1.5.dmg"), release("test", "HYNE-ASM-9.0.0.dmg")]))
    }

    func testNotes() throws {
        let body = "## What's new\r\n- Track templates\r\n* Share a menu\r\n\r\n## Download\r\nOpen the file"
        XCTAssertEqual(try newest([release("v1.5.0", "HYNE-ASM-1.5.0.dmg", body: body)])?.notes, ["Track templates", "Share a menu"])
        XCTAssertEqual(try newest([release("v1.5.0", "HYNE-ASM-1.5.0.dmg", body: "**Download:** x")])?.notes, [])
    }

    func testCompare() {
        XCTAssertTrue(Updates.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertFalse(Updates.isNewer("1.4.0", than: "1.4.0"))
        XCTAssertFalse(Updates.isNewer("1.4", than: "1.3.0"))
        XCTAssertFalse(Updates.isNewer("1.5.0", than: "dev"), "a build without a version never updates itself")
    }

    func testChecksum() {
        XCTAssertEqual(Updates.sha256(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testSwitchIsOnAndLeftOutOfTheFile() throws {
        var c = LauncherConfig.makeDefault()
        XCTAssertTrue(c.checksForUpdates)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(c), as: UTF8.self).contains("updateCheck"))
        c.checksForUpdates = false
        XCTAssertFalse(try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(c)).checksForUpdates)
    }
}
