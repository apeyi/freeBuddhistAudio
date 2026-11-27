import Foundation

/// Thrown when a talk is for Order members and the listener isn't signed in as one.
struct OrderOnlyError: LocalizedError {
    var errorDescription: String? { "This talk is for Order members. Sign in with your Order account to listen." }
}

/// Pure mapping of the v2 talk onto the app's `Talk`; unit-tested in `V2TalkMapperTests`.
/// Mirrors Android's `V2TalkMapper`.
enum V2TalkMapper {
    private static let api = "https://www.freebuddhistaudio.com/api/v2"
    static let site = "https://www.freebuddhistaudio.com"

    /// A stable, non-empty marker meaning "this talk has a transcript". Fetching goes by catNum.
    static func transcriptUrl(_ catNum: String) -> String { "\(api)/talks/\(catNum)/transcript" }

    /// The catNum inside a `transcriptUrl` marker, or nil for anything else (e.g. an old website link).
    static func catNumFromTranscriptUrl(_ url: String) -> String? {
        guard let m = url.firstMatch(of: /\/api\/v2\/talks\/([^\/?#]+)\/transcript/) else { return nil }
        return String(m.1)
    }

    /// "https://www.freebuddhistaudio.com/browse?p=Adhisthana " → "/browse?p=adhisthana"
    static func normalizeBrowsePath(_ link: String) -> String {
        var l = link.trimmingCharacters(in: .whitespaces)
        if l.hasPrefix(site) { l = String(l.dropFirst(site.count)) }
        return l.lowercased()
    }

    static func toDomain(_ t: V2Talk) -> Talk {
        let tracks = t.tracks.sorted { $0.num < $1.num }.map { tr in
            Track(title: tr.title,
                  durationSeconds: tr.audio.durationSeconds ?? 0,
                  audioUrl: tr.audio.mp3,
                  trackId: tr.id,
                  remasterAudioUrl: tr.remaster?.mp3 ?? "",
                  remasterDurationSeconds: tr.remaster?.durationSeconds ?? 0)
        }
        let series = t.series.first
        // A finished talk starts again from the beginning, so its position isn't a resume point.
        let checkpoint: Checkpoint? = t.checkpoint.flatMap {
            $0.finishedAt == nil ? Checkpoint(trackId: $0.trackId, timeSeconds: $0.timeSeconds) : nil
        }
        return Talk(
            catNum: t.catNum,
            title: t.title,
            speaker: t.speaker.name,
            year: t.year ?? 0,
            genre: t.genres.first ?? "",
            durationSeconds: t.durationSeconds ?? tracks.reduce(0) { $0 + $1.durationSeconds },
            imageUrl: t.image ?? "",
            audioUrl: tracks.first?.audioUrl ?? "",
            description: t.blurbText,
            tracks: tracks,
            transcriptUrl: t.transcriptAvailable ? transcriptUrl(t.catNum) : "",
            series: series?.title ?? "",
            seriesHref: series.map { "/series/details?num=\($0.catNum)" } ?? "",
            omOnly: t.omOnly,
            checkpoint: checkpoint,
            bannerUrl: t.marqueeImage ?? "",
            speakerImageUrl: t.speaker.image ?? "",
            placeName: t.place?.name ?? "",
            placeSlug: t.place?.slug ?? "",
            extrasVersion: 1
        )
    }
}

/// A few talks have chapters with no length in FBA's data. Estimate those from the
/// audio file sizes, using a sibling chapter with a known length as the bitrate
/// reference, so progress and "time left" still add up.
enum TrackDurations {
    static func fillMissing(_ talk: Talk) async -> Talk {
        let missing = talk.tracks.indices.filter { talk.tracks[$0].durationSeconds <= 0 && !talk.tracks[$0].audioUrl.isEmpty }
        guard !missing.isEmpty,
              let reference = talk.tracks.filter({ $0.durationSeconds > 0 && !$0.audioUrl.isEmpty }).max(by: { $0.durationSeconds < $1.durationSeconds })
        else { return talk }
        let refBytes = await contentLength(reference.audioUrl)
        var tracks = talk.tracks
        await withTaskGroup(of: (Int, Int64).self) { group in
            for i in missing { group.addTask { (i, await contentLength(talk.tracks[i].audioUrl)) } }
            for await (i, bytes) in group {
                let seconds = PlaybackMath.estimateDurationSeconds(bytes: bytes, refBytes: refBytes, refSeconds: reference.durationSeconds)
                if seconds > 0 {
                    let t = tracks[i]
                    tracks[i] = Track(title: t.title, durationSeconds: seconds, audioUrl: t.audioUrl, trackId: t.trackId,
                                      remasterAudioUrl: t.remasterAudioUrl, remasterDurationSeconds: t.remasterDurationSeconds)
                }
            }
        }
        var copy = talk
        copy.tracks = tracks
        return copy
    }

    private static func contentLength(_ urlString: String) async -> Int64 {
        guard let url = URL(string: urlString) else { return -1 }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else { return -1 }
        return http.expectedContentLength
    }
}
