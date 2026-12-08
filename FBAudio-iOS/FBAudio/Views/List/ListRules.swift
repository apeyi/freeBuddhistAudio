import Foundation

/// Pure rules for list and series pages: lengths, sort chips, speaker lines.
/// Mirrors Android `ListRules`.
enum ListRules {

    /// Series shown on the "More series" tab before "See all series by ...".
    static let moreSeriesShown = 8

    /// "59 min", "90 min", "8 hr 14 min" (as on talk pages); nil when the length is not known.
    static func lengthLabel(_ seconds: Int) -> String? {
        seconds < 30 ? nil : TalkProgress.lengthLabel(seconds)
    }

    /// "7 talks", "1 talk".
    static func talksLabel(_ count: Int) -> String { count == 1 ? "1 talk" : "\(count) talks" }

    /// The sort chips a list offers, in order; empty when the list cannot be sorted.
    static func sortOptions(_ source: ContentSource?) -> [ListSort] {
        guard let source else { return [] }
        switch source {
        case .namedCollection:
            return ListSort.allCases
        case .browse(let path):
            switch browseKey(path) {
            // One speaker's talks: sorting by speaker would do nothing.
            case "s": return [.title, .newest, .oldest]
            case "p", "th", "genre", "lang": return ListSort.allCases
            default: return []
            }
        case .apiCollection, .series:
            return []
        }
    }

    /// The chip selected when a list opens: A to Z, except a language's talks (newest first).
    static func defaultSort(_ source: ContentSource?) -> ListSort? {
        guard let source, !sortOptions(source).isEmpty else { return nil }
        if case .browse(let path) = source, browseKey(path) == "lang" { return .newest }
        return .title
    }

    /// Which kind of browse listing a path is: "s", "p", "th", "genre", "lang", "y", "cat" or "".
    static func browseKey(_ path: String) -> String {
        for key in ["s", "p", "th", "genre", "lang", "y", "cat"] {
            if let value = ContentSource.queryValue(key, in: path), !value.isEmpty { return key }
        }
        return ""
    }

    /// Names shown under a series title: up to three, each its own link; four or more read "Various".
    static func seriesSpeakers(_ names: [String]) -> [String] {
        let clean = distinctNames(names)
        return clean.count > 3 ? ["Various"] : clean
    }

    /// The "More series" tab's name: "More like this" when a series has several speakers.
    static func moreSeriesTab(_ speakers: [String]) -> String {
        distinctNames(speakers).count > 1 ? "More like this" : "More series"
    }

    /// Length of a whole series, from its talks; 0 when any length is unknown.
    static func seriesSeconds(_ items: [SearchResult]) -> Int {
        guard !items.isEmpty, items.allSatisfy({ $0.durationSeconds > 0 }) else { return 0 }
        return items.reduce(0) { $0 + $1.durationSeconds }
    }

    /// Trimmed, non-empty names in their first-seen order, without repeats.
    private static func distinctNames(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
