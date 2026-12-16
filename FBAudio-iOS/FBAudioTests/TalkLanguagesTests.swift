import XCTest
@testable import FBAudio

/// The Talk languages setting: defaults, ticking, the API value, order and labels.
/// Parity with Android TalkLanguagesTest.
final class TalkLanguagesTests: XCTestCase {

    func testSomeoneUpdatingKeepsWhatTheOldSwitchSaid() {
        XCTAssertEqual(TalkLanguages.fromLegacy(nil), ["en"])
        XCTAssertEqual(TalkLanguages.fromLegacy(true), ["en"])
        XCTAssertEqual(TalkLanguages.fromLegacy(false), [])
    }

    func testTickingAndUnticking() {
        XCTAssertEqual(TalkLanguages.toggle(["en"], "de"), ["en", "de"])
        XCTAssertEqual(TalkLanguages.toggle(["en", "de"], "en"), ["de"])
        XCTAssertEqual(TalkLanguages.toggle(["en"], "en"), [])
        XCTAssertTrue(TalkLanguages.isEnglishOnly(["en"]))
        XCTAssertFalse(TalkLanguages.isEnglishOnly(["en", "de"]))
        XCTAssertFalse(TalkLanguages.isEnglishOnly([]))
    }

    func testNothingTickedMeansEveryLanguageAndUnknownCodesAreNeverSent() {
        XCTAssertNil(TalkLanguages.param([]))
        XCTAssertEqual(TalkLanguages.param(["en"]), ["en"])
        XCTAssertEqual(TalkLanguages.param(["fr", "EN", " de "]), ["en", "de", "fr"])
        XCTAssertEqual(TalkLanguages.param(["en", "de", "xx"], known: ["en", "de", "fr"]), ["en", "de"])
        XCTAssertNil(TalkLanguages.param(["xx"], known: ["en", "de"]))
        XCTAssertNil(TalkLanguages.param(["e", "toolong"]))
    }

    func testOnlyTheSiteListsFbaFiltersTakeTheSetting() {
        for type in ["latest", "popular", "introductions", "meditation", "remastered", "Latest"] {
            XCTAssertTrue(TalkLanguages.appliesTo(type), type)
        }
        for type in ["all_series", "series_latest", "order_talks", "titles", "speakers", ""] {
            XCTAssertFalse(TalkLanguages.appliesTo(type), type)
        }
    }

    func testLanguagesKeepTheDesignedOrderAndNewOnesFollow() {
        XCTAssertEqual(TalkLanguages.sort(["ja", "sv", "de", "it", "en", "hi"]), ["en", "hi", "de", "sv", "it", "ja"])
    }

    func testLabelsAndTheSettingsSummary() {
        XCTAssertEqual(TalkLanguages.label(code: "hi", name: "Hindi", nativeName: "हिंदी"), "हिंदी (Hindi)")
        XCTAssertEqual(TalkLanguages.label(code: "de", name: "German", nativeName: "Deutsch"), "Deutsch")
        XCTAssertEqual(TalkLanguages.label(code: "en", name: "English", nativeName: ""), "English")
        let names = ["en": "English", "de": "Deutsch", "fr": "Français"]
        XCTAssertEqual(TalkLanguages.summary([], names: names), "All languages")
        XCTAssertEqual(TalkLanguages.summary(["en"], names: names), "English")
        XCTAssertEqual(TalkLanguages.summary(["de", "en"], names: names), "English, Deutsch")
        XCTAssertEqual(TalkLanguages.summary(["de", "en", "fr"], names: names), "3 languages")
        XCTAssertEqual(TalkLanguages.summary(["en"], names: [:]), "English")
    }
}
