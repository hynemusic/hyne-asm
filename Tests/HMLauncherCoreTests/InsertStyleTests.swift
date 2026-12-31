import XCTest
@testable import HMLauncherCore

final class InsertStyleTests: XCTestCase {
    let fold = InsertStyle(fold: true), closed = InsertStyle(keepClosed: true)
    let console = item("Console 1", uri: "u:c1", path: ["VST3", "Softube"])
    let consoleAU = item("Console 1", uri: "u:c1au", path: ["AUv2", "Softube"])
    let diva = item("Diva", uri: "u:diva", path: ["VST3", "u-he"])
    var all: [PluginItem] { [console, consoleAU, diva] }
    var index: SearchIndex { SearchIndex(items: all, config: .makeDefault()) }
    var key: String { index.usageKey(uri: console.uri, source: console.source) }

    /// Favorites: Diva, folder "Strips" with Console 1.
    func menu() -> (config: LauncherConfig, category: UUID, folder: UUID) {
        var c = LauncherConfig.makeDefault()
        let cat = c.favoritesID
        c.addEntry(diva, to: cat)
        let folder = c.addFolder(named: "Strips", to: cat)
        c.addEntry(console, to: cat, folder: folder)
        return (c, cat, folder)
    }
    func panel(_ c: LauncherConfig) -> PanelState { PanelState(config: c, items: all) }
    func styles(_ c: LauncherConfig, _ row: PanelRow?) -> [InsertStyle] { row.map { c.insertStyles(for: $0, index: index) } ?? [] }
    func type(_ s: inout PanelState, _ text: String) { for ch in text { _ = s.handle(.character(ch)) } }

    func testNoTickMeansNoStyle() {
        let (c, _, folder) = menu()
        XCTAssertEqual(styles(c, panel(c).rows.first), [InsertStyle()])
        XCTAssertEqual(styles(c, panel(c).folderRows(folder).first), [InsertStyle()])
    }

    func testPluginTickAppliesEverywhere() {
        var (c, _, folder) = menu()
        c.setInsertStyle(fold, usageKeys: [key])
        XCTAssertEqual(styles(c, panel(c).folderRows(folder).first), [fold])
        XCTAssertEqual(styles(c, QuickSearch(config: c, items: all, usage: [:]).results("console").first?.row), [fold])
        c.addChain(named: "Mix", steps: [diva, console], to: c.favoritesID)
        XCTAssertEqual(styles(c, panel(c).rows.last), [InsertStyle(), fold])
    }

    func testFormatsShareTick() {
        var c = LauncherConfig.makeDefault()
        c.setInsertStyle(fold, usageKeys: [key])
        XCTAssertEqual(c.insertStyle(usageKey: index.usageKey(uri: consoleAU.uri, source: .plugins)), fold)
    }

    func testFolderTickOnlyFromFolder() {
        var (c, _, folder) = menu()
        c.setInsertStyle(fold, folderOrCategory: folder)
        XCTAssertEqual(styles(c, panel(c).folderRows(folder).first), [fold])
        var open = panel(c)
        open.openFolder(folder)
        XCTAssertEqual(styles(c, open.rows.first), [fold])
        XCTAssertEqual(styles(c, panel(c).rows.first), [InsertStyle()], "Diva is next to the folder, not in it")
    }

    func testFolderTickIgnoredInSearches() {
        var (c, _, folder) = menu()
        c.setInsertStyle(fold, folderOrCategory: folder)
        c.setInsertStyle(closed, folderOrCategory: c.favoritesID)
        var s = panel(c)
        type(&s, "console")
        XCTAssertEqual(styles(c, s.rows.first), [InsertStyle()])
        XCTAssertEqual(styles(c, QuickSearch(config: c, items: all, usage: [:]).results("console").first?.row), [InsertStyle()])
    }

    func testCategoryTickIncludesItsFolders() {
        var (c, cat, folder) = menu()
        c.setInsertStyle(closed, folderOrCategory: cat)
        XCTAssertEqual(styles(c, panel(c).rows.first), [closed])
        XCTAssertEqual(styles(c, panel(c).folderRows(folder).first), [closed])
    }

    func testTicksAddUp() {
        var (c, _, folder) = menu()
        c.setInsertStyle(fold, folderOrCategory: folder)
        c.setInsertStyle(closed, usageKeys: [key])
        XCTAssertEqual(styles(c, panel(c).folderRows(folder).first), [InsertStyle(fold: true, keepClosed: true)])
    }

    func testChainStepTickOnlyThatStep() {
        var c = LauncherConfig.makeDefault()
        let id = c.addChain(named: "Mix", steps: [console, diva], styles: [fold], to: c.favoritesID)
        XCTAssertEqual(styles(c, panel(c).rows.first), [fold, InsertStyle()], "a missing tick is no tick")
        XCTAssertEqual(styles(c, QuickSearch(config: c, items: all, usage: [:]).results("mix").first?.row), [fold, InsertStyle()])
        c.updateChain(id, in: c.favoritesID, name: "Mix", steps: [diva], styles: [])
        XCTAssertEqual(styles(c, panel(c).rows.first), [InsertStyle()])
    }

