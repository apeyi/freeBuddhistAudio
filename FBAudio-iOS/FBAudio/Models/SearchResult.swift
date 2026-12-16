import Foundation

struct SearchResult: Identifiable, Equatable, Codable {
    let catNum: String
    let title: String
    let speaker: String
    let imageUrl: String
    let path: String
    let year: Int
    /// Centre / place the talk was recorded at (used by the language filter).
    let centre: String
    let omOnly: Bool
    /// Length of the talk, or of a whole series; 0 when FBA does not know it.
    let durationSeconds: Int
    /// Talks in a series, collection, speaker, place or year; 0 when not given.
    let talkCount: Int
    /// The speaker's slug (talks and series), for links to the speaker's page.
    let speakerSlug: String

    // Includes the path: series and talk numbers are separate namespaces on FBA,
    // so two results can legitimately share a catNum (duplicate ids break ForEach).
    var id: String { "\(path)|\(catNum)" }

    var isSeries: Bool { path.contains("/series/") }
    /// Speaker / place / year / genre entries link to a browse listing, not a talk.
    var isBrowseLink: Bool { path.contains("/browse") }
    /// Curated `/collection/<slug>` pages (themes, collections).
    var isCollection: Bool { path.contains("/collection/") }
    var isTalk: Bool { !isSeries && !isBrowseLink && !isCollection }

    init(catNum: String, title: String = "", speaker: String = "",
         imageUrl: String = "", path: String = "", year: Int = 0,
         centre: String = "", omOnly: Bool = false,
         durationSeconds: Int = 0, talkCount: Int = 0, speakerSlug: String = "") {
        self.catNum = catNum
        self.title = title
        self.speaker = speaker
        self.imageUrl = imageUrl
        self.path = path
        self.year = year
        self.centre = centre
        self.omOnly = omOnly
        self.durationSeconds = durationSeconds
        self.talkCount = talkCount
        self.speakerSlug = speakerSlug
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        catNum = try c.decode(String.self, forKey: .catNum)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        speaker = try c.decodeIfPresent(String.self, forKey: .speaker) ?? ""
        imageUrl = try c.decodeIfPresent(String.self, forKey: .imageUrl) ?? ""
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        year = try c.decodeIfPresent(Int.self, forKey: .year) ?? 0
        centre = try c.decodeIfPresent(String.self, forKey: .centre) ?? ""
        omOnly = try c.decodeIfPresent(Bool.self, forKey: .omOnly) ?? false
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 0
        talkCount = try c.decodeIfPresent(Int.self, forKey: .talkCount) ?? 0
        speakerSlug = try c.decodeIfPresent(String.self, forKey: .speakerSlug) ?? ""
    }
}
