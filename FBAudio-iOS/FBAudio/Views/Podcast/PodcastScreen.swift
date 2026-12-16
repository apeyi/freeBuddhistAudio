import SwiftUI
import UIKit

/// Podcast page (v1.0 design): cover, PODCAST label, title and tagline; "Play latest episode" and
/// "Follow"; where else it can be followed; then the episodes, newest first, each with a play
/// circle. Episodes play in the Now Playing bar like talks. Mirrors Android `PodcastScreen`
/// and `PodcastViewModel`.
struct PodcastScreen: View {
    let slug: String

    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var settings = AppSettings.shared
    @State private var podcast: Podcast?
    @State private var episodes: [PodcastEpisode] = []
    @State private var isLoading = true
    @State private var isLoadingMore = false
    /// False once a page comes back short: there are no older episodes to ask for.
    @State private var canLoadMore = true
    @State private var error: String?
    @State private var pageNumber = 1
    @State private var showFollowSheet = false

    private var followed: Bool { settings.followedPodcasts.contains(slug) }
    private var year: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        Group {
            if let podcast {
                page(podcast)
            } else if isLoading {
                ProgressView()
            } else {
                VStack(spacing: 8) {
                    Text(error ?? "This podcast could not be loaded.").foregroundStyle(.secondary)
                    Button("Retry") { Task { await load() } }
                }
                .padding(.horizontal, FbaDimens.margin)
            }
        }
        .miniPlayerClearance()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Coming back to the page keeps the episodes already loaded.
            if podcast == nil { await load() }
        }
        .sheet(isPresented: $showFollowSheet) { followSheet }
    }

    @ViewBuilder
    private var followSheet: some View {
        if let podcast {
            PodcastFollowSheet(podcast: podcast)
                .fbaPageTheme(.hourly)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.light)
        }
    }

    private func page(_ podcast: Podcast) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PodcastHeader(podcast: podcast, canPlay: !episodes.isEmpty, followed: followed,
                              onPlayLatest: { playLatest() }, onFollow: { showFollowSheet = true })
                if let error, episodes.isEmpty {
                    VStack(spacing: 8) {
                        Text(error).foregroundStyle(.secondary)
                        Button("Retry") { Task { await load() } }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 24)
                }
                ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                    episodeRow(episode, cover: podcast.imageUrl)
                        // Older episodes load as the end of the list comes into view.
                        .onAppear { if index >= episodes.count - 6 { Task { await loadMore() } } }
                }
                if isLoadingMore { ProgressView().frame(maxWidth: .infinity).padding() }
            }
            .padding(.horizontal, FbaDimens.margin)
            .padding(.bottom, 24)
        }
    }

    private func episodeRow(_ episode: PodcastEpisode, cover: String) -> some View {
        let id = PodcastRules.talkId(episode.id)
        let meta = PodcastRules.metaLine(speaker: episode.speaker, publishedAt: episode.publishedAt,
                                         length: ListRules.lengthLabel(episode.durationSeconds), currentYear: year)
        return VStack(spacing: 0) {
            CompactTalkRow(title: episode.title, meta: meta,
                           imageUrl: episode.imageUrl.isEmpty ? cover : episode.imageUrl,
                           onClick: { player.playOrPauseById(id) },
                           onPlay: { player.playOrPauseById(id) },
                           isCurrent: player.activeCatNum == id,
                           isPlaying: player.isPlaying)
            FbaColors.divider.frame(height: 1)
        }
    }

    // MARK: - Actions

    private func playLatest() {
        guard let latest = episodes.first else { return }
        player.playById(PodcastRules.talkId(latest.id))
    }

    private func load() async {
        isLoading = true
        error = nil
        let repo = ContentRepository.shared
        let found = await repo.getPodcasts().first { $0.slug == slug }
        do {
            let first = try await repo.getEpisodes(slug)
            podcast = found
            episodes = first
            pageNumber = 1
            canLoadMore = first.count >= PodcastRules.pageSize
            error = found == nil ? "This podcast could not be loaded." : nil
        } catch {
            self.error = friendlyError(error)
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading, !isLoadingMore, canLoadMore else { return }
        isLoadingMore = true
        do {
            let more = try await ContentRepository.shared.getEpisodes(slug, page: pageNumber + 1)
            pageNumber += 1
            let known = Set(episodes.map { $0.id })
            episodes += more.filter { !known.contains($0.id) }
            canLoadMore = more.count >= PodcastRules.pageSize
        } catch {
            // Leave what is showing; scrolling to the end again retries.
        }
        isLoadingMore = false
    }
}

