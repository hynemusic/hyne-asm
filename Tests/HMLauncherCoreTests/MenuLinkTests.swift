import XCTest
@testable import HMLauncherCore

final class MenuLinkTests: XCTestCase {
    let serum = item("Serum 2", uri: "u:serum", path: ["VST3", "Xfer Records"])
    let bus = PluginItem(uri: "u:bus", name: "Bus", source: .userLibrary, path: ["Presets", "Private Client"], format: "adg")

    func menu() -> [HMLauncherCore.Category] {
        var fav = Category(name: "Favorites", isFavorites: true, entries: [Entry(item: serum, iconID: "synth")])
        fav.entries[0].displayName = "Serüm"
        fav.entries[0].colorID = "red"
        var folder = Entry(folderNamed: "Mix")
        folder.children = [Entry(item: bus, iconID: "user:abc")]
        folder.children![0].colorID = "c7"
        var track = Entry(chainNamed: "Vocal", steps: [serum])
        track.track = TrackTemplate(kind: .audio, color: 3, sends: [TrackSend(name: "Reverb", level: 0.5)])
        var fx = Category(name: "FX", entries: [folder, Entry(separatorNamed: "Tools"), track, Entry(action: LiveAction(kind: .setTempo, value: 128))])
        fx.trackTypes = [.audio]
        return [fav, fx]
    }

    func testRoundTrip() throws {
        let link = MenuLink.url(name: "Jo", categories: menu())
        XCTAssertTrue(link.absoluteString.hasPrefix("https://hynemusic.github.io/hyne-asm/menu/#"))
        let back = try MenuLink.read(link.absoluteString)
        XCTAssertEqual(back.name, "Jo")
        XCTAssertEqual(back.categories.map(\.name), ["Favorites", "FX"])
        let fav = back.categories[0], fx = back.categories[1]
        XCTAssertTrue(fav.isFavorites)
        XCTAssertEqual(fav.entries[0].title, "Serüm")
        XCTAssertEqual([fav.entries[0].iconID, fav.entries[0].colorID], ["synth", "red"])
        XCTAssertEqual(fav.entries[0].path, ["VST3", "Xfer Records"])
        XCTAssertEqual(fx.trackTypes, [.audio])
        XCTAssertEqual(fx.entries.map(\.title), ["Mix", "Tools", "Vocal", "Tempo 128"])
        XCTAssertTrue(fx.entries[1].isSeparator)
        XCTAssertEqual(fx.entries[2].chain?.map(\.name), ["Serum 2"])
        XCTAssertEqual(fx.entries[2].track, menu()[1].entries[2].track)
        XCTAssertEqual(fx.entries[3].action, LiveAction(kind: .setTempo, value: 128))
    }

    /// Folder names on the sender's computer, own icons and own colours stay private or mean nothing elsewhere.
    func testLeavesOutWhatIsPrivate() throws {
        let link = MenuLink.url(name: "", categories: menu())
        let child = try XCTUnwrap(MenuLink.read(link.absoluteString).categories[1].entries[0].children?.first)
        XCTAssertEqual(child.path, [])
        XCTAssertEqual(child.uri, "")
        XCTAssertNotEqual(child.iconID, "user:abc")
        XCTAssertNil(child.colorID)
    }

    func testReadsEveryFormOfTheLink() throws {
        let data = MenuLink.url(name: "Jo", categories: menu()).fragment!
        for text in ["hyneasm://menu?d=\(data)", "  <https://hynemusic.github.io/hyne-asm/menu/#\(data)>\n", data] {
            XCTAssertEqual(try MenuLink.read(text).name, "Jo", text.prefix(30).description)
        }
    }

    func testRefusesOtherTexts() {
        let data = MenuLink.url(name: "Jo", categories: menu()).fragment!
        for text in ["", "https://example.com", "hello", String(data.dropLast(data.count / 2)), String(repeating: "A", count: MenuLink.maxRead + 1)] {
            XCTAssertThrowsError(try MenuLink.read(text)) { XCTAssertTrue($0 is MenuLink.NotAMenuLink) }
        }
    }

    func testMissingPluginsAndResolving() throws {
        let shared = try MenuLink.read(MenuLink.url(name: "Jo", categories: menu()).absoluteString)
        XCTAssertEqual(shared.missing(in: EntryResolver.Index([serum])), ["Bus"])
        let here = shared.resolved(in: EntryResolver.Index([serum, bus]))
        XCTAssertEqual(here[0].entries[0].uri, "u:serum")
        XCTAssertEqual(here[1].entries[0].children?.first?.uri, "u:bus")
        XCTAssertEqual(here[1].entries[2].chain?.first?.uri, "u:serum")
    }

    func testAddKeepsTheOwnMenu() throws {
        var c = LauncherConfig.makeDefault()
        c.categories[1].name = "FX"
        let shared = try MenuLink.read(MenuLink.url(name: "Jo", categories: menu()).absoluteString)
        c.add(shared, in: EntryResolver.Index([serum]))
        XCTAssertEqual(c.categories.map(\.name), ["Favorites", "FX", "Effects", "Favorites (Jo)", "FX 2"])
        XCTAssertEqual(c.categories.filter(\.isFavorites).count, 1)
        XCTAssertNil(c.categories[4].trackTypes, "it must not change which category opens by itself")
        c.add(shared, in: EntryResolver.Index([serum]))
        XCTAssertEqual(Set(c.categories.flatMap(\.entries).map(\.id)).count, c.categories.flatMap(\.entries).count, "fresh ids")
    }

    func testReplace() throws {
        var c = LauncherConfig.makeDefault()
        c.replaceMenu(with: try MenuLink.read(MenuLink.url(name: "Jo", categories: menu()).absoluteString), in: EntryResolver.Index([serum]))
        XCTAssertEqual(c.categories.map(\.name), ["Favorites", "FX"])
        XCTAssertEqual(c.categories[1].trackTypes, [.audio])
    }

    func testCommandOpensTheMenuButNotOverHTTP() throws {
        let data = MenuLink.url(name: "Jo", categories: menu()).fragment!
        XCTAssertEqual(RemoteCommand(url: URL(string: "hyneasm://menu?d=\(data)")!), .sharedMenu(data))
        XCTAssertNil(RemoteCommand(url: URL(string: "http://127.0.0.1:47821/menu?d=\(data)")!))
        XCTAssertNil(RemoteCommand(url: URL(string: "hyneasm://menu")!))
    }
}
