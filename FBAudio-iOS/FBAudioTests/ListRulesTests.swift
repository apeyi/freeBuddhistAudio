import XCTest
@testable import FBAudio

/// List, series and collection pages: lengths, sort chips, speaker lines, tile colours.
/// Parity with Android ListRulesTest.
final class ListRulesTests: XCTestCase {

    func testLengthsReadAsOnTalkPagesAndUnknownLengthsAreLeftOut() {
        XCTAssertNil(ListRules.lengthLabel(0))
        XCTAssertNil(ListRules.lengthLabel(-5))
        XCTAssertNil(ListRules.lengthLabel(20))
        XCTAssertEqual(ListRules.lengthLabel(45), "1 min")
        XCTAssertEqual(ListRules.lengthLabel(59 * 60), "59 min")
        XCTAssertEqual(ListRules.lengthLabel(90 * 60), "90 min")
        XCTAssertEqual(ListRules.lengthLabel(8 * 3600 + 14 * 60), "8 hr 14 min")
    }

    func testTalkCounts() {
        XCTAssertEqual(ListRules.talksLabel(1), "1 talk")
        XCTAssertEqual(ListRules.talksLabel(7), "7 talks")
    }

    func testWhichListsCanBeSortedAndHow() {
        let all: [ListSort] = [.title, .newest, .oldest, .speaker]
        XCTAssertEqual(ListRules.sortOptions(ContentSource.namedCollection("positive-emotion")), all)
        XCTAssertEqual(ListRules.sortOptions(ContentSource.browse("/browse?p=Tiratanaloka_Retreat_Centre")), all)
        XCTAssertEqual(ListRules.sortOptions(ContentSource.browse("/browse?t=audio&th=metta")), all)
        XCTAssertEqual(ListRules.sortOptions(ContentSource.browse("/browse?lang=de")), all)
        // One speaker's talks: no Speaker chip.
        XCTAssertEqual(ListRules.sortOptions(ContentSource.browse("/browse?s=Vajratara")), [.title, .newest, .oldest])
        // A year, an index, a site list and a series keep their own order.
        XCTAssertEqual(ListRules.sortOptions(ContentSource.browse("/browse?y=1979")), [])
        XCTAssertEqual(ListRules.sortOptions(ContentSource.browse("/browse?cat=speakers")), [])
        XCTAssertEqual(ListRules.sortOptions(ContentSource.apiCollection("latest")), [])
        XCTAssertEqual(ListRules.sortOptions(ContentSource.series("/series/details?num=X06")), [])
        XCTAssertEqual(ListRules.sortOptions(nil), [])
    }

    func testSortChipsCarryTheApiValueAndTheLabel() {
        XCTAssertEqual(ListSort.allCases.map(\.api), ["title", "newest", "oldest", "speaker"])
        XCTAssertEqual(ListSort.allCases.map(\.label), ["A to Z", "Newest", "Oldest", "Speaker"])
    }

    func testTheListOfAllSeriesHasEverySortChipAndOpensAToZ() {
        for source in [ContentSource.apiCollection("all_series", title: "Series"), ContentSource.browse("/browse?cat=allSeries")] {
            XCTAssertEqual(ListRules.sortOptions(source), ListSort.allCases)
            XCTAssertEqual(ListRules.defaultSort(source), ListSort.title)
        }
        XCTAssertEqual(ListRules.sortOptions(ContentSource.apiCollection("series_latest")), [])
        XCTAssertEqual(ListRules.sortOptions(ContentSource.apiCollection("speakers")), [])
    }

    func testSeriesSortByYearAndSpeakerWithTiesLeftAToZ() {
        func series(_ id: String, _ speaker: String, _ year: Int) -> SearchResult {
            SearchResult(catNum: id, title: id, speaker: speaker, path: "/series/details?num=\(id)", year: year)
        }
        let list = [series("A", "Vajratara", 2015), series("B", "", 0), series("C", "\u{015A}ubh\u{016B}ti", 1967),
                    series("D", "vajratara", 2024), series("E", "Subhadra", 2015)]
        func order(_ sort: ListSort) -> String { ListRules.sortSeries(list, by: sort).map(\.catNum).joined() }
        XCTAssertEqual(order(.title), "ABCDE")
        XCTAssertEqual(order(.newest), "DAECB")
        XCTAssertEqual(order(.oldest), "CAEDB")
        XCTAssertEqual(order(.speaker), "ECADB")
    }

