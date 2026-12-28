import XCTest
@testable import FBAudio

/// Mirrors Android `UpdateRulesTest`.
final class UpdateRulesTests: XCTestCase {

    private func required(_ installed: String?, _ minimum: String?) -> Bool {
        UpdateRules.isUpdateRequired(installed: installed, minimum: minimum)
    }

    func testOlderThanTheMinimumMustUpdate() {
        XCTAssertTrue(required("0.11.0", "1.0.0"))
        XCTAssertTrue(required("1.0.0", "1.0.1"))
        // Numbers, not text: 9 comes before 11.
        XCTAssertTrue(required("0.9.0", "0.11.0"))
    }

    func testEqualOrNewerIsFine() {
        XCTAssertFalse(required("1.0.0", "1.0.0"))
        XCTAssertFalse(required("1.0.1", "1.0.0"))
        XCTAssertFalse(required("0.11.0", "0.9.9"))
        XCTAssertFalse(required("2.0", "1.9.9"))
    }

    func testMissingPartsCountAsZero() {
        XCTAssertFalse(required("1.0", "1.0.0"))
        XCTAssertFalse(required("1.0.0", "1"))
        XCTAssertTrue(required("1.0", "1.0.1"))
        XCTAssertFalse(required("1.0.0.1", "1.0.0"))
    }

    func testSuffixesAreLeftOut() {
        XCTAssertFalse(required("1.0.0-beta", "1.0.0"))
        XCTAssertFalse(required("1.0.0+17", "1.0.0"))
        XCTAssertTrue(required("0.11.0-debug", "1.0.0"))
        XCTAssertTrue(required(" 0.11.0 ", "1.0.0-rc1"))
    }

    func testUnclearVersionsNeverBlock() {
        let odd: [String?] = [nil, "", " ", "latest", "v2.0.0", "2..0", "2.0.", ".2", "-2", "2,0", "99999999999999999999"]
        for version in odd {
            XCTAssertFalse(required("1.0.0", version), "minimum \(version ?? "nil")")
            XCTAssertFalse(required(version, "9.0.0"), "installed \(version ?? "nil")")
        }
    }

    func testMinimumOfZeroNeverBlocks() {
        XCTAssertFalse(required("0.11.0", "0.0.0"))
        XCTAssertFalse(required("0.0.0", "0.0.0"))
        XCTAssertFalse(required("0.0.1", "0"))
    }

    func testAsksAtLaunchThenAtMostOnceAnHour() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(UpdateRules.checkInterval, 3600)
        XCTAssertTrue(UpdateRules.shouldCheck(lastCheckedAt: nil, now: start, blocked: false))
        XCTAssertFalse(UpdateRules.shouldCheck(lastCheckedAt: start, now: start.addingTimeInterval(3599), blocked: false))
        XCTAssertTrue(UpdateRules.shouldCheck(lastCheckedAt: start, now: start.addingTimeInterval(3600), blocked: false))
        XCTAssertTrue(UpdateRules.shouldCheck(lastCheckedAt: start, now: start.addingTimeInterval(-60), blocked: false))
    }

    func testAsksOnEveryReturnWhileTheScreenIsUp() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateRules.shouldCheck(lastCheckedAt: start, now: start.addingTimeInterval(1), blocked: true))
    }

    /// iOS only: the app must carry the version set in `project.yml` (three parts), not XcodeGen's fixed "1.0".
    func testTheAppCarriesItsRealVersion() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        XCTAssertEqual(UpdateRules.parse(version)?.count, 3, "version \(version ?? "nil")")
    }

    /// iOS only: Android's Play listing is addressed by the package name.
    func testStoreLink() {
        XCTAssertEqual(AppStoreLink.url(appId: "123456789").absoluteString, "itms-apps://apps.apple.com/app/id123456789")
        XCTAssertEqual(AppStoreLink.url(appId: nil).absoluteString, "itms-apps://apps.apple.com")
        XCTAssertEqual(AppStoreLink.url(appId: "").absoluteString, "itms-apps://apps.apple.com")
    }
}
