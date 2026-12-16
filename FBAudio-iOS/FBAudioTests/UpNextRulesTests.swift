import XCTest
@testable import FBAudio

/// The Up next sheet: what plays next, the countdown wording and when the support box shows.
/// Parity with Android UpNextRulesTest.
final class UpNextRulesTests: XCTestCase {

    private func talk(_ catNum: String) -> SearchResult {
        SearchResult(catNum: catNum, title: "Talk \(catNum)", speaker: "Speaker", path: "/audio/details?num=\(catNum)")
    }

    private func series(_ catNum: String) -> SearchResult {
        SearchResult(catNum: catNum, title: "Series \(catNum)", speaker: "Speaker", path: "/series/details?num=\(catNum)")
    }

    private func catNums(_ items: [SearchResult]) -> [String] { items.map { $0.catNum } }

    func testATalkInASeriesIsFollowedByTheNextTalkOfTheSeries() throws {
        let pick = try XCTUnwrap(UpNextRules.pick(current: "B", series: [talk("A"), talk("B"), talk("C")],
                                                  related: [talk("R1"), talk("R2"), talk("R3")]))
        XCTAssertEqual(pick.next.catNum, "C")
        XCTAssertEqual(catNums(pick.more), ["R1", "R2"])
    }

    func testTheLastTalkOfASeriesAndASingleTalkAreFollowedByARelatedTalk() throws {
        let last = try XCTUnwrap(UpNextRules.pick(current: "C", series: [talk("A"), talk("B"), talk("C")],
                                                  related: [talk("R1"), talk("R2"), talk("R3")]))
        XCTAssertEqual(last.next.catNum, "R1")
        XCTAssertEqual(catNums(last.more), ["R2", "R3"])
        let single = try XCTUnwrap(UpNextRules.pick(current: "X", series: [], related: [talk("R1")]))
        XCTAssertEqual(single.next.catNum, "R1")
        XCTAssertTrue(single.more.isEmpty)
    }

    func testTheFinishedTalkRepeatsAndNonTalksAreNeverOffered() throws {
        let pick = try XCTUnwrap(UpNextRules.pick(current: "X", series: [],
                                                  related: [talk("X"), series("S1"), talk("R1"), talk("R1"), talk("R2")]))
        XCTAssertEqual(pick.next.catNum, "R1")
        XCTAssertEqual(catNums(pick.more), ["R2"])
        // The next talk of the series is not repeated under "More related talks".
        let inSeries = try XCTUnwrap(UpNextRules.pick(current: "A", series: [talk("A"), talk("B")],
                                                      related: [talk("B"), talk("R1")]))
        XCTAssertEqual(inSeries.next.catNum, "B")
        XCTAssertEqual(catNums(inSeries.more), ["R1"])
    }

    func testNothingToOffer() {
        XCTAssertNil(UpNextRules.pick(current: "X", series: [], related: []))
        XCTAssertNil(UpNextRules.pick(current: "X", series: [talk("X")], related: [talk("X")]))
    }

    func testCountdownWording() {
        XCTAssertEqual(UpNextRules.countdownLabel(10), "Starting in 10 seconds")
        XCTAssertEqual(UpNextRules.countdownLabel(1), "Starting in 1 second")
        XCTAssertEqual(UpNextRules.countdownLabel(0), "Starting in 0 seconds")
        XCTAssertNil(UpNextRules.countdownLabel(nil))
    }

    func testTheSupportBoxShowsOnEveryThirdFinishedTalkAndNotSoonAfterSupportWasTapped() {
        let day: Int64 = 24 * 60 * 60 * 1000
        let now = 100 * day
        XCTAssertFalse(UpNextRules.showSupport(finishedCount: 0, lastSupportTapMs: 0, nowMs: now))
        XCTAssertFalse(UpNextRules.showSupport(finishedCount: 1, lastSupportTapMs: 0, nowMs: now))
        XCTAssertFalse(UpNextRules.showSupport(finishedCount: 2, lastSupportTapMs: 0, nowMs: now))
        XCTAssertTrue(UpNextRules.showSupport(finishedCount: 3, lastSupportTapMs: 0, nowMs: now))
        XCTAssertFalse(UpNextRules.showSupport(finishedCount: 4, lastSupportTapMs: 0, nowMs: now))
        XCTAssertTrue(UpNextRules.showSupport(finishedCount: 6, lastSupportTapMs: 0, nowMs: now))
        XCTAssertFalse(UpNextRules.showSupport(finishedCount: 3, lastSupportTapMs: now - 2 * day, nowMs: now))
        XCTAssertTrue(UpNextRules.showSupport(finishedCount: 3, lastSupportTapMs: now - 3 * day, nowMs: now))
    }
}
