import XCTest
@testable import FBAudio

/// The rules behind FBA's anonymous usage counts. Mirrors Android `UsageRulesTest`.
final class UsageRulesTests: XCTestCase {
    private let plusTwo = TimeZone(secondsFromGMT: 2 * 3600)!
    /// 2026-12-01 00:30:15 at +02:00, which is still 30 November in UTC.
    private var now: Date { UsageRules.date(fromTimestamp: "2026-12-01T00:30:15+02:00")! }

    func testMonthAndTimestampUseThePhonesOwnCalendar() {
        XCTAssertEqual(UsageRules.monthKey(now, timeZone: plusTwo), "2026-12")
        XCTAssertEqual(UsageRules.monthKey(now, timeZone: TimeZone(secondsFromGMT: 0)!), "2026-11")
        XCTAssertEqual(UsageRules.timestamp(now, timeZone: plusTwo), "2026-12-01T00:30:15+02:00")
        let lateJanuary = UsageRules.date(fromTimestamp: "2027-01-31T23:59:59-08:00")!
        XCTAssertEqual(UsageRules.monthKey(lateJanuary, timeZone: TimeZone(secondsFromGMT: -8 * 3600)!), "2027-01")
    }

    func testFirstLaunchSendsInstallWithActiveMonth() {
        XCTAssertEqual(UsageRules.launchKinds(installSent: false, lastMonthSent: nil, thisMonth: "2026-12"), ["install", "activeMonth"])
        XCTAssertEqual(UsageRules.launchKinds(installSent: false, lastMonthSent: "2026-12", thisMonth: "2026-12"), ["install", "activeMonth"])
    }

    func testActiveMonthIsSentOncePerCalendarMonth() {
        XCTAssertEqual(UsageRules.launchKinds(installSent: true, lastMonthSent: "2026-12", thisMonth: "2026-12"), [])
        XCTAssertEqual(UsageRules.launchKinds(installSent: true, lastMonthSent: "2026-12", thisMonth: "2027-01"), ["activeMonth"])
        XCTAssertEqual(UsageRules.launchKinds(installSent: true, lastMonthSent: nil, thisMonth: "2026-12"), ["activeMonth"])
    }

    func testAPlayCountsOnceAfterThirtySecondsOfListening() {
        var c = PlayCounter()
        XCTAssertFalse(c.listened(catNum: "LOC1", elapsed: 5, alreadyCounted: false))
        XCTAssertFalse(c.listened(catNum: "LOC1", elapsed: 20, alreadyCounted: false))
        XCTAssertTrue(c.listened(catNum: "LOC1", elapsed: 5, alreadyCounted: false), "reaches 30 s")
        XCTAssertFalse(c.listened(catNum: "LOC1", elapsed: 5, alreadyCounted: false), "not again while it keeps playing")
    }

    func testPausingCarriesOnButAnotherTalkStartsAgain() {
        var c = PlayCounter()
        _ = c.listened(catNum: "LOC1", elapsed: 25, alreadyCounted: false)
        XCTAssertFalse(c.listened(catNum: "LOC1", elapsed: 0, alreadyCounted: false))
        XCTAssertFalse(c.listened(catNum: "LOC2", elapsed: 10, alreadyCounted: false), "another talk starts from nothing")
        XCTAssertFalse(c.listened(catNum: "LOC1", elapsed: 10, alreadyCounted: false), "going back also starts from nothing")
        XCTAssertTrue(c.listened(catNum: "LOC1", elapsed: 20, alreadyCounted: false))
    }

    func testATalkAlreadyCountedIsNotCountedAgainUntilFinished() {
        var c = PlayCounter()
        XCTAssertFalse(c.listened(catNum: "LOC1", elapsed: 60, alreadyCounted: true), "resumed another day")
        c.finished(catNum: "LOC1")
        XCTAssertTrue(c.listened(catNum: "LOC1", elapsed: 30, alreadyCounted: false), "listening again after finishing is a new play")
    }

    func testQueueDropsEventsTheServerWouldIgnoreAndStaysBounded() {
        func event(_ id: String, _ at: String) -> QueuedUsage { QueuedUsage(id: id, kind: "play", at: at, catNum: "LOC1") }
        let kept = UsageRules.prune([
            event("old", "2026-09-30T10:00:00+02:00"), event("edge", "2026-10-02T00:30:16+02:00"),
            event("bad", "yesterday"), event("new", "2026-11-30T10:00:00+02:00"),
        ], now: now)
        XCTAssertEqual(kept.map(\.id), ["edge", "new"])
        let many = (1...600).map { event("e\($0)", "2026-11-30T10:00:00+02:00") }
        let bounded = UsageRules.prune(many, now: now)
        XCTAssertEqual(bounded.count, UsageRules.maxQueue)
        XCTAssertEqual(bounded.last?.id, "e600", "keeps the newest")
    }

    func testBatchLeavesTheQueueOnlyWhenTheServerHasTakenItOrNeverWill() {
        XCTAssertTrue(UsageRules.dropAfter(httpStatus: 200))
        XCTAssertTrue(UsageRules.dropAfter(httpStatus: 400), "a malformed batch is never accepted")
        for status in [429, 500, 503, 501, 404, 401] {
            XCTAssertFalse(UsageRules.dropAfter(httpStatus: status), "\(status) is retried")
        }
    }

    func testCountedTalksAreRememberedMostRecentLast() {
        XCTAssertEqual(UsageRules.rememberCounted(["A", "B"], "A"), ["B", "A"])
        let full = (1...UsageRules.maxCounted).map { "T\($0)" }
        let next = UsageRules.rememberCounted(full, "NEW")
        XCTAssertEqual(next.count, UsageRules.maxCounted)
        XCTAssertFalse(next.contains("T1"))
        XCTAssertEqual(next.last, "NEW")
    }

    /// The request body: other kinds leave `catNum` out altogether.
    func testEventsEncodeWithoutCatNumUnlessItIsAPlay() throws {
        let encoder = JSONEncoder()
        let install = try XCTUnwrap(String(data: encoder.encode(QueuedUsage(id: "a", kind: "install", at: "2026-12-01T00:30:15+02:00", catNum: nil)), encoding: .utf8))
        XCTAssertFalse(install.contains("catNum"))
        let play = try XCTUnwrap(String(data: encoder.encode(QueuedUsage(id: "b", kind: "play", at: "2026-12-01T00:30:15+02:00", catNum: "LOC1")), encoding: .utf8))
        XCTAssertTrue(play.contains("\"catNum\":\"LOC1\""))
    }
}