/// The top of the podcast page: cover, PODCAST label, title, tagline, the two buttons, where
/// else to follow, and the "Episodes" heading.
private struct PodcastHeader: View {
    let podcast: Podcast
    let canPlay: Bool
    let followed: Bool
    let onPlayLatest: () -> Void
    let onFollow: () -> Void
    @Environment(\.pageColors) private var page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleBlock.padding(.top, 8)
            buttons.padding(.top, 18)
            Text("Follow in Apple Podcasts, Spotify or YouTube, or by RSS. New episodes also appear here.")
                .font(.footnote).foregroundStyle(FbaColors.meta)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text("Episodes").font(.fbaSectionTitle).foregroundStyle(FbaColors.black)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 18).padding(.bottom, 4)
        }
    }

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 16) {
            Artwork(url: podcast.imageUrl)
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text("PODCAST").font(.footnote.weight(.semibold)).tracking(0.8).foregroundStyle(FbaColors.meta)
                Text(podcast.title).font(.title2.weight(.bold)).foregroundStyle(FbaColors.black)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !podcast.tagline.isEmpty {
                    Text(podcast.tagline).font(.subheadline).foregroundStyle(FbaColors.grey700)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if canPlay { FbaPrimaryButton(title: "Play latest episode", action: onPlayLatest) }
            Button(action: onFollow) {
                Text(followed ? "Following" : "Follow")
                    .font(.body.weight(.bold))
                    .foregroundStyle(page.deep)
                    .padding(.horizontal, 20)
                    .frame(minHeight: FbaDimens.buttonHeight)
                    .background(page.tint, in: RoundedRectangle(cornerRadius: FbaDimens.radiusButton))
                    .contentShape(RoundedRectangle(cornerRadius: FbaDimens.radiusButton))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Follow sheet: the other places to follow the podcast, Copy RSS link, and following in this app.
private struct PodcastFollowSheet: View {
    let podcast: Podcast

    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.pageColors) private var page
    @State private var copied = false

    /// "Dharmabytes", "FBA Podcast": the title as it reads after "Opens the".
    private var playlistName: String {
        podcast.title.hasPrefix("The ") ? String(podcast.title.dropFirst(4)) : podcast.title
    }

    private var followedBinding: Binding<Bool> {
        Binding(get: { settings.followedPodcasts.contains(podcast.slug) },
                set: { settings.setPodcastFollowed(podcast.slug, followed: $0) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heading.padding(.bottom, 12)
                FbaColors.divider.frame(height: 1)
                services
                followSwitch.padding(.top, 10)
            }
            .padding(.horizontal, FbaDimens.margin)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .background(FbaColors.white)
    }

    private var heading: some View {
        HStack(spacing: 14) {
            Artwork(url: podcast.imageUrl)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Follow \(podcast.title)").font(.headline).foregroundStyle(FbaColors.black)
                    .accessibilityAddTraits(.isHeader)
                if !podcast.tagline.isEmpty {
                    Text(podcast.tagline).font(.footnote).foregroundStyle(FbaColors.meta)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Done") { dismiss() }
                .font(.body.weight(.bold))
                .foregroundStyle(page.deep)
        }
    }

    @ViewBuilder
    private var services: some View {
        if !podcast.appleUrl.isEmpty {
            PodcastServiceRow(symbol: "antenna.radiowaves.left.and.right", title: "Apple Podcasts",
                              detail: "Opens Apple Podcasts") { open(podcast.appleUrl) }
        }
        if !podcast.spotifyUrl.isEmpty {
            PodcastServiceRow(symbol: "waveform", title: "Spotify", detail: "Opens Spotify") { open(podcast.spotifyUrl) }
        }
        if !podcast.youtubeUrl.isEmpty {
            PodcastServiceRow(symbol: "play.rectangle", title: "YouTube",
                              detail: "Opens the \(playlistName) playlist") { open(podcast.youtubeUrl) }
        }
        if !podcast.rssUrl.isEmpty {
            PodcastServiceRow(symbol: "dot.radiowaves.left.and.right", title: "Copy RSS link",
                              detail: copied ? "RSS link copied" : "For any other podcast app",
                              trailingSymbol: "doc.on.doc") { copyRss() }
        }
    }

    private var followSwitch: some View {
        Toggle(isOn: followedBinding) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Follow in this app").font(.callout).foregroundStyle(FbaColors.black)
                Text("New episodes appear first in Explore and on My FBA")
                    .font(.footnote).foregroundStyle(FbaColors.meta)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(page.deep)
    }

    private func open(_ link: String) {
        if let url = URL(string: link) { openURL(url) }
    }

    private func copyRss() {
        UIPasteboard.general.string = podcast.rssUrl
        copied = true
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            copied = false
        }
    }
}

/// One way to follow the podcast. Service logos are still to be supplied: a plain symbol in
/// the grey square until then.
private struct PodcastServiceRow: View {
    let symbol: String
    let title: String
    let detail: String
    var trailingSymbol = "arrow.up.right"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: symbol)
                        .font(.system(size: 16))
                        .foregroundStyle(FbaColors.grey700)
                        .frame(width: 32, height: 32)
                        .background(FbaColors.circle, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.callout).foregroundStyle(FbaColors.black)
                        Text(detail).font(.footnote).foregroundStyle(FbaColors.meta)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: trailingSymbol)
                        .font(.system(size: 16))
                        .foregroundStyle(FbaColors.meta)
                }
                .padding(.vertical, 12)
                FbaColors.divider.frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A podcast followed in this app, on My FBA: cover, title and "<latest episode> · 12 Dec".
/// The row opens the podcast page; the circle plays the latest episode.
struct FollowedPodcastRow: View {
    let row: PodcastRow
    let onPodcastClick: (String) -> Void
    @ObservedObject private var player = AudioPlayer.shared

    private var latestId: String? {
        row.episodes.first.map { PodcastRules.talkId($0.id) }
    }

    private var meta: String {
        guard let latest = row.episodes.first else { return row.podcast.tagline }
        let year = Calendar.current.component(.year, from: Date())
        return [latest.title, PodcastRules.dateLabel(latest.publishedAt, currentYear: year)]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var onPlay: (() -> Void)? {
        guard let id = latestId else { return nil }
        return { player.playOrPauseById(id) }
    }

    private var isCurrent: Bool {
        guard let id = latestId else { return false }
        return player.activeCatNum == id
    }

    var body: some View {
        CompactTalkRow(title: row.podcast.title, meta: meta, imageUrl: row.podcast.imageUrl,
                       onClick: { onPodcastClick(row.podcast.slug) },
                       onPlay: onPlay,
                       isCurrent: isCurrent,
                       isPlaying: player.isPlaying)
    }
}

extension AudioPlayer {
    /// Start a talk or podcast episode by its player id in the Now Playing bar. The one already
    /// loaded carries on from where it is.
    func playById(_ id: String) {
        if currentTalk?.catNum == id {
            if !isPlaying { play() }
            return
        }
        Task {
            if let talk = await TalkRepository.shared.getTalkDetailForPlayback(id) { self.playTalk(talk) }
        }
    }

    /// A row's play circle: the one already loaded plays or pauses, anything else starts.
    func playOrPauseById(_ id: String) {
        if currentTalk?.catNum == id {
            togglePlayPause()
            return
        }
        playById(id)
    }
}
