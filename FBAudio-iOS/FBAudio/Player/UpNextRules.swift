import Foundation

/// Pure rules for the Up next sheet shown when a talk finishes (SPEC "Up next (talk finished)").
/// Mirrors Android `UpNextRules`.
enum UpNextRules {
    /// With "Play the next talk automatically" on, the next talk starts this long after one ends.
    static let countdownSeconds = 10
    /// The support box shows on every third finished talk, so it stays warm rather than nagging.
    static let supportEvery = 3
    /// ... and never within three days of the listener tapping Support there.
    static let supportQuietMs: Int64 = 3 * 24 * 60 * 60 * 1000

    struct Pick: Equatable {
        let next: SearchResult
        let more: [SearchResult]
    }

    /// What plays next after `current`: the following talk of its series when it is in one,
    /// otherwise the first related talk. `Pick.more` is up to two further related talks.
    /// Nil when there is nothing to offer.
    static func pick(current: String, series: [SearchResult], related: [SearchResult]) -> Pick? {
        var seen = Set<String>()
        var talks: [SearchResult] = []
        for item in related where item.isTalk && item.catNum != current {
            if seen.insert(item.catNum).inserted { talks.append(item) }
        }
        var nextInSeries: SearchResult?
        if let at = series.firstIndex(where: { $0.catNum == current }) {
            nextInSeries = series.dropFirst(at + 1).first(where: { $0.isTalk })
        }
        guard let next = nextInSeries ?? talks.first else { return nil }
        let more = talks.filter { $0.catNum != next.catNum }.prefix(2)
        return Pick(next: next, more: Array(more))
    }

    /// "Starting in 10 seconds"; nil when the next talk will not start by itself.
    static func countdownLabel(_ secondsLeft: Int?) -> String? {
        guard let seconds = secondsLeft, seconds >= 0 else { return nil }
        return seconds == 1 ? "Starting in 1 second" : "Starting in \(seconds) seconds"
    }

    /// Whether to show "Did this talk help you?" after the `finishedCount`th finished talk.
    static func showSupport(finishedCount: Int, lastSupportTapMs: Int64, nowMs: Int64) -> Bool {
        guard finishedCount > 0, finishedCount % supportEvery == 0 else { return false }
        return lastSupportTapMs <= 0 || nowMs - lastSupportTapMs >= supportQuietMs
    }
}
