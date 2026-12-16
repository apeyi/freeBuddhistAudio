import XCTest
@testable import FBAudio

/// iCloud sync of listening progress: how a phone's list and the iCloud copy are merged.
/// iOS only (Android has no iCloud).
final class CloudSyncRulesTests: XCTestCase {

    private func entry(_ catNum: String, playedAt: Int64, position: Int64 = 60_000, track: Int = 0,
                       trackPosition: Int64 = 60_000, total: Int = 3600, title: String = "A talk") -> CloudSyncRules.Entry {
        CloudSyncRules.Entry(catNum: catNum, title: title, speaker: "Someone", imageUrl: "",
                             positionMs: position, trackIndex: track, trackPositionMs: trackPosition,
                             totalDurationSeconds: total, playedAtMs: playedAt)
    }

    func testTheMostRecentPlayOfATalkWins() {
        let phone = entry("87", playedAt: 1_000, position: 60_000)
        let other = entry("87", playedAt: 2_000, position: 900_000)
        XCTAssertEqual(CloudSyncRules.merge(local: [phone], cloud: [other], clearedAtMs: nil), [other])
        XCTAssertEqual(CloudSyncRules.merge(local: [other], cloud: [phone], clearedAtMs: nil), [other])
    }

    func testTalksFromBothSidesAreKeptNewestFirst() {
        let a = entry("87", playedAt: 1_000)
        let b = entry("LOC3505", playedAt: 3_000)
        let c = entry("pod:43712384", playedAt: 2_000)
        XCTAssertEqual(CloudSyncRules.merge(local: [a, b], cloud: [c], clearedAtMs: nil).map(\.catNum),
                       ["LOC3505", "pod:43712384", "87"])
        XCTAssertEqual(CloudSyncRules.merge(local: [], cloud: [], clearedAtMs: nil), [])
    }

    func testOnlyTheNewestTwentyAreKept() {
        let phone = (1...15).map { entry("P\($0)", playedAt: Int64($0) * 10) }
        let cloud = (1...15).map { entry("C\($0)", playedAt: Int64($0) * 10 + 5) }
        let merged = CloudSyncRules.merge(local: phone, cloud: cloud, clearedAtMs: nil)
        XCTAssertEqual(merged.count, CloudSyncRules.maxEntries)
        XCTAssertEqual(merged.first?.catNum, "C15")
        XCTAssertEqual(merged.last?.catNum, "P6")
    }

    func testClearingDropsEverythingPlayedBeforeItOnEveryDevice() {
        let old = entry("87", playedAt: 1_000)
        let atTheClear = entry("88", playedAt: 5_000)
        let since = entry("89", playedAt: 6_000)
        XCTAssertEqual(CloudSyncRules.merge(local: [old, atTheClear, since], cloud: [old], clearedAtMs: 5_000), [since])
        XCTAssertEqual(CloudSyncRules.merge(local: [old], cloud: [], clearedAtMs: 5_000), [])
    }

    func testTwoDevicesSettleOnTheSameCopyOfTheSameMoment() {
        let partWay = entry("87", playedAt: 1_000, position: 60_000)
        let finished = entry("87", playedAt: 1_000, position: 3_600_000, trackPosition: 0)
        XCTAssertEqual(CloudSyncRules.preferred(partWay, finished), finished)
        XCTAssertEqual(CloudSyncRules.preferred(finished, partWay), finished)

        let further = entry("87", playedAt: 1_000, position: 120_000, trackPosition: 120_000)
        XCTAssertEqual(CloudSyncRules.preferred(partWay, further), further)
        XCTAssertEqual(CloudSyncRules.preferred(further, partWay), further)

        let renamed = entry("87", playedAt: 1_000, title: "The talk")
        XCTAssertEqual(CloudSyncRules.merge(local: [partWay], cloud: [renamed], clearedAtMs: nil),
                       CloudSyncRules.merge(local: [renamed], cloud: [partWay], clearedAtMs: nil))
    }

    func testFinishedMeansWithinTheLastMinute() {
        XCTAssertTrue(entry("87", playedAt: 1, position: 3_545_000).finished)
        XCTAssertFalse(entry("87", playedAt: 1, position: 3_500_000).finished)
        XCTAssertFalse(entry("87", playedAt: 1, position: 60_000, total: 0).finished)
    }

    func testPlaybackPicksUpWhereTheOtherDeviceStopped() {
        let inTrackThree = CloudSyncRules.resumePoint(entry("87", playedAt: 1, position: 1_500_000, track: 2, trackPosition: 45_000))
        XCTAssertEqual(inTrackThree?.trackIndex, 2)
        XCTAssertEqual(inTrackThree?.positionMs, 45_000)

        // No place inside the track: on the first track it is the place in the talk.
        let oneTrack = CloudSyncRules.resumePoint(entry("87", playedAt: 1, position: 300_000, track: 0, trackPosition: 0))
        XCTAssertEqual(oneTrack?.trackIndex, 0)
        XCTAssertEqual(oneTrack?.positionMs, 300_000)

        let laterTrack = CloudSyncRules.resumePoint(entry("87", playedAt: 1, position: 300_000, track: 1, trackPosition: 0))
        XCTAssertEqual(laterTrack?.trackIndex, 1)
        XCTAssertEqual(laterTrack?.positionMs, 0)

        XCTAssertNil(CloudSyncRules.resumePoint(entry("87", playedAt: 1, position: 3_600_000, trackPosition: 0)))
    }

    func testThePhonesListSurvivesTheTripThroughICloud() {
        let recent = PersistenceManager.RecentlyListened(
            catNum: "LOC3505", title: "A talk", speaker: "Someone", imageUrl: "https://example.org/a.jpg",
            positionMs: 754_321, trackIndex: 1, totalDurationSeconds: 3_000,
            timestamp: Date(timeIntervalSince1970: 1_797_000_000.123456))
        let sent = CloudSyncRules.entry(recent, trackPositionMs: 54_321)
        XCTAssertEqual(sent.playedAtMs, 1_797_000_000_123)
        XCTAssertEqual(sent.trackPositionMs, 54_321)

        let stored = CloudSyncRules.decode(CloudSyncRules.encode([sent]))
        XCTAssertEqual(stored, [sent])
        // Read back on another device and sent again, it is the same entry: no endless re-syncing.
        let back = CloudSyncRules.recent(stored[0])
        XCTAssertEqual(back.catNum, "LOC3505")
        XCTAssertEqual(back.positionMs, 754_321)
        XCTAssertEqual(back.trackIndex, 1)
        XCTAssertEqual(CloudSyncRules.entry(back, trackPositionMs: 54_321), sent)
    }

    func testNothingStoredOrSomethingUnreadableIsAnEmptyList() {
        XCTAssertEqual(CloudSyncRules.decode(nil), [])
        XCTAssertEqual(CloudSyncRules.decode(Data("not json".utf8)), [])
    }
}
