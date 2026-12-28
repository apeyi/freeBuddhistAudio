import MediaPlayer
import XCTest
@testable import FBAudio

final class CarPlayRulesTests: XCTestCase {
    private func heard(_ catNum: String, minutesAgo: Double) -> PersistenceManager.RecentlyListened {
        .init(catNum: catNum, title: "T\(catNum)", speaker: "S", imageUrl: "", positionMs: 0, trackIndex: 0,
              totalDurationSeconds: 60, timestamp: Date(timeIntervalSince1970: 1_000_000 - minutesAgo * 60))
    }

    func testRecentIsNewestFirstAndLimited() {
        XCTAssertEqual(CarPlayRules.recent([heard("a", minutesAgo: 5), heard("b", minutesAgo: 1)]).map(\.catNum), ["b", "a"])
        let many = (0..<40).map { heard("\($0)", minutesAgo: Double($0)) }
        XCTAssertEqual(CarPlayRules.recent(many).count, CarPlayRules.maxRecent)
    }

    @MainActor
    func testDownloadsAreFinishedAudioByTitle() {
        func download(_ title: String, _ status: DownloadManager.DownloadStatus, transcript: Bool = false) -> DownloadManager.DownloadState {
            .init(catNum: title, title: title, speaker: "S", imageUrl: "", status: status, progress: 0, totalBytes: 0,
                  transcriptOnly: transcript)
        }
        let rows = CarPlayRules.downloads([
            download("metta", .complete), download("Aspiration", .complete), download("Half", .downloading),
            download("Failed", .failed), download("Text", .complete, transcript: true),
        ])
        XCTAssertEqual(rows.map(\.title), ["Aspiration", "metta"])
    }

    func testTalksLeaveOutSeriesAndRepeats() {
        let rows = CarPlayRules.talks([
            SearchResult(catNum: "1", title: "One", speaker: "S", path: "/audio/details?num=1"),
            SearchResult(catNum: "X1", title: "Series", path: "/series/details?num=X1"),
            SearchResult(catNum: "1", title: "One again", path: "/audio/details?num=1"),
        ])
        XCTAssertEqual(rows, [CarPlayRules.Row(catNum: "1", title: "One", subtitle: "S", imageUrl: "")])
    }

    func testSpeedButtonGoesRound() {
        XCTAssertEqual(CarPlayRules.nextSpeed(after: 1), 1.25)
        XCTAssertEqual(CarPlayRules.nextSpeed(after: 1.75), 2)
        XCTAssertEqual(CarPlayRules.nextSpeed(after: 2), 0.75)
    }

    func testArtworkCoversTheSquare() {
        XCTAssertEqual(CarPlayArtwork.fill(CGSize(width: 200, height: 100), CGSize(width: 50, height: 50)), CGSize(width: 100, height: 50))
        XCTAssertEqual(CarPlayArtwork.fill(.zero, CGSize(width: 50, height: 50)), CGSize(width: 50, height: 50))
    }

    func testAPausedTalkKeepsItsSpeedForTheSpeedButton() {
        let paused = AudioPlayer.rates(isPlaying: false, speed: 1.5)
        XCTAssertEqual(paused[MPNowPlayingInfoPropertyPlaybackRate] as? Float, 0)
        XCTAssertEqual(paused[MPNowPlayingInfoPropertyDefaultPlaybackRate] as? Float, 1.5)
        XCTAssertEqual(AudioPlayer.rates(isPlaying: true, speed: 1.5)[MPNowPlayingInfoPropertyPlaybackRate] as? Float, 1.5)
    }
}
