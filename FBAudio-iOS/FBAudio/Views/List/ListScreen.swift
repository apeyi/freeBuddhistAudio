import SwiftUI
import UIKit

/// A list of talks, series or index entries (v1.0 design): a grey label (PLACE, YEAR, SPEAKER,
/// COLLECTION), the title and talk count, sort chips where the list can be sorted, then compact
/// rows whose grey play circle plays the talk in the Now Playing bar. Collections add generated
/// artwork and, on a top-level collection, its sub-collections as tiles. Series get their own
/// page, built like a talk page, with "Talks (n) | More series" tabs.
/// Mirrors Android `ListScreen` and `ListViewModel`.
struct ListScreen: View {
    let source: ContentSource
    let initialTitle: String
    let onItemClick: (SearchResult) -> Void
    let onDonateClick: () -> Void
    var onSpeakerClick: (String) -> Void = { _ in }
    var onYearClick: (Int) -> Void = { _ in }

    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var downloadManager = DownloadManager.shared
    /// True while the talks of a series are being looked up for "Download".
    @State private var isQueueing = false
    @State private var descriptionExpanded = false
    @State private var page: ListPage?
    @State private var items: [SearchResult] = []
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var hasMore = false
    @State private var error: String?
    @State private var loadedLanguages: Set<String> = []
    @State private var saved: [String: SeriesProgress.Saved] = [:]
    @State private var showMore = false
    /// The sort chip picked on this page; nil = the list's own default order.
    @State private var chosenSort: ListSort?
    /// Series: Talks | More series. Top-level collections: the talks open from the "All ... talks" link.
    @State private var seriesTab = 0
    @State private var showAllTalks = false
    @State private var showAllSeries = false
    /// Series pages: the speaker's other series.
    @State private var moreSeries: [SearchResult] = []
    /// A sub-collection's position among its parent's tiles (-1 when not known), so its header matches its tile.
    @State private var indexInParent = -1

    private var sortOptions: [ListSort] { ListRules.sortOptions(source) }
    private var sort: ListSort? { chosenSort ?? ListRules.defaultSort(source) }
    private var children: [SearchResult] { page?.children ?? [] }
    private var hasMoreSeries: Bool { source.isSeries && !moreSeries.isEmpty }
    private var onMoreSeriesTab: Bool { hasMoreSeries && seriesTab == 1 }
    private var talksHidden: Bool { !children.isEmpty && !showAllTalks }
    /// The talk rows on show: none on the More series tab, or while a top-level collection shows its tiles.
    private var rows: [SearchResult] { onMoreSeriesTab || talksHidden ? [] : items }

