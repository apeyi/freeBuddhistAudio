import XCTest
@testable import FBAudio

/// A downloaded talk's details stay on the phone as long as its audio does.
final class DownloadedDetailsTests: XCTestCase {
    private var root: URL!
    private var caches: URL { root.appendingPathComponent("caches") }
    private var documents: URL { root.appendingPathComponent("documents") }
    private var downloads: URL { documents.appendingPathComponent("downloads") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func talk(_ catNum: String, title: String = "Metta") -> Talk {
        Talk(catNum: catNum, title: title, speaker: "S", year: 2020, durationSeconds: 60, imageUrl: "",
             audioUrl: "https://x/1.mp3", description: "", tracks: [], extrasVersion: 1)
    }

    private func age(_ catNum: String, days: Double) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-days * 24 * 3600)],
            ofItemAtPath: caches.appendingPathComponent("talks/\(catNum).json").path)
    }

    func testDownloadedTalkOpensAfterTheCacheIsEmptied() throws {
        let store = PersistenceManager(caches: caches, documents: documents)
        store.cacheTalk(talk("A1"), key: "A1")
        store.cacheTalk(talk("B2"), key: "B2")
        store.keepDetailsWithDownload(talk("A1"))
        try FileManager.default.removeItem(at: caches)

        let later = PersistenceManager(caches: caches, documents: documents)
        XCTAssertEqual(later.getCachedTalk("A1")?.title, "Metta")
        XCTAssertNil(later.getCachedTalk("B2"))
    }

    func testAnOlderDownloadKeepsItsDetailsWhenTheCacheIsPruned() throws {
        let store = PersistenceManager(caches: caches, documents: documents)
        for catNum in ["A1", "B2"] {
            store.cacheTalk(talk(catNum), key: catNum)
            try age(catNum, days: 40)
        }
        try Data("audio".utf8).write(to: downloads.appendingPathComponent("A1_track0.mp3"))

        let later = PersistenceManager(caches: caches, documents: documents)
        XCTAssertNotNil(later.getCachedTalk("A1"))
        XCTAssertNil(later.getCachedTalk("B2"))
    }

    func testFreshDetailsReplaceTheKeptOnes() throws {
        let store = PersistenceManager(caches: caches, documents: documents)
        store.keepDetailsWithDownload(talk("A1", title: "Old"))
        store.cacheTalk(talk("A1", title: "New"), key: "A1")
        try FileManager.default.removeItem(at: caches)
        XCTAssertEqual(store.getCachedTalk("A1")?.title, "New")
    }

    func testMissingDetails() {
        XCTAssertEqual(
            DownloadRules.missingDetails(
                downloadFiles: ["A1_track0.mp3", "A1_track1.mp3", "B2_transcript.txt", "C3_track0.mp3", "C3_details.json", "D4_track0.mp3"],
                cacheFiles: ["A1.json", "B2.json", "C3.json", "E5.json"]),
            ["A1", "B2"])
    }
}