    func testListsOpenAToZExceptALanguagesTalks() {
        XCTAssertEqual(ListRules.defaultSort(ContentSource.namedCollection("positive-emotion")), ListSort.title)
        XCTAssertEqual(ListRules.defaultSort(ContentSource.browse("/browse?p=Adhisthana")), ListSort.title)
        XCTAssertEqual(ListRules.defaultSort(ContentSource.browse("/browse?lang=de")), ListSort.newest)
        XCTAssertNil(ListRules.defaultSort(ContentSource.browse("/browse?y=1979")))
        XCTAssertNil(ListRules.defaultSort(ContentSource.apiCollection("latest")))
        XCTAssertNil(ListRules.defaultSort(nil))
    }

    func testBrowseKeyIsTheParameterThatNamesTheList() {
        XCTAssertEqual(ListRules.browseKey("/browse?s=Vajratara"), "s")
        XCTAssertEqual(ListRules.browseKey("/browse?t=audio&p=Adhisthana"), "p")
        XCTAssertEqual(ListRules.browseKey("/browse?genre=metta"), "genre")
        XCTAssertEqual(ListRules.browseKey("/browse"), "")
        XCTAssertEqual(ListRules.browseKey("/browse?t=audio"), "")
    }

    func testSeriesSpeakersShowUpToThreeNamesAndThenVarious() {
        XCTAssertEqual(ListRules.seriesSpeakers(["Sangharakshita"]), ["Sangharakshita"])
        XCTAssertEqual(ListRules.seriesSpeakers(["Vajratara", "Satyalila", " Kalyacitta "]), ["Vajratara", "Satyalila", "Kalyacitta"])
        XCTAssertEqual(ListRules.seriesSpeakers(["A", "B", "C", "D"]), ["Various"])
        XCTAssertEqual(ListRules.seriesSpeakers(["A", "A", ""]), ["A"])
        XCTAssertEqual(ListRules.moreSeriesTab(["Sangharakshita"]), "More series")
        XCTAssertEqual(ListRules.moreSeriesTab(["Vajratara", "Satyalila"]), "More like this")
    }

    func testRowLinesCarryTheLengthAndTheTalkCountWhenKnown() {
        let talk = SearchResult(catNum: "LOC7132", title: "The Rainbow Body", speaker: "Vajratara",
                                path: "/audio/details?num=LOC7132", year: 2026, durationSeconds: 59 * 60)
        XCTAssertEqual(talk.metaLine, "Vajratara · 2026 · 59 min")
        let noLength = SearchResult(catNum: "LOC7132", title: "The Rainbow Body", speaker: "Vajratara",
                                    path: "/audio/details?num=LOC7132", year: 2026)
        XCTAssertEqual(noLength.metaLine, "Vajratara · 2026")
        let series = SearchResult(catNum: "X06", title: "Aspects of Buddhist Psychology", speaker: "Sangharakshita",
                                  path: "/series/details?num=X06", year: 1967, talkCount: 7)
        XCTAssertEqual(series.metaLine, "Series · Sangharakshita · 7 talks · 1967")
        let place = SearchResult(catNum: "Adhisthana", title: "Adhisthana", path: "/browse?p=Adhisthana", talkCount: 212)
        XCTAssertEqual(place.metaLine, "212 talks")
        let collection = SearchResult(catNum: "positive-emotion", title: "Positive emotion", path: "/collection/positive-emotion", talkCount: 1)
        XCTAssertEqual(collection.metaLine, "Collection · 1 talk")
    }

