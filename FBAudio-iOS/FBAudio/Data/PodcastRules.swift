import Foundation

/// Pure rules for the podcasts (The FBA Podcast, Dharmabytes): how an episode is addressed as
/// something the player can play, and how its date, line of details and description read.
/// Mirrors Android `PodcastRules`.
enum PodcastRules {
    /// Episodes play through the same player as talks, under an id of their own ("pod:43712384")
    /// so they are never mistaken for a catalogue number: nothing about them is sent to the
    /// account's history or to the usage counts, which are about FBA's talks.
    static let prefix = "pod:"

    static func talkId(_ episodeId: String) -> String { prefix + episodeId }

    static func isEpisode(_ catNum: String) -> Bool { catNum.hasPrefix(prefix) }

    static func episodeId(_ catNum: String) -> String {
        isEpisode(catNum) ? String(catNum.dropFirst(prefix.count)) : catNum
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The number written by `characters`, when every one of them is a digit 0 to 9.
    private static func number(_ characters: ArraySlice<Character>) -> Int? {
        guard !characters.isEmpty, characters.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        return Int(String(characters))
    }

    /// "31 Oct" for this year's episodes, "5 Jul 2021" for older ones; "" when `iso` is not a date
    /// (it must start "yyyy-MM-dd").
    static func dateLabel(_ iso: String, currentYear: Int) -> String {
        let c = Array(iso.prefix(10))
        guard c.count == 10, c[4] == "-", c[7] == "-",
              let year = number(c[0..<4]), let month = number(c[5..<7]), let day = number(c[8..<10]),
              month >= 1, month <= months.count else { return "" }
        let label = "\(day) \(months[month - 1])"
        return year == currentYear ? label : label + " " + String(c[0..<4])
    }

    /// "Shraddhasiddhi · 31 Oct · 58 min", leaving out what is not known.
    static func metaLine(speaker: String, publishedAt: String, length: String?, currentYear: Int) -> String {
        [speaker.trimmingCharacters(in: .whitespacesAndNewlines), dateLabel(publishedAt, currentYear: currentYear), length ?? ""]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: " · ")
    }

    private static let promo = ["help us keep fba podcasts free", "subscribe to the fba podcast", "subscribe to dharmabytes",
                                "apple podcasts | spotify", "follow free buddhist audio"]

    /// An episode's description without the feed's standing paragraphs (donate, subscribe, the
    /// service links). Paragraphs are separated by a blank line.
    static func cleanDescription(_ text: String) -> String {
        var paragraphs: [String] = []
        var current: [String] = []
        // The extra blank line at the end closes the last paragraph.
        for line in text.components(separatedBy: "\n") + [""] {
            if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                current.append(line)
                continue
            }
            let paragraph = current.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            current = []
            if paragraph.isEmpty { continue }
            let lower = paragraph.lowercased()
            if promo.contains(where: { lower.hasPrefix($0) }) { continue }
            paragraphs.append(paragraph)
        }
        return paragraphs.joined(separator: "\n\n")
    }

    /// The two lines of description under a search result: the cleaned text run together, without line breaks.
    static func rowDescription(_ text: String) -> String {
        cleanDescription(text).components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// FBA's podcasts page: what Share and Copy link give for an episode (episodes have no talk page on the site).
    static let podcastsUrl = "https://www.freebuddhistaudio.com/community/podcasts"

    /// The link to share for something playing: the talk's page, or the podcasts page for an episode.
    static func shareUrl(_ catNum: String) -> String {
        if isEpisode(catNum) { return podcastsUrl }
        let num = catNum.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "https://www.freebuddhistaudio.com/audio/details?num=" + num
    }

    /// How many of the latest episodes an Explore row shows after the cover.
    static let exploreEpisodes = 8

    /// Episodes in one page of a podcast's list: a shorter page is the last one.
    static let pageSize = 24
}
