import XCTest

/// Rests a long page at many slightly different scroll offsets. A lazy stack whose height estimate
/// never settled froze the series page at some of them (Dec 2026).
final class ScrollFreezeTests: XCTestCase {
    func testSeriesPage() { rest(["-fbaDeepLink", "fbaudio://series/X16"], rounds: 8) }
    func testSpeakerPage() { rest(["-fbaDeepLink", "fbaudio://speaker/Sangharakshita"], rounds: 3) }
    func testSearchPodcasts() { rest(["-fbaTab", "3", "-fbaSearch", "metta", "-fbaSearchCategory", "podcasts"], rounds: 3) }

    private func rest(_ arguments: [String], rounds: Int) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        Thread.sleep(forTimeInterval: 9)
        for round in 0..<rounds {
            for step in 0..<14 {
                let began = Date()
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -26 - CGFloat(round) * 3)),
                           withVelocity: 300, thenHoldForDuration: 0.15)
                _ = app.tabBars.buttons["Home"].exists
                let took = Date().timeIntervalSince(began)
                print("FREEZE \(arguments.last ?? "") round \(round) step \(step) took \(String(format: "%.1f", took))")
                XCTAssertLessThan(took, 25, "the page stopped responding")
            }
            for _ in 0..<3 { app.swipeDown() }
        }
    }
}
