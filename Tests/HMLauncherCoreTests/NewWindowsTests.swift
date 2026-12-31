import XCTest
@testable import HMLauncherCore

final class NewWindowsTests: XCTestCase {
    typealias W = NewWindows.Window
    typealias I = NewWindows.Item
    func close(_ now: [W], _ inserted: [I], before: Set<String> = []) -> [String] {
        NewWindows.toClose(before: before, now: now, inserted: inserted)
    }
    let diva = I(name: "Diva", keepClosed: true)

    func testNewWindowOfTickedPluginCloses() {
        XCTAssertEqual(close([W(id: "1", title: "Diva/1-MIDI")], [diva]), ["1"])
        XCTAssertEqual(close([W(id: "1", title: "Diva")], [diva]), ["1"])
    }

    func testWindowOpenBeforeStaysOpen() {
        XCTAssertEqual(close([W(id: "1", title: "Diva/1-MIDI"), W(id: "2", title: "Diva/1-MIDI")], [diva], before: ["1"]), ["2"])
    }

    func testWindowOpenedByHandMeanwhileStaysOpen() {
        XCTAssertEqual(close([W(id: "1", title: "Serum/2-MIDI")], [diva]), [])
        XCTAssertEqual(close([W(id: "1", title: "Serum/Diva")], [diva]), [], "the track is called Diva, not the plugin")
    }

    func testNoTickReturnsNothing() {
        XCTAssertEqual(close([W(id: "1", title: "Diva/1-MIDI")], [I(name: "Diva", keepClosed: false)]), [])
    }

    func testOnlyTheTickedStepOfAChain() {
        let chain = [I(name: "Pro-Q 3", keepClosed: false), diva]
        XCTAssertEqual(close([W(id: "1", title: "Pro-Q 3/Bass"), W(id: "2", title: "Diva/Bass")], chain), ["2"])
    }

    func testSamePluginTwiceStaysOpenUnlessBothTicked() {
        let open = I(name: "Diva", keepClosed: false)
        XCTAssertEqual(close([W(id: "1", title: "Diva/Bass")], [diva, open]), [])
        XCTAssertEqual(close([W(id: "1", title: "Diva/Bass")], [diva, diva]), ["1"])
    }

    func testExactNameWinsOverLongerOne() {
        let items = [I(name: "Pro-Q", keepClosed: true), I(name: "Pro-Q 3", keepClosed: false)]
        XCTAssertEqual(close([W(id: "1", title: "Pro-Q 3/Bass"), W(id: "2", title: "Pro-Q/Bass")], items), ["2"])
    }

    func testAddedWordsInTheTitleStillMatch() {
        XCTAssertEqual(close([W(id: "1", title: "diva (x64)/Bass")], [diva]), ["1"])
        XCTAssertEqual(close([W(id: "1", title: "Divarium/Bass")], [diva]), [], "another plugin that starts the same")
    }

    func testEmptyTitleOrNameStaysOpen() {
        XCTAssertEqual(close([W(id: "1", title: "")], [diva]), [])
        XCTAssertEqual(close([W(id: "1", title: "Diva")], [I(name: "", keepClosed: true)]), [])
    }

    // MARK: How many may be closed

    /// Windows that come one after the other, as the app sees them. Returns the closed ones.
    func closing(_ inserted: [I], allTracks: Bool = false, _ rounds: [[W]]) -> [String] {
        var rest = NewWindows.Closing(inserted, allTracks: allTracks), done: Set<String> = []
        for now in rounds {
            for w in rest.next(before: done, now: now) { rest.closed(w); done.insert(w.id) }
        }
        return done.sorted()
    }

    func testSamePluginOpenedByHandAfterwardsStaysOpen() {
        let first = W(id: "1", title: "Diva/1-MIDI"), byHand = W(id: "2", title: "Diva/2-MIDI")
        XCTAssertEqual(closing([diva], [[first], [byHand]]), ["1"])
        XCTAssertEqual(closing([diva], [[first, byHand]]), ["1"])
        XCTAssertEqual(closing([diva, diva], [[first], [byHand]]), ["1", "2"])
    }

    func testStepWithoutAWindowDoesNotLetAnotherOneClose() {
        let eq = I(name: "EQ Eight", keepClosed: true)
        XCTAssertEqual(closing([eq, diva], [[W(id: "1", title: "Diva/Bass")], [W(id: "2", title: "Diva/Lead")]]), ["1"])
    }

    func testAllTracksCloseOnePerTrack() {
        let a = W(id: "1", title: "Diva/1-MIDI"), b = W(id: "2", title: "Diva/2-MIDI"), again = W(id: "3", title: "Diva/1-MIDI")
        XCTAssertEqual(closing([diva], allTracks: true, [[a], [b], [again]]), ["1", "2"])
    }

    func testDoneWhenEveryWindowHasCome() {
        var rest = NewWindows.Closing([diva], allTracks: false)
        XCTAssertFalse(rest.isDone)
        rest.closed(W(id: "1", title: "Diva/1-MIDI"))
        XCTAssertTrue(rest.isDone)
    }
}
