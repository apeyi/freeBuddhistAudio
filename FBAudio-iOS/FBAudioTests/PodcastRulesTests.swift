import XCTest
@testable import FBAudio

/// Podcast episodes: their player ids, dates, details line, descriptions and share link.
/// Parity with Android PodcastRulesTest.
final class PodcastRulesTests: XCTestCase {

    func testEpisodesHaveIdsOfTheirOwn() {
        XCTAssertEqual(PodcastRules.talkId("43712384"), "pod:43712384")
        XCTAssertTrue(PodcastRules.isEpisode("pod:43712384"))
        XCTAssertFalse(PodcastRules.isEpisode("LOC3505"))
        XCTAssertFalse(PodcastRules.isEpisode("87"))
        XCTAssertEqual(PodcastRules.episodeId("pod:43712384"), "43712384")
    }

    func testDatesLeaveTheYearOutForThisYearsEpisodes() {
        XCTAssertEqual(PodcastRules.dateLabel("2026-12-05T04:00Z", currentYear: 2026), "5 Dec")
        XCTAssertEqual(PodcastRules.dateLabel("2026-12-05T04:00:00Z", currentYear: 2026), "5 Dec")
        XCTAssertEqual(PodcastRules.dateLabel("2021-07-05T04:00:00Z", currentYear: 2026), "5 Jul 2021")
        XCTAssertEqual(PodcastRules.dateLabel("", currentYear: 2026), "")
        XCTAssertEqual(PodcastRules.dateLabel("2026-13-05", currentYear: 2026), "")
        XCTAssertEqual(PodcastRules.dateLabel("next week", currentYear: 2026), "")
    }

    func testTheDetailsLineLeavesOutWhatIsMissing() {
        XCTAssertEqual(PodcastRules.metaLine(speaker: "Shraddhasiddhi", publishedAt: "2026-10-31T04:00Z", length: "58 min", currentYear: 2026),
                       "Shraddhasiddhi · 31 Oct · 58 min")
        XCTAssertEqual(PodcastRules.metaLine(speaker: "", publishedAt: "2026-10-17T04:00Z", length: "88 min", currentYear: 2026),
                       "17 Oct · 88 min")
        XCTAssertEqual(PodcastRules.metaLine(speaker: "Prakasha", publishedAt: "", length: nil, currentYear: 2026), "Prakasha")
    }

    func testDescriptionsLoseTheFeedsStandingLines() {
        let text = "Vessantara explores one idea.\n\nA second paragraph.\n\nHelp us keep FBA Podcasts free for everyone! Donate now\n\n"
            + "Subscribe to the FBA podcast: A full, curated, quality Dharma talk, every week.\n\nApple Podcasts | Spotify | YouTube"
        XCTAssertEqual(PodcastRules.cleanDescription(text), "Vessantara explores one idea.\n\nA second paragraph.")
        XCTAssertEqual(PodcastRules.cleanDescription("Just this."), "Just this.")
        // A line break inside a paragraph stays; blank lines with spaces still separate paragraphs.
        XCTAssertEqual(PodcastRules.cleanDescription("One\ntwo\n  \nThree\n"), "One\ntwo\n\nThree")
    }

    func testASearchResultsDescriptionIsOneRunOfText() {
        XCTAssertEqual(PodcastRules.rowDescription("One\r\ntwo\n\n  Three \n\nSubscribe to Dharmabytes: twice a week"), "One two Three")
        XCTAssertEqual(PodcastRules.rowDescription(""), "")
    }

    /// An episode plays as a talk with one track, under its own id.
    func testAnEpisodeBecomesATalkWithOneTrack() {
        let episode = PodcastEpisode(id: "43712384", podcast: "fba", title: "Deep Time Awakening", speaker: "Dhivan",
                                     publishedAt: "2026-10-24T04:00:00Z", durationSeconds: 3360,
                                     audioUrl: "https://x/e.mp3", imageUrl: "https://x/e.jpg", description: "About time.")
        let talk = TalkRepository.episodeTalk(episode, catNum: PodcastRules.talkId(episode.id))
        XCTAssertEqual(talk.catNum, "pod:43712384")
        XCTAssertEqual(talk.title, "Deep Time Awakening")
        XCTAssertEqual(talk.speaker, "Dhivan")
        XCTAssertEqual(talk.year, 2026)
        XCTAssertEqual(talk.durationSeconds, 3360)
        XCTAssertEqual(talk.imageUrl, "https://x/e.jpg")
        XCTAssertEqual(talk.description, "About time.")
        XCTAssertEqual(talk.tracks.count, 1)
        XCTAssertEqual(talk.tracks.first?.audioUrl, "https://x/e.mp3")
        XCTAssertEqual(talk.tracks.first?.durationSeconds, 3360)
        // No chapter id: nothing about an episode can be saved on the account.
        XCTAssertEqual(talk.tracks.first?.trackId, "")
        XCTAssertFalse(talk.hasRemaster)
    }

    func testSharingAnEpisodeGivesThePodcastsPageATalkItsOwnPage() {
        XCTAssertEqual(PodcastRules.shareUrl("pod:43712384"), "https://www.freebuddhistaudio.com/community/podcasts")
        XCTAssertEqual(PodcastRules.shareUrl("LOC3505"), "https://www.freebuddhistaudio.com/audio/details?num=LOC3505")
    }
}
