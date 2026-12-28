import SwiftUI

/// Podcast search: episodes of either podcast for `query` ("" = nothing searched yet).
struct PodcastResults {
    var query = ""
    var items: [PodcastEpisode] = []
    var isLoading = false
    var error: String?
}

/// The Podcasts chip of Search: the title with "n found", then loading, an error with Retry,
/// the hint while the term is too short, "No podcast episodes", or the episodes. A row plays
/// the episode (its circle too); it can then be opened full screen from the Now Playing bar.
struct PodcastSearchResults: View {
    let results: PodcastResults
    /// What is in the search field.
    let term: String
    let onRetry: () -> Void
    /// Plays the episode, or pauses / resumes the one playing; given its player id (`PodcastRules.talkId`).
    let onPlay: (String) -> Void
    @ObservedObject private var player = AudioPlayer.shared

    private var termTooShort: Bool { term.trimmingCharacters(in: .whitespaces).count < 3 }

    var body: some View {
        title
        if results.isLoading && results.items.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        } else if let message = results.error {
            VStack(spacing: 8) {
                Text(message).foregroundStyle(.secondary)
                Button("Retry", action: onRetry)
            }
            .frame(maxWidth: .infinity).padding(.top, 40)
        } else if termTooShort {
            Text("Type a word or phrase to search The FBA Podcast and Dharmabytes.")
                .font(.subheadline).foregroundStyle(FbaColors.meta)
                .padding(.horizontal, FbaDimens.margin).padding(.vertical, 12)
        } else if !results.query.isEmpty && results.items.isEmpty {
            Text(verbatim: "No podcast episodes for \"\(results.query)\"")
                .foregroundStyle(FbaColors.meta).frame(maxWidth: .infinity).padding(.top, 40)
        } else {
            ForEach(results.items) { item in row(item) }
        }
    }

    private var title: some View {
        HStack {
            Text("Podcasts").font(.title3.weight(.bold)).foregroundStyle(FbaColors.black)
            Spacer()
            if !results.items.isEmpty {
                Text(verbatim: "\(results.items.count) found").font(.footnote).foregroundStyle(FbaColors.meta)
            }
        }
        .padding(.horizontal, FbaDimens.margin).padding(.top, 6).padding(.bottom, 4)
    }

    private func row(_ episode: PodcastEpisode) -> some View {
        let id = PodcastRules.talkId(episode.id)
        let meta = PodcastRules.metaLine(speaker: episode.speaker, publishedAt: episode.publishedAt,
                                         length: ListRules.lengthLabel(episode.durationSeconds),
                                         currentYear: Calendar.current.component(.year, from: Date()))
        return VStack(spacing: 0) {
            CompactTalkRow(title: episode.title, meta: meta, imageUrl: episode.imageUrl,
                           onClick: { onPlay(id) },
                           onPlay: { onPlay(id) },
                           isCurrent: player.activeCatNum == id,
                           isPlaying: player.isPlaying,
                           description: PodcastRules.rowDescription(episode.description))
            FbaColors.divider.frame(height: 1)
        }
        .padding(.horizontal, FbaDimens.margin)
    }
}
