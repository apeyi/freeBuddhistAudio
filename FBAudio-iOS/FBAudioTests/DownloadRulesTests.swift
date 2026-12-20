import XCTest
@testable import FBAudio

/// Mirrors Android `DownloadRulesTest`.
final class DownloadRulesTests: XCTestCase {

    func testFinishedDownloadWhoseFileIsGoneIsOrphaned() {
        let finished = [
            DownloadRules.Finished(catNum: "131", requiredFile: "/downloads/131_track0.mp3"),
            DownloadRules.Finished(catNum: "LOC7132", requiredFile: "/downloads/LOC7132_track0.mp3"),
            DownloadRules.Finished(catNum: "132", requiredFile: "/downloads/132_transcript.txt"),
        ]
        let onDisk: Set<String> = ["/downloads/131_track0.mp3"]
        XCTAssertEqual(DownloadRules.orphaned(finished) { onDisk.contains($0) }, ["LOC7132", "132"])
    }

    func testNothingIsOrphanedWhenEveryFileIsThere() {
        let finished = [DownloadRules.Finished(catNum: "131", requiredFile: "/downloads/131_track0.mp3")]
        XCTAssertEqual(DownloadRules.orphaned(finished) { _ in true }, [])
        XCTAssertEqual(DownloadRules.orphaned([]) { _ in false }, [])
    }
}
