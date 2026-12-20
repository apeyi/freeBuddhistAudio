import XCTest
@testable import FBAudio

/// PKCE, the talk mapper and the history merge: the pure logic behind sign-in.
/// Mirrors Android `PkceTest` and `V2TalkMapperTest`.
final class V2AuthTests: XCTestCase {

    // MARK: - PKCE

    /// The worked example in RFC 7636, appendix B.
    func testChallengeMatchesRfc7636Example() {
        XCTAssertEqual(Pkce.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    /// Closing the sheet says nothing; iOS refusing to show it gets a message.
    func testSheetRefusedOnlyWhenIosGivesAReason() {
        XCTAssertFalse(Pkce.sheetWasRefused(failureReason: nil))
        XCTAssertFalse(Pkce.sheetWasRefused(failureReason: "  "))
        XCTAssertTrue(Pkce.sheetWasRefused(failureReason:
            "Application with identifier com.dharmachakra.fba is not associated with domain www.freebuddhistaudio.com."))
    }

    func testVerifierIsUrlSafeAndLongEnough() {
        let v = Pkce.randomURLSafe(bytes: 64)
        XCTAssertTrue((43...128).contains(v.count))            // RFC 7636 4.1
        XCTAssertTrue(v.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        XCTAssertNotEqual(v, Pkce.randomURLSafe(bytes: 64))
    }

    func testAuthorizeUrlCarriesTheStandardParameters() throws {
        let url = try XCTUnwrap(Pkce.authorizeURL(clientId: "key123", verifier: "verifier", state: "st/ate"))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ n: String) -> String? { items.first { $0.name == n }?.value }
        XCTAssertTrue(url.absoluteString.hasPrefix("https://www.freebuddhistaudio.com/api/v2/auth/authorize?"))
        XCTAssertEqual(value("response_type"), "code")
        XCTAssertEqual(value("client_id"), "key123")
        XCTAssertEqual(value("redirect_uri"), "https://www.freebuddhistaudio.com/app/auth")
        XCTAssertEqual(value("code_challenge"), Pkce.challenge("verifier"))
        XCTAssertEqual(value("code_challenge_method"), "S256")
        XCTAssertEqual(value("state"), "st/ate")
        XCTAssertEqual(value("prompt"), "login", "always asks for the login form")
    }

    func testRedirectNeedsTheStateThisAppSent() {
        func parse(_ query: String, _ expected: String?) -> Pkce.Redirect {
            Pkce.parseRedirect(URL(string: "https://www.freebuddhistaudio.com/app/auth?\(query)")!, expectedState: expected)
        }
        XCTAssertEqual(parse("code=c1&state=s1", "s1"), .code("c1"))
        XCTAssertEqual(parse("code=c1&state=other", "s1"), .rejected("state mismatch"))
        XCTAssertEqual(parse("code=c1&state=s1", nil), .rejected("no sign-in in progress"))
        XCTAssertEqual(parse("error=invalid_request&state=s1", "s1"), .rejected("invalid_request"))
        XCTAssertEqual(parse("state=s1", "s1"), .rejected("no code"))
    }

    func testRetryAfterIsHonouredWithinSaneLimits() {
        XCTAssertEqual(RetryAfter.delaySeconds("1"), 1)
        XCTAssertEqual(RetryAfter.delaySeconds(nil), 1)                              // header missing: FBA's usual second
        XCTAssertEqual(RetryAfter.delaySeconds("Wed, 21 Oct 2026 07:28:00 GMT"), 1)  // date form: fall back
        XCTAssertEqual(RetryAfter.delaySeconds("120"), 5)                            // never hang a screen for minutes
        XCTAssertEqual(RetryAfter.delaySeconds("0"), 0.5)
    }

    // MARK: - talk mapper

    private func talkJSON(extra: String = "", transcript: Bool = true) -> Data {
        #"""
        {"catNum":"01","title":"Who is the Buddha?",
         "speaker":{"name":"Sangharakshita","slug":"Sangharakshita","image":"https://x/s.jpg"},
         "year":1968,"language":"en","languageSource":"tagged","translationLanguage":null,
         "genres":["Introductory"],"series":[{"catNum":"X01","title":"Three Jewels"}],
         "blurbText":"A talk.","blurbHtml":"<p>A talk.</p>","image":null,"marqueeImage":null,
         "omOnly":false,"hasRemaster":true,"durationSeconds":null,"remasterDurationSeconds":null,
         "tracks":[
           {"id":"b2","num":2,"title":"Two","audio":{"mp3":"https://x/2.mp3","durationSeconds":null}},
           {"id":"a1","num":1,"title":"One","audio":{"mp3":"https://x/1.mp3","durationSeconds":211},
            "remaster":{"mp3":"https://x/1r.mp3","durationSeconds":212}}],
         "transcriptAvailable":\#(transcript),"downloads":{"mp3zip":null},"webUrl":"https://x" \#(extra)}
        """#.data(using: .utf8)!
    }

    private func decodeTalk(_ data: Data) throws -> V2Talk {
        try CodableHelper.jsonDecoder.decode(V2Talk.self, from: data)
    }

    func testMapsChaptersInOrderWithRemasters() throws {
        let t = V2TalkMapper.toDomain(try decodeTalk(talkJSON()))
        XCTAssertEqual(t.tracks.map(\.trackId), ["a1", "b2"])
        XCTAssertEqual(t.tracks[0].remasterAudioUrl, "https://x/1r.mp3")
        XCTAssertEqual(t.tracks[0].remasterDurationSeconds, 212)
        XCTAssertFalse(t.tracks[1].hasRemaster)
        XCTAssertEqual(t.tracks[1].durationSeconds, 0)          // unknown length: estimated later
        XCTAssertEqual(t.audioUrl, "https://x/1.mp3")
        XCTAssertEqual(t.durationSeconds, 211)                  // falls back to the chapter total
        XCTAssertEqual(t.speaker, "Sangharakshita")
        XCTAssertEqual(t.imageUrl, "")                          // artwork falls back via ArtworkRule
        XCTAssertEqual(t.speakerImageUrl, "https://x/s.jpg")
        XCTAssertEqual(t.bannerUrl, "")
        XCTAssertEqual(t.placeName, "")                         // "place" left out of the JSON
        XCTAssertEqual(t.extrasVersion, 1)
        XCTAssertEqual(t.series, "Three Jewels")
        XCTAssertEqual(t.seriesHref, "/series/details?num=X01")
    }

    /// draft.7: object fields with nothing in them are left out of the JSON altogether.
    func testMissingObjectFieldsDecodeAsNone() throws {
        let v2 = try decodeTalk(talkJSON())
        XCTAssertNil(v2.place)
        XCTAssertNil(v2.checkpoint)
        XCTAssertNil(v2.tracks.first { $0.id == "b2" }?.remaster)
        XCTAssertNil(V2TalkMapper.toDomain(v2).checkpoint)
    }

    func testCheckpointIsAResumePointUnlessTheTalkIsFinished() throws {
        let inProgress = #","checkpoint":{"catNum":"01","trackId":"b2","timeSeconds":40,"updatedAt":"2026-11-20T10:00:00.752Z","finishedAt":null}"#
        let cp = try XCTUnwrap(V2TalkMapper.toDomain(try decodeTalk(talkJSON(extra: inProgress))).checkpoint)
        XCTAssertEqual(cp.trackId, "b2")
        XCTAssertEqual(cp.timeSeconds, 40)
        let finished = #","checkpoint":{"catNum":"01","trackId":"b2","timeSeconds":40,"updatedAt":"2026-11-20T10:00:00.752Z","finishedAt":"2026-11-20T10:05:00.000Z"}"#
        XCTAssertNil(V2TalkMapper.toDomain(try decodeTalk(talkJSON(extra: finished))).checkpoint)
    }

    func testTranscriptMarkerRoundTrips() throws {
        let t = V2TalkMapper.toDomain(try decodeTalk(talkJSON()))
        XCTAssertEqual(V2TalkMapper.catNumFromTranscriptUrl(t.transcriptUrl), "01")
        XCTAssertEqual(V2TalkMapper.toDomain(try decodeTalk(talkJSON(transcript: false))).transcriptUrl, "")
        // An old website link (from a talk cached before the API) carries no catNum we trust.
        XCTAssertNil(V2TalkMapper.catNumFromTranscriptUrl("https://www.freebuddhistaudio.com/texts/read?num=001"))
    }

    /// Talks cached from the website (old transcript link) are refetched once from the API.
    func testTalksCachedFromTheWebsiteAreStale() throws {
        let fresh = V2TalkMapper.toDomain(try decodeTalk(talkJSON()))
        // One chapter has no length yet, so even the fresh copy is refetched until it's estimated.
        XCTAssertFalse(TalkRepository.isCurrentSchema(fresh))
        let track = Track(title: "One", durationSeconds: 10, audioUrl: "https://x/1.mp3", trackId: "a1")
        XCTAssertTrue(TalkRepository.isCurrentSchema(Talk(catNum: "01", tracks: [track], transcriptUrl: V2TalkMapper.transcriptUrl("01"), extrasVersion: 1)))
        XCTAssertFalse(TalkRepository.isCurrentSchema(Talk(catNum: "01", tracks: [track], transcriptUrl: "/texts/read?num=001", extrasVersion: 1)))
        XCTAssertTrue(TalkRepository.isCurrentSchema(Talk(catNum: "01", tracks: [track], extrasVersion: 1)))
        XCTAssertFalse(TalkRepository.isCurrentSchema(Talk(catNum: "01", tracks: [track])))   // cached before the talk page fields
    }

    // MARK: - history merge

    func testHistoryMergeKeepsTheNewerListenAndLocalProgress() throws {
        let json = #"""
        {"talk":{"kind":"talk","id":"01","title":"Who is the Buddha?","subtitle":"Sangharakshita","image":"https://x/i.jpg",
                 "year":1968,"language":"en","speaker":"Sangharakshita","place":null,"placeName":null,"omOnly":false,
                 "talkCount":null,"hasRemaster":true,"durationSeconds":3271,"webUrl":"https://x"},
         "lastListenedAt":"2026-11-20T10:00:00.248Z","listens":2,"action":"streamStart"}
        """#.data(using: .utf8)!
        let item = try CodableHelper.jsonDecoder.decode(V2HistoryItem.self, from: json)
        XCTAssertNil(item.checkpoint)
        XCTAssertEqual(item.action, .streamstart)

        let fresh = HistoryRepository.merge(local: [], items: [item])
        XCTAssertEqual(fresh.count, 1)
        XCTAssertEqual(fresh[0].catNum, "01")
        XCTAssertEqual(fresh[0].speaker, "Sangharakshita")
        XCTAssertEqual(fresh[0].timestamp, item.lastListenedAt)
        XCTAssertEqual(fresh[0].totalDurationSeconds, 3271)

        let later = item.lastListenedAt.addingTimeInterval(1)
        let local = PersistenceManager.RecentlyListened(catNum: "01", title: "Local title", speaker: "S", imageUrl: "",
                                                        positionMs: 5_000, trackIndex: 0, totalDurationSeconds: 100, timestamp: later)
        let merged = HistoryRepository.merge(local: [local], items: [item])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].timestamp, later)              // the phone played it more recently
        XCTAssertEqual(merged[0].positionMs, 5_000)
        XCTAssertEqual(merged[0].totalDurationSeconds, 100)
        XCTAssertEqual(merged[0].title, "Local title")

        var old = local
        old.timestamp = Date(timeIntervalSince1970: 1)
        XCTAssertEqual(HistoryRepository.merge(local: [old], items: [item])[0].timestamp, item.lastListenedAt)
    }

    /// Finished on the account: it leaves Continue listening here too, unless replayed on this iPhone since.
    func testHistoryMergeAppliesFinishedFromTheAccount() throws {
        func item(_ finishedAt: String?) throws -> V2HistoryItem {
            let f = finishedAt.map { "\"\($0)\"" } ?? "null"
            let json = """
            {"talk":{"kind":"talk","id":"01","title":"T","subtitle":"S","image":null,"year":null,"language":"en","speaker":"S",
                     "place":null,"placeName":null,"omOnly":false,"talkCount":null,"hasRemaster":false,"durationSeconds":600,"webUrl":"https://x"},
             "lastListenedAt":"2026-11-20T10:00:00.000Z","listens":1,"action":"streamStart",
             "checkpoint":{"catNum":"01","trackId":"a1","timeSeconds":590,"updatedAt":"2026-11-20T10:10:00.000Z","finishedAt":\(f)}}
            """.data(using: .utf8)!
            return try CodableHelper.jsonDecoder.decode(V2HistoryItem.self, from: json)
        }
        let finished = try item("2026-11-20T10:10:00.000Z")
        let finishedAt = try XCTUnwrap(finished.checkpoint?.finishedAt)
        func local(_ timestamp: Date) -> PersistenceManager.RecentlyListened {
            PersistenceManager.RecentlyListened(catNum: "01", title: "T", speaker: "S", imageUrl: "", positionMs: 30_000,
                                                trackIndex: 0, totalDurationSeconds: 600, timestamp: timestamp)
        }

        let fresh = HistoryRepository.merge(local: [], items: [finished])
        XCTAssertEqual(fresh[0].positionMs, 600_000)
        XCTAssertTrue(MyFbaRules.isFinished(fresh[0]))

        XCTAssertEqual(HistoryRepository.merge(local: [local(finishedAt.addingTimeInterval(-1))], items: [finished])[0].positionMs, 600_000)
        // Started again on this iPhone after finishing elsewhere: the phone's place stands.
        XCTAssertEqual(HistoryRepository.merge(local: [local(finishedAt.addingTimeInterval(60))], items: [finished])[0].positionMs, 30_000)
        // In progress on the account: untouched here.
        XCTAssertEqual(HistoryRepository.merge(local: [local(finishedAt.addingTimeInterval(-1))], items: [try item(nil)])[0].positionMs, 30_000)
    }

    /// The account's talks in progress carry how long is left, which places them without fetching the talk.
    func testContinueListeningItemsTakeTheAccountsPosition() throws {
        func item(_ duration: String, _ remaining: String) throws -> V2ContinueItem {
            let json = """
            {"talk":{"kind":"talk","id":"01","title":"T","subtitle":"S","image":"https://x/i.jpg","year":null,"language":"en","speaker":"S",
                     "place":null,"placeName":null,"omOnly":false,"talkCount":null,"hasRemaster":false,"durationSeconds":\(duration),"webUrl":"https://x"},
             "checkpoint":{"catNum":"01","trackId":"a1","timeSeconds":30,"updatedAt":"2026-11-20T10:10:00.000Z","finishedAt":null},
             "remainingSeconds":\(remaining)}
            """.data(using: .utf8)!
            return try CodableHelper.jsonDecoder.decode(V2ContinueItem.self, from: json)
        }
        let known = try item("600", "450")
        let updatedAt = known.checkpoint.updatedAt

        let fresh = HistoryRepository.mergeContinue(existing: nil, item: known)
        XCTAssertEqual(fresh.catNum, "01")
        XCTAssertEqual(fresh.speaker, "S")
        XCTAssertEqual(fresh.timestamp, updatedAt)
        XCTAssertEqual(fresh.totalDurationSeconds, 600)
        XCTAssertEqual(fresh.positionMs, 150_000)
        XCTAssertTrue(HistoryRepository.hasPosition(known))

        // The account's position wins over the iPhone's; the newer listen time is kept.
        let later = updatedAt.addingTimeInterval(1)
        let local = PersistenceManager.RecentlyListened(catNum: "01", title: "Local title", speaker: "S", imageUrl: "",
                                                        positionMs: 5_000, trackIndex: 0, totalDurationSeconds: 600, timestamp: later)
        let merged = HistoryRepository.mergeContinue(existing: local, item: known)
        XCTAssertEqual(merged.positionMs, 150_000)
        XCTAssertEqual(merged.timestamp, later)
        XCTAssertEqual(merged.title, "Local title")

        // Length or time left unknown: the iPhone's position stays until the talk is looked up.
        let unknown = try item("null", "null")
        XCTAssertFalse(HistoryRepository.hasPosition(unknown))
        XCTAssertEqual(HistoryRepository.mergeContinue(existing: local, item: unknown).positionMs, 5_000)
        XCTAssertEqual(HistoryRepository.mergeContinue(existing: local, item: unknown).totalDurationSeconds, 600)
        XCTAssertFalse(HistoryRepository.hasPosition(try item("600", "null")))
    }

    func testBrowseCategoriesAreSangharakshitaThenYears() {
        let cats = TalkRepository.browseCategories(currentYear: 2026)
        XCTAssertEqual(cats.first?.type, .sangharakshita)
        XCTAssertEqual(cats[1].name, "2026")
        XCTAssertEqual(cats.last?.name, "2010")
        XCTAssertTrue(cats[1].browseUrl.hasSuffix("/browse?y=2026"))
    }
}
