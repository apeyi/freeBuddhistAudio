import XCTest
@testable import FBAudio

/// Exercises the Phase 1 iOS catalogue migration end-to-end against the LIVE API
/// (ContentSource -> V2Catalogue -> generated client -> mapped to the app's
/// ListPage/SearchResult). Runs in Codemagic's test step. Needs network.
final class V2CatalogueLiveTests: XCTestCase {

    override func setUp() {
        super.setUp()
        ApiConfig.install()
    }

    func testLatestMapsToTalks() async throws {
        let page = try await V2Catalogue.getPage(.apiCollection("latest", title: "Latest"), page: 1)
        XCTAssertFalse(page.items.isEmpty, "no items")
        XCTAssertTrue(page.items.first!.isTalk, "first should be a talk")
        XCTAssertGreaterThan(page.totalItems, page.items.count)
        XCTAssertFalse(page.title.isEmpty)
    }

    func testAllSeriesMapsToSeries() async throws {
        let page = try await V2Catalogue.getPage(.apiCollection("all_series", title: "Series"), page: 1)
        XCTAssertFalse(page.items.isEmpty)
        XCTAssertTrue(page.items.first!.isSeries)
    }

    func testBrowseSpeakerMapsToTalks() async throws {
        let page = try await V2Catalogue.getPage(.browse("/browse?s=Sangharakshita"), page: 1)
        XCTAssertFalse(page.items.isEmpty)
        XCTAssertTrue(page.items.allSatisfy { $0.isTalk })
    }

    func testSeriesMembers() async throws {
        let page = try await V2Catalogue.getPage(.seriesByCatNum("X16"), page: 1)
        XCTAssertFalse(page.items.isEmpty)
        XCTAssertTrue(page.items.first!.isTalk)
    }

    func testMenuHasSections() async throws {
        let labels = try await V2Catalogue.getMenu().map { $0.label.lowercased() }
        XCTAssertTrue(labels.contains("people") && labels.contains("places"))
    }

    func testSearch() async throws {
        let talks = try await V2Catalogue.searchTalks("metta")
        XCTAssertFalse(talks.isEmpty)
        let series = try await V2Catalogue.searchSeries("meditation")
        XCTAssertTrue(series.contains { $0.isSeries })
    }

    func testDigitalLegacy() async throws {
        let dl = try await V2Catalogue.getDigitalLegacy()
        XCTAssertFalse(dl.title.isEmpty)
        XCTAssertFalse(dl.sampleCatNum.isEmpty)
    }

    func testSpeakerIndexIsWhole() async throws {
        let speakers = try await V2Catalogue.getIndexEntries("speakers")
        XCTAssertGreaterThan(speakers.count, 300)
        XCTAssertTrue(speakers.first!.isBrowseLink)
    }

    /// Talk detail, transcript and speaker lists now come from the API, not the website's HTML.
    func testTalkDetailComesFromTheApi() async throws {
        let talk = try await V2Catalogue.getTalk("01")
        let t = try XCTUnwrap(talk)
        XCTAssertEqual(t.speaker, "Sangharakshita")
        XCTAssertGreaterThan(t.tracks.count, 1)
        XCTAssertTrue(t.tracks.allSatisfy { !$0.trackId.isEmpty && $0.audioUrl.hasPrefix("https://") })
        XCTAssertTrue(t.hasRemaster)
        XCTAssertEqual(V2TalkMapper.catNumFromTranscriptUrl(t.transcriptUrl), "01")
        XCTAssertNil(t.checkpoint, "anonymous requests carry no saved position")
        let missing = try await V2Catalogue.getTalk("NOSUCHTALK999")
        XCTAssertNil(missing)
    }

    func testTranscriptTextComesFromTheApi() async throws {
        let text = try await V2Catalogue.getTranscriptText("01")
        XCTAssertGreaterThan(text.count, 1000)
        XCTAssertFalse(text.contains("<p>"))
    }

    @MainActor
    func testSpeakerBrowsePages() async throws {
        let first = try await TalkRepository.shared.browseBySpeaker("Ratnaguna")
        XCTAssertEqual(first.items.count, 24)
        XCTAssertGreaterThan(first.totalItems, 24)
        let more = await TalkRepository.shared.fetchMoreItems(apiBaseUrl: first.apiBaseUrl, browseQueryString: first.browseQueryString,
                                                              startIndex: 25, count: 24)
        XCTAssertFalse(more.isEmpty)
        XCTAssertTrue(Set(more.map(\.catNum)).isDisjoint(with: first.items.map(\.catNum)))
    }

    /// Account endpoints refuse an anonymous caller rather than answering with someone's data.
    func testAccountNeedsASignIn() async {
        do {
            _ = try await MeAPI.getMe()
            XCTFail("expected 401")
        } catch ErrorResponse.error(let status, _, _, _) {
            XCTAssertEqual(status, 401)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    /// An unknown enum value decodes to .unknown instead of failing the response.
    func testEnumLenientDecoding() throws {
        let json = #"""
        {"kind":"podcast","id":"X1","title":"T","subtitle":null,"image":null,"year":null,
         "language":null,"speaker":null,"place":null,"placeName":null,"omOnly":false,
         "talkCount":null,"hasRemaster":null,"durationSeconds":null,"webUrl":"https://x"}
        """#.data(using: .utf8)!
        let item = try CodableHelper.jsonDecoder.decode(V2ListItem.self, from: json)
        XCTAssertEqual(item.kind, .unknown)
    }
}
