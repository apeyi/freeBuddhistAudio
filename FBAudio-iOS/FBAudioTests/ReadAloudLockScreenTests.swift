import MediaPlayer
import XCTest
@testable import FBAudio

final class ReadAloudLockScreenTests: XCTestCase {
    private func state(speaking: Bool) -> ReadAloud.State {
        ReadAloud.State(key: "t", title: "The Heart Sutra", imageUrl: "", reader: .init(textId: "t"),
                        paragraph: 0, span: .init(start: 0, end: 5), speaking: speaking)
    }

    func testTheTextIsShownWithoutATimeLine() {
        let info = ReadAloud.nowPlayingInfo(state(speaking: true), artwork: nil)
        XCTAssertEqual(info[MPMediaItemPropertyTitle] as? String, "The Heart Sutra")
        XCTAssertEqual(info[MPMediaItemPropertyArtist] as? String, "Read aloud")
        XCTAssertEqual(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 1)
        XCTAssertNil(info[MPMediaItemPropertyPlaybackDuration])
    }

    func testPausedStandsStill() {
        XCTAssertEqual(ReadAloud.nowPlayingInfo(state(speaking: false), artwork: nil)[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 0)
    }
}
