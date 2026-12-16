import SwiftUI

/// Podcast search: episodes of either podcast for `query` ("" = nothing searched yet).
struct PodcastResults {
    var query = ""
    var items: [SearchResult] = []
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
    let onPlay: (SearchResult) -> Void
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

    private func row(_ item: SearchResult) -> some View {
        VStack(spacing: 0) {
            CompactTalkRow(title: item.title, meta: Self.meta(item), imageUrl: item.imageUrl,
                           onClick: { onPlay(item) },
                           onPlay: { onPlay(item) },
                           isCurrent: player.activeCatNum == item.catNum,
                           isPlaying: player.isPlaying)
            FbaColors.divider.frame(height: 1)
        }
        .padding(.horizontal, FbaDimens.margin)
    }

    /// "Speaker · 2021 · 58 min", leaving out what is not known.
    static func meta(_ item: SearchResult) -> String {
        let speaker: String? = item.speaker.isEmpty ? nil : item.speaker
        let year: String? = item.year > 0 ? String(item.year) : nil
        return [speaker, year, ListRules.lengthLabel(item.durationSeconds)].compactMap { $0 }.joined(separator: " · ")
    }
}
