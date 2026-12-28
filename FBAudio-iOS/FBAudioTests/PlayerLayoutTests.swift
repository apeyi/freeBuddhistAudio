import XCTest
@testable import FBAudio

final class PlayerLayoutTests: XCTestCase {
    func testUsualPhonesAndTabletsKeepTheFullArtwork() {
        XCTAssertEqual(PlayerLayout.forSize(width: 402, height: 781), .init(sideBySide: false, artworkHeight: 272))
        XCTAssertEqual(PlayerLayout.forSize(width: 1180, height: 780), .init(sideBySide: false, artworkHeight: 272))
    }

    func testASmallPhoneGetsASmallerArtwork() {
        XCTAssertEqual(PlayerLayout.forSize(width: 375, height: 647), .init(sideBySide: false, artworkHeight: 179))
        XCTAssertEqual(PlayerLayout.forSize(width: 320, height: 520).artworkHeight, 140)
    }

    func testAPhoneOnItsSidePutsTheControlsNextToTheArtwork() {
        let layout = PlayerLayout.forSize(width: 667, height: 375)
        XCTAssertTrue(layout.sideBySide)
        XCTAssertLessThan(layout.artworkHeight, 200)
    }

    func testTheDotFollowsTheCardAtTheFront() {
        func index(_ offset: CGFloat) -> Int { Carousel.index(offset: offset, cardWidth: 290, spacing: 12, count: 9) }
        XCTAssertEqual(index(0), 0)
        XCTAssertEqual(index(-40), 0)       // pulled past the start
        XCTAssertEqual(index(140), 0)
        XCTAssertEqual(index(302), 1)
        XCTAssertEqual(index(9999), 8)
        XCTAssertEqual(Carousel.index(offset: 10, cardWidth: 290, spacing: 12, count: 0), 0)
    }
}
