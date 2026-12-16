import Foundation

/// FBA's anonymous usage counts: an install, one "in use this month" per calendar month,
/// and one play per talk listened to for 30 seconds. Events wait in a queue on the iPhone
/// and are sent to `POST /usage` when there is a connection. Each event has its own random
/// id and nothing else: no device id, no account. The rules are in `UsageRules`.
/// Mirrors Android's `UsageTracker`.
///
/// This posts with its own request instead of the generated `UsageAPI` for two reasons:
/// the generated model sends `at` as a UTC `Date`, but the server counts in the phone's own
/// month and needs the local time with its offset; and the generated client would attach
/// the sign-in token, which these counts must never carry.
actor UsageTracker {
    static let shared = UsageTracker()

    private let defaults = UserDefaults.standard
    private var counter = PlayCounter()
    private var sending = false

    private enum Key {
        static let install = "usage_install_sent"
        static let month = "usage_month_sent"
        static let queue = "usage_queue"
        static let counted = "usage_counted_talks"
    }

    /// The app is in use: count the install and this month if they haven't been, then send.
    func appActive() async {
        noteActive(Date())
        await flush()
    }

    /// `seconds` more of `catNum` was listened to (wall-clock, while playing).
    func listened(catNum: String, seconds: TimeInterval) async {
        // The counts are of FBA's talks: podcast episodes are counted by the podcast host.
        if PodcastRules.isEpisode(catNum) { return }
        guard counter.listened(catNum: catNum, elapsed: seconds, alreadyCounted: counted().contains(catNum)) else { return }
        let now = Date()
        noteActive(now)   // playing from the lock screen also means the app is in use
        saveCounted(UsageRules.rememberCounted(counted(), catNum))
        enqueue(UsageRules.play, now, catNum)
        await flush()
    }

    /// `catNum` was played to the end (or marked finished), so the next listen counts again.
    func finished(catNum: String) {
        if PodcastRules.isEpisode(catNum) { return }
        counter.finished(catNum: catNum)
        saveCounted(counted().filter { $0 != catNum })
    }

    private func noteActive(_ now: Date) {
        let month = UsageRules.monthKey(now)
        let kinds = UsageRules.launchKinds(installSent: defaults.bool(forKey: Key.install),
                                           lastMonthSent: defaults.string(forKey: Key.month),
                                           thisMonth: month)
        guard !kinds.isEmpty else { return }
        for kind in kinds { enqueue(kind, now, nil) }
        defaults.set(true, forKey: Key.install)
        defaults.set(month, forKey: Key.month)
    }

    private func enqueue(_ kind: String, _ now: Date, _ catNum: String?) {
        let event = QueuedUsage(id: UUID().uuidString, kind: kind, at: UsageRules.timestamp(now), catNum: catNum)
        saveQueue(UsageRules.prune(queue() + [event], now: now))
    }

    /// Sends what is waiting, 100 at a time. Anything not accepted stays for the next attempt.
    private func flush() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        while true {
            let batch = Array(queue().prefix(UsageRules.batchSize))
            guard !batch.isEmpty, let status = await send(batch), UsageRules.dropAfter(httpStatus: status) else { return }
            let sent = Set(batch.map(\.id))
            saveQueue(queue().filter { !sent.contains($0.id) })
        }
    }

    private struct Batch: Encodable { let events: [QueuedUsage] }

    /// The HTTP status, or nil when the request never got an answer.
    private func send(_ batch: [QueuedUsage]) async -> Int? {
        guard let url = URL(string: ApiConfig.baseURL + "/usage"),
              let body = try? JSONEncoder().encode(Batch(events: batch)) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // The app's two identifying headers only. No Authorization: never tied to an account.
        for (name, value) in ApiConfig.appHeaders { request.setValue(value, forHTTPHeaderField: name) }
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }

    private func queue() -> [QueuedUsage] {
        guard let data = defaults.data(forKey: Key.queue) else { return [] }
        return (try? JSONDecoder().decode([QueuedUsage].self, from: data)) ?? []
    }

    private func saveQueue(_ queue: [QueuedUsage]) {
        defaults.set(try? JSONEncoder().encode(queue), forKey: Key.queue)
    }

    private func counted() -> [String] { defaults.stringArray(forKey: Key.counted) ?? [] }
    private func saveCounted(_ counted: [String]) { defaults.set(counted, forKey: Key.counted) }
}