    func testASeriesLengthIsTheSumOfItsTalksWhenEveryLengthIsKnown() {
        let a = SearchResult(catNum: "1", path: "/audio/details?num=1", durationSeconds: 3600)
        let b = SearchResult(catNum: "2", path: "/audio/details?num=2", durationSeconds: 1800)
        let unknown = SearchResult(catNum: "3", path: "/audio/details?num=3")
        XCTAssertEqual(ListRules.seriesSeconds([a, b]), 5400)
        XCTAssertEqual(ListRules.seriesSeconds([a, unknown]), 0)
        XCTAssertEqual(ListRules.seriesSeconds([]), 0)
    }

    func testListItemsCachedBeforeLengthsExistedStillDecode() throws {
        let old = #"{"catNum":"LOC7132","title":"The Rainbow Body","speaker":"Vajratara","imageUrl":"","path":"/audio/details?num=LOC7132","year":2026,"centre":"","omOnly":false}"#
        let item = try JSONDecoder().decode(SearchResult.self, from: Data(old.utf8))
        XCTAssertEqual(item.durationSeconds, 0)
        XCTAssertEqual(item.talkCount, 0)
        XCTAssertEqual(item.speakerSlug, "")
    }

    /// The same sum as Android's TileArt.startFor, pinned so both apps paint a collection alike.
    func testACollectionKeepsOnePlaceInTheRainbowOnEveryPhone() {
        XCTAssertEqual(TileArt.startFor("Positive-Emotion"), TileArt.startFor("positive-emotion"))
        XCTAssertEqual(TileArt.startFor("positive-emotion"), 3)
        XCTAssertEqual(TileArt.startFor(""), 7)
        XCTAssertEqual(TileArt.startFor("meditation-mindfulness"), 1)
        // Sub-collection tiles step on from their parent's place, so neighbours never share a set.
        XCTAssertEqual(TileArt.childColors(parentSlug: "positive-emotion", index: 0), TileArt.rainbow[3])
        XCTAssertEqual(TileArt.childColors(parentSlug: "positive-emotion", index: 1), TileArt.rainbow[4])
        XCTAssertEqual(TileArt.childColors(parentSlug: "positive-emotion", index: 9), TileArt.rainbow[2])
    }

    func testTopLevelCollectionsTakeTheirHomeTile() {
        XCTAssertEqual(TileArt.homeTileFor("meditation-mindfulness")?.title, "Meditation & mindfulness")
        XCTAssertEqual(TileArt.homeTileFor("Introducing-Buddhism")?.title, "Introducing Buddhism")
        XCTAssertNil(TileArt.homeTileFor("positive-emotion"))
        XCTAssertEqual(TileArt.washAt(4), TileArt.washes[1])
        XCTAssertEqual(TileArt.washAt(-1), TileArt.washes[2])
    }

    func testAListsCountIsNamedAfterWhatItLists() {
        XCTAssertEqual(ListRules.countLabel(.apiCollection("speakers"), 739), "739 speakers")
        XCTAssertEqual(ListRules.countLabel(.apiCollection("series_sangharakshita"), 39), "39 series")
        XCTAssertEqual(ListRules.countLabel(.apiCollection("all_series"), 1), "1 series")
        XCTAssertEqual(ListRules.countLabel(.apiCollection("years"), 58), "58 years")
        XCTAssertEqual(ListRules.countLabel(.apiCollection("places"), 1), "1 place")
        XCTAssertEqual(ListRules.countLabel(.apiCollection("latest"), 24), "24 talks")
        XCTAssertEqual(ListRules.countLabel(.browse("/browse?y=2014"), 7), "7 talks")
    }

    func testASeriesDownloadSaysHowFarItIs() {
        XCTAssertEqual(ListRules.seriesDownloadLabel(total: 7, done: 0, busy: false), "Download")
        XCTAssertEqual(ListRules.seriesDownloadLabel(total: 7, done: 0, busy: true), "0 of 7")
        XCTAssertEqual(ListRules.seriesDownloadLabel(total: 7, done: 3, busy: false), "Download")
        XCTAssertEqual(ListRules.seriesDownloadLabel(total: 7, done: 7, busy: false), "Downloaded")
        XCTAssertEqual(ListRules.seriesDownloadLabel(total: 0, done: 0, busy: false), "Download")
    }
}
