import Foundation

/// Two-way sync of listening history with the FBA account (`/api/v2/me`): the
/// per-user history and a per-talk resume position ("checkpoint"). Best-effort
/// and silent — the local store stays the source of truth offline.
/// Mirrors Android's HistoryRepository.
@MainActor
final class HistoryRepository {
    static let shared = HistoryRepository()

    private let auth = AuthRepository.shared
    private let persistence = PersistenceManager.shared

    /// The account's history rows merged with what this iPhone already knows: a new
    /// talk is added, and the newer listen time wins. Pure; unit-tested.
    nonisolated static func merge(local: [PersistenceManager.RecentlyListened], items: [V2HistoryItem]) -> [PersistenceManager.RecentlyListened] {
        var out = local
        for item in items {
            let catNum = item.talk.id
            if let idx = out.firstIndex(where: { $0.catNum == catNum }) {
                // Finished on the account and not played on this iPhone since: it leaves
                // Continue listening here too. (Checked before the listen time is updated.)
                let finishedHere = item.checkpoint?.finishedAt.map { out[idx].timestamp <= $0 } ?? false
                if item.lastListenedAt > out[idx].timestamp { out[idx].timestamp = item.lastListenedAt }
                if out[idx].totalDurationSeconds == 0 { out[idx].totalDurationSeconds = item.talk.durationSeconds ?? 0 }
                if finishedHere, out[idx].totalDurationSeconds > 0 {
                    out[idx].positionMs = Int64(out[idx].totalDurationSeconds) * 1000
                }
            } else {
                out.append(PersistenceManager.RecentlyListened(
                    catNum: catNum, title: item.talk.title,
                    speaker: item.talk.subtitle ?? item.talk.speaker ?? "",
                    imageUrl: item.talk.image ?? "",
                    positionMs: item.checkpoint?.finishedAt != nil ? Int64(item.talk.durationSeconds ?? 0) * 1000 : 0,
                    trackIndex: 0, totalDurationSeconds: item.talk.durationSeconds ?? 0,
                    timestamp: item.lastListenedAt
                ))
            }
        }
        return out
    }

    /// Merge the account's history into Recently listened: talks not yet known
    /// locally are added, timestamps take the newer of the two, and positions
    /// come from the account's checkpoints (which always win when signed in).
    func syncFromServer(maxItems: Int = 30) async {
        guard auth.isLoggedIn else { return }
        guard let items = try? await MeAPI.listHistory(view: .recent, page: 1, pageSize: maxItems).items else { return }
        var local = Self.merge(local: persistence.getRecentlyListened(), items: items)
        // A position is a chapter + seconds; turning it into a place in the whole talk
        // needs the chapter lengths, so talks with a saved position are fetched.
        let withPosition = items.filter { $0.checkpoint != nil && $0.checkpoint?.finishedAt == nil }.map(\.talk.id)
        let positions = await withTaskGroup(of: (String, Int64, Int, Int)?.self) { group in
            for catNum in Set(withPosition) {
                group.addTask { await Self.checkpointPosition(catNum) }
            }
            var out: [String: (Int64, Int, Int)] = [:]
            for await r in group { if let r { out[r.0] = (r.1, r.2, r.3) } }
            return out
        }
        for (i, entry) in local.enumerated() {
            if let p = positions[entry.catNum] {
                local[i].positionMs = p.0
                local[i].trackIndex = p.1
                local[i].totalDurationSeconds = p.2
            }
        }
        persistence.replaceRecentlyListened(local.sorted { $0.timestamp > $1.timestamp })
    }

    /// (catNum, cumulative position ms, track index, total seconds) from the talk's checkpoint.
    private static func checkpointPosition(_ catNum: String) async -> (String, Int64, Int, Int)? {
        guard let talk = await TalkRepository.shared.getTalkDetail(catNum, forceRefresh: true) else { return nil }
        let total = PlaybackMath.totalDurationSeconds(talkDurationSeconds: talk.durationSeconds, tracks: talk.tracks, playerDurationMs: 0)
        guard let cp = talk.checkpoint else { return (catNum, 0, 0, total) }
        let trackIndex = max(talk.tracks.firstIndex { $0.trackId == cp.trackId } ?? 0, 0)
        let pos = PlaybackMath.cumulativePositionMs(tracks: talk.tracks, trackIndex: trackIndex, positionInTrackMs: Int64(cp.timeSeconds) * 1000)
        return (catNum, pos, trackIndex, total)
    }

    /// Record a play on the account, so the website's history shows app listens.
    func recordStreamStart(_ catNum: String) async {
        guard auth.isLoggedIn else { return }
        try? await MeAPI.recordListen(v2ListenRequest: V2ListenRequest(catNum: catNum, action: .streamstart, listenedAt: Date()))
    }

    /// Save the resume position on the account. `finished` marks the talk as played to the end.
    func postCheckpoint(catNum: String, trackId: String, positionSeconds: Int, finished: Bool = false) async {
        guard auth.isLoggedIn, !trackId.isEmpty else { return }
        _ = try? await MeAPI.saveCheckpoint(catNum: catNum, v2CheckpointUpdate: V2CheckpointUpdate(
            trackId: trackId, timeSeconds: positionSeconds, finished: finished, clientUpdatedAt: Date()))
    }

    /// Tell the account a talk is finished (the Continue listening swipe, or playing to the
    /// end), so it leaves Continue listening on every device. The position sent is the end
    /// of the last chapter, because a checkpoint needs a real chapter id.
    func markFinished(_ catNum: String) async {
        guard auth.isLoggedIn,
              let last = await TalkRepository.shared.getTalkDetail(catNum)?.tracks.last(where: { !$0.trackId.isEmpty }) else { return }
        await postCheckpoint(catNum: catNum, trackId: last.trackId, positionSeconds: max(last.durationSeconds, 0), finished: true)
    }

    /// Remove everything the account remembers about listening: the history and every saved position.
    func clearAccountHistory() async {
        guard auth.isLoggedIn else { return }
        try? await MeAPI.clearHistory()
        try? await MeAPI.clearCheckpoints()
    }
}