    private var title: String { capitalizedFirst((page?.title.isEmpty == false ? page?.title : nil) ?? initialTitle) }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if let error {
                VStack(spacing: 8) {
                    Text(error).foregroundStyle(.secondary)
                    Button("Retry") { Task { await load() } }
                }
            } else {
                ScrollView {
                    Group {
                        // A series page is a tall header and a few rows. In a lazy stack its estimated height
                        // could keep changing at some scroll positions, and the app froze in layout.
                        if source.isSeries {
                            VStack(alignment: .leading, spacing: 0) { pageContent }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) { pageContent }
                        }
                    }
                    .padding(.horizontal, FbaDimens.margin)
                    .padding(.bottom, 24)
                }
                .fbaPageTheme(source.isSeries && page?.hasRemaster == true ? .remastered : .hourly)
            }
        }
        .miniPlayerClearance()
        .navigationTitle(source.isSeries ? title : "")
        .navigationBarTitleDisplayMode(.inline)
        // Also runs on the way back from a talk: only a list not loaded yet (or loaded for other
        // languages) is fetched then, so the listener keeps their place.
        .task {
            if page == nil || loadedLanguages != AppSettings.shared.talkLanguages { await load() }
            else if source.isSeries, let p = page { await loadMoreSeries(speakerSlug: p.speakerSlug, catNum: p.catNum) }
        }
        .onAppear(perform: loadSaved)
        .onChange(of: player.isPlaying) { _ in loadSaved() }
    }

    @ViewBuilder
    private var pageContent: some View {
        if source.isSeries {
            seriesHeader
            seriesTabs
        } else {
            listHeader
        }
        if onMoreSeriesTab { moreSeriesRows }
        if items.isEmpty && children.isEmpty {
            Text("No talks found").foregroundStyle(FbaColors.meta).padding(.vertical, 40)
        }
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
            // One view per item: a lazy stack can then count its rows without building them.
            VStack(spacing: 0) {
                if index > 0 { FbaColors.divider.frame(height: 1) }
                row(index, item)
            }
            .onAppear { if index >= items.count - 6 { Task { await loadMore() } } }
        }
        if isLoadingMore { ProgressView().frame(maxWidth: .infinity).padding() }
        SupportFbaButton(action: onDonateClick).padding(.top, 20)
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ index: Int, _ item: SearchResult) -> some View {
        let isTalk = !item.isSeries && !item.isCollection && !item.isBrowseLink
        let current = isTalk && player.activeCatNum == item.catNum
        if source.isSeries {
            let s = saved[item.catNum]
            let state = SeriesProgress.state(s)
            let oneSpeaker = Set(items.map(\.speaker)).count <= 1
            let parts: [String] = {
                var p = ["Talk \(index + 1)"]
                if !oneSpeaker && !item.speaker.isEmpty { p.append(item.speaker) }
                switch state {
                case .listened: p.append("Listened")
                case .inProgress:
                    if let s, let left = PlaybackMath.timeLeftLabel(max(s.totalSeconds - Int(s.positionMs / 1000), 0)) { p.append(left) }
                case .notStarted:
                    if let length = ListRules.lengthLabel(item.durationSeconds) { p.append(length) }
                }
                return p
            }()
            CompactTalkRow(title: item.title, meta: parts.joined(separator: " · "), imageUrl: item.imageUrl,
                           onClick: { onItemClick(item) }, onPlay: { play(item) },
                           isCurrent: current, isPlaying: player.isPlaying, listened: state == .listened,
                           thumbSize: CGSize(width: 84, height: 56))
        } else {
            CompactTalkRow(title: capitalizedFirst(item.title), meta: item.metaLine, imageUrl: item.imageUrl,
                           onClick: { onItemClick(item) }, onPlay: isTalk ? { play(item) } : nil,
                           isCurrent: current, isPlaying: player.isPlaying)
        }
    }

    /// The circle plays in the Now Playing bar; on the playing row it pauses / resumes.
    private func play(_ item: SearchResult) {
        if player.currentTalk?.catNum == item.catNum { player.togglePlayPause(); return }
        Task {
            if let talk = await TalkRepository.shared.getTalkDetailForPlayback(item.catNum) { player.playTalk(talk) }
        }
    }

    // MARK: - Headers

    private var label: String {
        switch source {
        case .series: return "SERIES"
        case .namedCollection: return "COLLECTION"
        case .browse(let path):
            if path.contains("p=") { return "PLACE" }
            if path.contains("y=") { return "YEAR" }
            if path.contains("s=") { return "SPEAKER" }
            if path.contains("th=") || path.contains("genre=") { return "THEME" }
            if path.contains("lang=") { return "LANGUAGE" }
            return ""
        case .apiCollection: return ""
        }
    }

    /// The collection's slug, on a collection page (its place in the rainbow).
    private var collectionSlug: String? {
        if case .namedCollection(let slug) = source, !slug.isEmpty { return slug }
        return nil
    }

    /// PLACE / YEAR / SPEAKER label, the title and the number of talks, then the sort chips.
    /// Collections add their generated artwork, the "In ..." link to the parent and, on a top-level
    /// collection, its sub-collections as tiles with the talks behind an "All ... talks" link.
    private var listHeader: some View {
        let total = page?.totalItems ?? 0
        let parentSlug = page?.parentSlug ?? ""
        let parentTitle = page?.parentTitle ?? ""
        let subCollections = children
        return VStack(alignment: .leading, spacing: 4) {
            if let slug = collectionSlug {
                collectionArtwork(slug).padding(.bottom, 12)
            }
            if !label.isEmpty {
                Text(label).font(.footnote.weight(.semibold)).tracking(0.8).foregroundStyle(FbaColors.meta)
            }
            Text(title).font(.title.weight(.bold)).foregroundStyle(FbaColors.black)
            if let d = page?.description, !d.isEmpty {
                Text(d).font(.subheadline).foregroundStyle(FbaColors.black).lineLimit(4).padding(.top, 2)
            }
            if !parentSlug.isEmpty && !parentTitle.isEmpty {
                Button {
                    onItemClick(SearchResult(catNum: parentSlug, title: parentTitle, path: "/collection/\(parentSlug)"))
                } label: {
                    Text("In \(parentTitle)").font(.subheadline).underline().foregroundStyle(FbaColors.meta)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
            }
            if !subCollections.isEmpty {
                Text(subCollections.count == 1 ? "1 collection" : "\(subCollections.count) collections")
                    .font(.subheadline).foregroundStyle(FbaColors.meta)
                childTiles.padding(.top, 10)
                if !showAllTalks && total > 0 {
                    ListPageLink(title: "All \(title) talks") { showAllTalks = true }
                        .padding(.top, 12)
                }
            }
            if total > 0 && (subCollections.isEmpty || showAllTalks) {
                Text(ListRules.countLabel(source, total)).font(.subheadline).foregroundStyle(FbaColors.meta)
                    .padding(.top, subCollections.isEmpty ? 0 : 14)
                if !sortOptions.isEmpty { sortChips.padding(.top, 2) }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    /// A top-level collection keeps its Home tile's colours; a sub-collection takes its tile's
    /// colours from the parent's page; the rest step through the rainbow from their slug. The icon
    /// is the tapped tile's.
    private func collectionArtwork(_ slug: String) -> some View {
        let home = TileArt.homeTileFor(slug)
        let asChild = indexInParent >= 0
        let start = TileArt.startFor(slug)
        let stepped = asChild
            ? TileArt.childColors(parentSlug: page?.parentSlug ?? "", index: indexInParent)
            : TileArt.rainbowAt(0, start: start)
        let colors = home?.colors ?? stepped
        let wash = home?.wash ?? TileArt.washAt(asChild ? indexInParent : start)
        return TileArtwork(colors: colors, icon: TileIcons.forHeader(slug), wash: wash)
            .frame(maxWidth: .infinity)
            .frame(height: 160)
            .clipShape(RoundedRectangle(cornerRadius: FbaDimens.radiusArtwork))
            .accessibilityHidden(true)
    }

    /// Sub-collections as two-column gradient tiles, stepping through the rainbow from this collection's place.
    private var childTiles: some View {
        let parentSlug = collectionSlug ?? ""
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                Button {
                    TileIcons.tapped(child.catNum, nil)   // these tiles carry no icon
                    onItemClick(child)
                } label: {
                    TileArtwork(colors: TileArt.childColors(parentSlug: parentSlug, index: index),
                                wash: TileArt.washAt(index), title: capitalizedFirst(child.title))
                        .frame(height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: FbaDimens.radiusTile))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(capitalizedFirst(child.title))
            }
        }
    }

    /// A to Z | Newest | Oldest | Speaker: picking one reloads the list from the first page.
    private var sortChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sortOptions, id: \.self) { option in
                    FbaChip(label: option.label, selected: option == sort) { setSort(option) }
                }
            }
        }
    }

    // MARK: - Series

    /// Up to three speakers, each its own link; four or more read "Various" (no link).
    private var seriesSpeakerNames: [String] {
        let all = page?.speakers ?? []
        return ListRules.seriesSpeakers(all.isEmpty ? [page?.speaker ?? ""] : all)
    }

    /// "Talks (n) | More series" once the speaker's other series have loaded; else the plain heading.
    @ViewBuilder
    private var seriesTabs: some View {
        if hasMoreSeries {
            FbaTextTabs(titles: ["Talks (\(items.count))", ListRules.moreSeriesTab(page?.speakers ?? [])], selected: $seriesTab)
                .padding(.bottom, 6)
        } else {
            Text("Talks (\(items.count))").font(.title3.weight(.bold)).foregroundStyle(FbaColors.black)
                .padding(.top, 10)
                .padding(.bottom, 8)
        }
    }

    /// The speaker's other series: the first few, then "See all series by ..." shows the rest in place.
    @ViewBuilder
    private var moreSeriesRows: some View {
        let shown = showAllSeries ? moreSeries : Array(moreSeries.prefix(ListRules.moreSeriesShown))
        let speaker = page?.speaker ?? ""
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
            if index > 0 { FbaColors.divider.frame(height: 1) }
            CompactTalkRow(title: item.title, meta: moreSeriesMeta(item), imageUrl: item.imageUrl,
                           onClick: { onItemClick(item) }, thumbSize: CGSize(width: 84, height: 56))
        }
        if !showAllSeries && moreSeries.count > ListRules.moreSeriesShown {
            ListPageLink(title: "See all series by \(speaker)") { showAllSeries = true }
                .padding(.vertical, 14)
        }
    }

    /// "7 talks · 1967" under a series on the More series tab.
    private func moreSeriesMeta(_ item: SearchResult) -> String {
        var parts: [String] = []
        if item.talkCount > 0 { parts.append(ListRules.talksLabel(item.talkCount)) }
        if item.year > 0 { parts.append(String(item.year)) }
        return parts.joined(separator: " · ")
    }

    private var seriesHeader: some View {
        let resume = SeriesProgress.resume(members: items.map(\.catNum), saved: saved)
        let speakerCount = (page?.speakers ?? []).count
        let summaryParts: [String?] = [ListRules.talksLabel(items.count), ListRules.lengthLabel(ListRules.seriesSeconds(items))]
        let summary = summaryParts.compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 18) {
            Artwork(url: (page?.bannerUrl.isEmpty == false ? page?.bannerUrl : nil) ?? page?.imageUrl, aspect: 362.0 / 240.0)
                .frame(maxWidth: .infinity).frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: FbaDimens.radiusArtwork))
            VStack(alignment: .leading, spacing: 6) {
                Text("SERIES").font(.footnote.weight(.semibold)).tracking(0.8).foregroundStyle(FbaColors.meta)
                Text(title).font(.title2.weight(.bold)).foregroundStyle(FbaColors.black)
                ForEach(seriesSpeakerNames, id: \.self) { name in
                    if name != "Various" || speakerCount <= 1 {
                        Button { onSpeakerClick(name) } label: {
                            Text(name).font(.headline.weight(.medium)).underline().foregroundStyle(FbaColors.nearBlack)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(name).font(.headline.weight(.medium)).foregroundStyle(FbaColors.nearBlack)
                    }
                }
                HStack(spacing: 0) {
                    Text(summary)
                    if let year = page?.year, year > 0 {
                        Text(" · ")
                        Button { onYearClick(year) } label: { Text(String(year)).underline() }.buttonStyle(.plain)
                    }
                }
                .font(.subheadline).foregroundStyle(FbaColors.meta)
            }
            VStack(spacing: 10) {
                if let playing = playingIndex {
                    FbaPrimaryButton(title: "Pause Talk \(playing + 1)", systemImage: "pause.fill") { play(items[playing]) }
                } else if let resume, items.indices.contains(resume.index) {
                    FbaPrimaryButton(title: "Resume Talk \(resume.index + 1)", systemImage: "play.fill") { play(items[resume.index]) }
                    VStack(spacing: 2) {
                        Text([items[resume.index].title, resume.remainingSeconds.flatMap(PlaybackMath.timeLeftLabel)]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(FbaColors.meta).lineLimit(1)
                        Button("Play from the start") { if let first = items.first { play(first) } }
                            .font(.subheadline.weight(.medium)).foregroundStyle(FbaColors.nearBlack).underline()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    FbaPrimaryButton(title: "Play all", systemImage: "play.fill") { if let first = items.first { play(first) } }
                }
                HStack(alignment: .top) {
                    downloadTool
                    Spacer(minLength: 0)
                    SeriesDonateTool(action: onDonateClick)
                    Spacer(minLength: 0)
                    ShareLink(item: seriesURL, subject: Text(title)) {
                        VStack(spacing: 6) {
                            ToolIcon(systemImage: "square.and.arrow.up", tint: FbaColors.black)
                                .frame(width: FbaDimens.toolCircle, height: FbaDimens.toolCircle)
                                .background(FbaColors.circle, in: Circle())
                            Text("Share").font(.caption.weight(.medium)).foregroundStyle(Color(hex: 0x3D3D3D))
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                    ToolCircle("More", systemImage: "ellipsis", accessibilityText: "More options") { showMore = true }
                        .confirmationDialog(title, isPresented: $showMore) {
                            Button("Copy link") { UIPasteboard.general.string = seriesURL.absoluteString }
                            if let speaker = page?.speaker, !speaker.isEmpty { Button("Go to speaker") { onSpeakerClick(speaker) } }
                            Button("Cancel", role: .cancel) {}
                        }
                }
                .padding(.top, 4)
            }
            if let d = page?.description, !d.isEmpty {
                Text(d).font(.body).lineSpacing(4).foregroundStyle(FbaColors.black)
                    .lineLimit(descriptionExpanded ? nil : 6)
                // About six lines on a phone; a shorter text is all in view anyway.
                if d.count > 260 {
                    ListPageLink(title: descriptionExpanded ? "Show less" : "Read more") { descriptionExpanded.toggle() }
                        .padding(.top, -10)
                }
            }
        }
        .padding(.bottom, 8)
    }

    private var seriesURL: URL {
        var c = URLComponents(string: "https://www.freebuddhistaudio.com/series/details")!
        c.queryItems = [URLQueryItem(name: "num", value: page?.catNum ?? "")]
        return c.url!
    }

    /// The talk of this series that is playing now.
    private var playingIndex: Int? {
        player.isPlaying ? items.firstIndex { $0.catNum == player.currentTalk?.catNum } : nil
    }

    private var downloadTool: some View {
        let mine = items.compactMap { downloadManager.downloads[$0.catNum] }.filter { !$0.transcriptOnly }
        let busy = isQueueing || mine.contains { $0.status == .pending || $0.status == .downloading }
        let label = ListRules.seriesDownloadLabel(total: items.count, done: mine.filter { $0.status == .complete }.count, busy: busy)
        let all = label == "Downloaded"
        return ToolCircle(label, systemImage: all ? "checkmark.circle.fill" : "arrow.down.to.line",
                          accessibilityText: all ? "All talks downloaded" : (busy ? "Downloading, \(label) talks" : "Download all talks")) {
            if !all && !busy { downloadAll() }
        }
    }

    private func downloadAll() {
        let talks = items.filter { !$0.isSeries && !$0.isCollection && !$0.isBrowseLink }
        isQueueing = true
        Task {
            defer { isQueueing = false }
            for item in talks {
                // A transcript on its own is not the talk, and a failed download gets another try.
                if let entry = downloadManager.downloads[item.catNum], !entry.transcriptOnly, entry.status != .failed { continue }
                if let talk = await TalkRepository.shared.getTalkDetail(item.catNum) {
                    DownloadManager.shared.startDownload(talk: talk)
                }
            }
        }
    }

    // MARK: - Data

    private func loadSaved() {
        var map: [String: SeriesProgress.Saved] = [:]
        for r in PersistenceManager.shared.getRecentlyListened() {
            map[r.catNum] = .init(positionMs: r.positionMs, totalSeconds: r.totalDurationSeconds, listenedAt: r.timestamp)
        }
        saved = map
    }

    private func load(sort requested: ListSort? = nil) async {
        isLoading = true
        error = nil
        let languages = AppSettings.shared.talkLanguages
        do {
            let p = try await ContentRepository.shared.getPage(source, page: 1, sort: requested ?? sort)
            // A sub-collection's header takes the colours of its tile on the parent's page.
            let index = await parentIndex(p)
            page = p
            loadedLanguages = languages
            items = p.items
            hasMore = p.hasMore
            indexInParent = index
        } catch {
            self.error = friendlyError(error)
            isLoading = false
            return
        }
        isLoading = false
        if source.isSeries, let p = page { await loadMoreSeries(speakerSlug: p.speakerSlug, catNum: p.catNum) }
    }

    /// Where this sub-collection sits among its parent's tiles; -1 for any other page.
    private func parentIndex(_ p: ListPage) async -> Int {
        guard case .namedCollection(let slug) = source, !p.parentSlug.isEmpty else { return -1 }
        // Asked for in the parent's own opening order, so the copy kept from visiting it is reused.
        let parentSource = ContentSource.namedCollection(p.parentSlug)
        guard let parent = try? await ContentRepository.shared.getPage(parentSource, page: 1,
                                                                       sort: ListRules.defaultSort(parentSource)) else { return -1 }
        return parent.children.firstIndex(where: { $0.catNum == slug }) ?? -1
    }

    /// The speaker's other series, for the "More series" tab.
    private func loadMoreSeries(speakerSlug: String, catNum: String) async {
        guard !speakerSlug.isEmpty, moreSeries.isEmpty else { return }
        let series = await ContentRepository.shared.getSpeakerSeries(speakerSlug)
        moreSeries = series.filter { $0.catNum != catNum }
    }

    /// Pick a sort chip: reloads the list from the first page in that order.
    private func setSort(_ option: ListSort) {
        guard option != sort, sortOptions.contains(option) else { return }
        chosenSort = option
        Task { await load(sort: option) }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore, let prev = page else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard var next = try? await ContentRepository.shared.getPage(source, page: prev.page + 1, previous: prev, sort: sort) else { return }
        if next.apiUrl.isEmpty { next.apiUrl = prev.apiUrl }
        if next.apiQuery.isEmpty { next.apiQuery = prev.apiQuery }
        // Keep the header fields from the first page.
        next.title = prev.title; next.description = prev.description; next.totalItems = prev.totalItems
        next.children = prev.children; next.parentSlug = prev.parentSlug; next.parentTitle = prev.parentTitle
        page = next
        var seen = Set(items.map(\.id))
        items += next.items.filter { seen.insert($0.id).inserted }
        hasMore = next.hasMore && !next.items.isEmpty
    }
}

/// A text link in the page colour ("All ... talks", "See all series by ..."); gold on a remastered series.
private struct ListPageLink: View {
    let title: String
    let action: () -> Void
    @Environment(\.pageColors) private var page

    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(page.deep).multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
    }
}

private struct SeriesDonateTool: View {
    let action: () -> Void
    @Environment(\.pageColors) private var page
    var body: some View { ToolCircle("Donate", systemImage: "heart.fill", tint: page.deep, action: action) }
}
