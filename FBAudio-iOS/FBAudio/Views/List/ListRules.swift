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

    /// The count under a list's title, named after what it lists: "739 speakers", "39 series", "24 talks".
    static func countLabel(_ source: ContentSource?, _ count: Int) -> String {
        guard case .apiCollection(let type, _)? = source else { return talksLabel(count) }
        switch type {
        case "speakers": return count == 1 ? "1 speaker" : "\(count) speakers"
        case "places": return count == 1 ? "1 place" : "\(count) places"
        case "years": return count == 1 ? "1 year" : "\(count) years"
        case _ where type == "all_series" || type.hasPrefix("series"): return "\(count) series"
        default: return talksLabel(count)
        }
    }

    /// A series' download button: "Download", "2 of 7" while its talks arrive, then "Downloaded".
    static func seriesDownloadLabel(total: Int, done: Int, busy: Bool) -> String {
        if total > 0 && done >= total { return "Downloaded" }
        return busy ? "\(done) of \(total)" : "Download"
    }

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
            case "cat": return isAllSeries(source) ? ListSort.allCases : []
            default: return []
            }
        case .apiCollection:
            return isAllSeries(source) ? ListSort.allCases : []
        case .series:
            return []
        }
    }

    /// The list of every series, from a tile or from the menu (`/browse?cat=allSeries`).
    static func isAllSeries(_ source: ContentSource?) -> Bool {
        let type: String?
        switch source {
        case .apiCollection(let name, _)?: type = name
        case .browse(let path)?: type = ContentSource.queryValue("cat", in: path)
        default: type = nil
        }
        return type?.lowercased().replacingOccurrences(of: "_", with: "") == "allseries"
    }

    /// The whole list of series in the order of a chip. FBA's API only gives it A to Z, so the app
    /// sorts it: years as on the talk lists (series without a year last), speakers A to Z with
    /// unnamed ones last. Series that tie stay A to Z.
    static func sortSeries(_ aToZ: [SearchResult], by sort: ListSort) -> [SearchResult] {
        switch sort {
        case .title: return aToZ
        case .newest: return stableSorted(aToZ, key: { $0.year }, before: { $0 > $1 })
        case .oldest: return stableSorted(aToZ, key: { $0.year > 0 ? $0.year : Int.max }, before: { $0 < $1 })
        case .speaker:
            // Without accents and capitals; "1" puts the unnamed ones after every "0" name.
            return stableSorted(aToZ, key: { item -> String in
                let name = item.speaker.trimmingCharacters(in: .whitespacesAndNewlines)
                return (name.isEmpty ? "1" : "0") + name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            }, before: { $0 < $1 })
        }
    }

    /// Swift's own sort does not promise to keep the order of items that tie.
    private static func stableSorted<K: Equatable>(_ items: [SearchResult], key: (SearchResult) -> K,
                                                   before: (K, K) -> Bool) -> [SearchResult] {
        let keyed = items.enumerated().map { (offset: $0.offset, key: key($0.element), item: $0.element) }
        return keyed.sorted { $0.key == $1.key ? $0.offset < $1.offset : before($0.key, $1.key) }.map { $0.item }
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