    func testStoredOnlyWhenSet() throws {
        var (c, _, folder) = menu()
        func json(_ c: LauncherConfig) throws -> String { String(decoding: try JSONEncoder().encode(c), as: UTF8.self) }
        for word in ["insertStyle", "chainStyles"] { XCTAssertFalse(try json(c).contains(word)) }
        c.setInsertStyle(fold, folderOrCategory: folder)
        c.setInsertStyle(closed, usageKeys: [key])
        let back = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.insertStyle(usageKey: key), closed)
        XCTAssertEqual(back.findEntry(folder, in: c.favoritesID)?.insertStyle, fold)
        c.setInsertStyle(InsertStyle(), folderOrCategory: folder)
        c.setInsertStyle(InsertStyle(), usageKeys: [key])
        XCTAssertFalse(try json(c).contains("insertStyle"))
    }

    func testListOfEverythingWithATick() {
        var (c, cat, folder) = menu()
        XCTAssertTrue(c.styledItems(index: index).isEmpty)
        c.setInsertStyle(fold, usageKeys: [key])
        c.setInsertStyle(fold, folderOrCategory: cat)
        c.setInsertStyle(closed, folderOrCategory: folder)
        c.addChain(named: "Mix", steps: [console, diva], styles: [InsertStyle(), closed], to: cat)
        XCTAssertEqual(c.styledItems(index: index).map(\.title), ["Console 1", "Favorites", "Strips", "Mix"])
        XCTAssertEqual(c.styledItems(index: index).map(\.style), [fold, fold, closed, closed])
    }

    func testStyledPluginThatIsGoneStillHasAReadableName() {
        var (c, _, _) = menu()
        c.setInsertStyle(closed, usageKeys: ["plugins|massive x"])
        XCTAssertEqual(c.styledItems(index: index).map(\.title), ["Massive X"])
    }

    func testDamagedTickIsNoTick() throws {
        var (c, _, folder) = menu()
        c.setInsertStyle(fold, folderOrCategory: folder)
        let json = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        let part = try XCTUnwrap(json.range(of: #""insertStyle":\{[^}]*\}"#, options: .regularExpression))
        let back = try JSONDecoder().decode(LauncherConfig.self, from: Data(json.replacingCharacters(in: part, with: #""insertStyle":"yes""#).utf8))
        XCTAssertEqual(back.findEntry(folder, in: c.favoritesID)?.insertStyle, InsertStyle())
    }

    // MARK: The two ticks in the menus

    func testMenuTicksOneOfTheTwoAndKeepsTheOther() {
        var (c, _, folder) = menu()
        let row = c.findEntry(folder, in: c.favoritesID)!
        let targets = StyleTarget.of([row, row.children![0]], index: index)
        c.setInsertStyle(\.fold, true, for: targets)
        c.setInsertStyle(\.keepClosed, true, for: [targets[1]])
        c.setInsertStyle(\.fold, false, for: [targets[1]])
        XCTAssertEqual(c.insertStyle(usageKey: key), closed)
        XCTAssertEqual(c.findEntry(folder, in: c.favoritesID)?.insertStyle, fold)
    }

    func testMenuShowsATickOnlyWhenAllHaveIt() {
        var (c, _, folder) = menu()
        let row = c.findEntry(folder, in: c.favoritesID)!
        let targets = StyleTarget.of([row, row.children![0]], index: index)
        c.setInsertStyle(fold, usageKeys: [key])
        XCTAssertFalse(c.hasInsertStyle(\.fold, targets))
        c.setInsertStyle(fold, folderOrCategory: folder)
        XCTAssertTrue(c.hasInsertStyle(\.fold, targets))
        XCTAssertFalse(c.hasInsertStyle(\.fold, []))
    }

    func testKeepClosedIsOnlyForPluginsAndPlaces() {
        let eq = item("EQ Eight", uri: "u:eq", source: .audioEffects)
        let targets = StyleTarget.of([Entry(item: eq), Entry(item: diva), Entry(separatorNamed: ""), Entry(chainNamed: "C", steps: [diva])],
                                     index: SearchIndex(items: [eq, diva], config: .makeDefault()))
        XCTAssertEqual(targets.map(\.hasWindow), [false, true], "lines and chains have no tick of their own")
        var c = LauncherConfig.makeDefault()
        c.setInsertStyle(\.keepClosed, true, for: targets)
        XCTAssertEqual(c.insertStyles?.count, 1)
        XCTAssertTrue(c.hasInsertStyle(\.keepClosed, targets), "EQ Eight has no window, so it doesn't count")
        XCTAssertTrue(StyleTarget.place(UUID()).hasWindow)
    }

    // MARK: Chain editor

    func testChainDraftKeepsTicksWithTheirSteps() {
        var d = ChainDraft(steps: [console, diva], styles: [fold])
        d.move(0, by: 1)
        XCTAssertEqual(d.steps.map(\.name), ["Diva", "Console 1"])
        XCTAssertEqual(d.styles, [InsertStyle(), fold])
        d.append(diva)
        XCTAssertEqual(d.styles, [InsertStyle(), fold, InsertStyle()])
        d.remove(1)
        XCTAssertEqual(d.styles, [InsertStyle(), InsertStyle()])
        d.move(0, by: -1)
        XCTAssertEqual(d.steps.count, 2)
    }
}
