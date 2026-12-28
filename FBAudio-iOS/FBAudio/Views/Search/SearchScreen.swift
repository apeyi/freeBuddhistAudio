import SwiftUI

/// Result categories. Chips are shown for All plus every category that has results.
enum SearchFilter: String, CaseIterable {
    case all = "All", talks = "Talks", series = "Series", speakers = "Speakers", places = "Places", collections = "Collections"
}

struct SearchResults {
    var talks: [SearchResult] = []
    var series: [SearchResult] = []
    var speakers: [SearchResult] = []
    var places: [SearchResult] = []
    var collections: [SearchResult] = []

    var isEmpty: Bool { talks.isEmpty && series.isEmpty && speakers.isEmpty && places.isEmpty && collections.isEmpty }

    func of(_ filter: SearchFilter) -> [SearchResult] {
        switch filter {
        case .all: return []
        case .talks: return talks
        case .series: return series
        case .speakers: return speakers
        case .places: return places
        case .collections: return collections
        }
    }

    /// Categories with results, in display order.
    var available: [SearchFilter] {
        [.speakers, .places, .collections, .series, .talks].filter { !of($0).isEmpty }
    }
}

/// The design's search categories (Audio = talks and series).
enum SearchCategory: String, CaseIterable { case audio = "Audio", speakers = "Speakers", transcripts = "Transcripts", podcasts = "Podcasts" }

/// Search (v1.0 design): field, category chips (Audio | Speakers | Transcripts | Podcasts), the
/// language row with All languages pinned, then results grouped (Talks, Series, Speakers, ...)
/// with "See all n". Talk rows have the grey play circle. Transcripts searches inside the texts
/// (seminar transcripts for Order members only) and opens the reader on the term. Podcasts
/// searches both podcasts (rows play the episode).
/// Mirrors Android `SearchScreen` and `SearchViewModel`.
struct SearchScreen: View {
    @Environment(\.pageColors) private var page
    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var auth = AuthRepository.shared
    @State private var query = ""
    @State private var results = SearchResults()
    @State private var category: SearchCategory = .audio
    @State private var language: String?
    @State private var languages: [V2Catalogue.LanguageEntry] = []
    @State private var expanded: SearchFilter?
    @State private var isLoading = false
    @State private var error: String?
    @State private var hasSearched = false
    @State private var debounceTask: Task<Void, Never>?
    /// Transcript search: its results, what has been fetched per term, and the search in flight.
    @State private var transcripts = TranscriptResults()
    @State private var textCache: [String: [TranscriptHit]] = [:]
    @State private var textTask: Task<Void, Never>?
    /// The term last typed (lower case), to notice a new one.
    @State private var lastTerm = ""
    /// Podcast search: its results, what has been fetched per term, and the search in flight.
    @State private var podcastResults = PodcastResults()
    @State private var podcastCache: [String: [PodcastEpisode]] = [:]
    @State private var podcastTask: Task<Void, Never>?

    let onTalkClick: (String) -> Void
    /// Series, speaker, place and collection results, routed by the caller.
    var onItemClick: (SearchResult) -> Void = { _ in }
    /// A transcript result: the text's id and the search term to highlight in the reader.
    var onTranscriptClick: (String, String) -> Void = { _, _ in }
    var onSignIn: () -> Void = {}

    private static let overviewRows = 3

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Search").font(.largeTitle.weight(.bold)).foregroundStyle(FbaColors.black)
                    .padding(.horizontal, FbaDimens.margin).padding(.top, 8).padding(.bottom, 14)
                searchField
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchCategory.allCases, id: \.self) { c in
                            FbaChip(label: c.rawValue, selected: category == c) { setCategory(c) }
                        }
                    }
                    .padding(.horizontal, FbaDimens.margin).padding(.vertical, 12)
                }
                if category == .audio && !languages.isEmpty { languageRow }
                content
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .miniPlayerClearance()
        .navigationBarHidden(true)
        .statusBarScrim()
        // Who is signed in decides whether seminar transcripts are searched, so the results
        // follow the account.
        .onChange(of: accountKey) { _ in
            textCache = [:]
            if category == .transcripts && !transcripts.query.isEmpty { searchTexts(transcripts.query) }
        }
        .task {
            // Debug/CI hook: `-fbaSearch <term> [-fbaSearchCategory transcripts|podcasts|...]` searches at launch.
            if query.isEmpty, UserDefaults.standard.string(forKey: "fbaRoute") == nil,
               let term = UserDefaults.standard.string(forKey: "fbaSearch"), !term.isEmpty {
                let name = (UserDefaults.standard.string(forKey: "fbaSearchCategory") ?? "audio").lowercased()
                let chosen = SearchCategory.allCases.first { $0.rawValue.lowercased() == name } ?? .audio
                category = chosen
                query = term
                search(in: chosen)
            }
            if languages.isEmpty {
                let order = ["en", "hi", "de", "es", "fr", "nl", "no", "pl", "pt", "ru", "fi", "sv"]
                languages = await ContentRepository.shared.getLanguages().sorted {
                    (order.firstIndex(of: $0.code) ?? 99) < (order.firstIndex(of: $1.code) ?? 99)
                }
            }
        }
    }

    // MARK: - Pieces

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(FbaColors.grey700)
            TextField("Search talks, series, speakers", text: $query)
                .submitLabel(.search)
                .onSubmit { search() }
                .autocorrectionDisabled()
                // Live search after 3+ chars, debounced (parity with Android).
                .onChange(of: query) { newValue in
                    debounceTask?.cancel()
                    let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                    // A new term: the other chips' results are for the old one, so they search again when chosen.
                    if trimmed.lowercased() != lastTerm {
                        lastTerm = trimmed.lowercased()
                        hasSearched = false
                    }
                    guard trimmed.count >= 3, !trimmed.contains("num=") else { return }
                    debounceTask = Task {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        guard !Task.isCancelled else { return }
                        search()
                    }
                }
            if !query.isEmpty {
                Button { query = ""; results = SearchResults(); hasSearched = false } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(FbaColors.grey500).largerTouchArea(horizontal: 12, vertical: 12)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(FbaColors.circle, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, FbaDimens.margin)
    }

    /// All languages stays pinned on the left; the rest scroll sideways.
    private var languageRow: some View {
        HStack(spacing: 8) {
            FbaChip(label: "All languages", selected: language == nil) { setLanguage(nil) }
            FbaColors.divider.frame(width: 1, height: 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(languages, id: \.code) { l in FbaChip(label: l.nativeName, selected: language == l.code) { setLanguage(l.code) } }
                }
                .padding(.trailing, FbaDimens.margin)
            }
        }
        .padding(.leading, FbaDimens.margin)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch category {
        case .transcripts:
            transcriptsContent
        case .podcasts:
            PodcastSearchResults(results: podcastResults, term: query, onRetry: { search() }, onPlay: { player.playOrPauseById($0) })
        default:
            if isLoading && results.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            } else if let error, results.isEmpty {
                VStack(spacing: 8) {
                    Text(error).foregroundStyle(.secondary)
                    Button("Retry") { search() }
                }.frame(maxWidth: .infinity).padding(.top, 40)
            } else if hasSearched && !isLoading && results.isEmpty {
                Text(query.isEmpty ? "No talks in this language yet" : "No results for \"\(query)\"")
                    .foregroundStyle(FbaColors.meta).frame(maxWidth: .infinity).padding(.top, 40)
            } else {
                let sections: [SearchFilter] = (expanded.map { [$0] }
                    ?? (category == .speakers ? [.speakers] : [.talks, .series, .speakers, .places, .collections]))
                    .filter { !results.of($0).isEmpty }
                let overview = expanded == nil && sections.count > 1
                if query.isEmpty, let code = language, !sections.isEmpty {
                    Text("Talks in \(languages.first { $0.code == code }?.nativeName ?? "")")
                        .font(.title3.weight(.bold)).padding(.horizontal, FbaDimens.margin).padding(.vertical, 8)
                }
                ForEach(sections, id: \.self) { section in
                    let all = results.of(section)
                    if overview || expanded != nil {
                        HStack {
                            Text(section.rawValue).font(.title3.weight(.bold)).foregroundStyle(FbaColors.black)
                            Spacer()
                            if expanded != nil {
                                Button("All results") { expanded = nil }.foregroundStyle(page.deep)
                            } else if all.count > Self.overviewRows {
                                Button("See all \(all.count)") { expanded = section }.foregroundStyle(page.deep)
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, FbaDimens.margin).padding(.top, 14).padding(.bottom, 4)
                    }
                    ForEach(overview ? Array(all.prefix(Self.overviewRows)) : all) { r in
                        VStack(spacing: 0) {
                            CompactTalkRow(title: capitalizedFirst(r.title), meta: r.metaLine, imageUrl: r.imageUrl,
                                           onClick: { open(r) },
                                           onPlay: r.isTalk ? { play(r) } : nil,
                                           isCurrent: r.isTalk && player.activeCatNum == r.catNum,
                                           isPlaying: player.isPlaying)
                            FbaColors.divider.frame(height: 1)
                        }
                        .padding(.horizontal, FbaDimens.margin)
                    }
                }
            }
        }
    }

    /// Transcripts: the title, the seminar card (unless the listener is an Order member), then the results.
    @ViewBuilder
    private var transcriptsContent: some View {
        Text("Transcripts").font(.title3.weight(.bold)).foregroundStyle(FbaColors.black)
            .padding(.horizontal, FbaDimens.margin).padding(.top, 6).padding(.bottom, 4)
        if !auth.state.isOrderMember {
            SeminarCard(signedIn: auth.state.loggedIn, onSignIn: onSignIn)
        }
        transcriptResults
    }

    @ViewBuilder
    private var transcriptResults: some View {
        if transcripts.isLoading && transcripts.items.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        } else if let message = transcripts.error {
            VStack(spacing: 8) {
                Text(message).foregroundStyle(.secondary)
                Button("Retry") { search() }
            }.frame(maxWidth: .infinity).padding(.top, 40)
        } else if query.trimmingCharacters(in: .whitespaces).count < 3 {
            Text("Type a word or phrase to search inside transcripts.")
                .font(.subheadline).foregroundStyle(FbaColors.meta)
                .padding(.horizontal, FbaDimens.margin).padding(.vertical, 12)
        } else if !transcripts.query.isEmpty && transcripts.items.isEmpty {
            Text(verbatim: "No transcripts mention \"\(transcripts.query)\"")
                .foregroundStyle(FbaColors.meta).frame(maxWidth: .infinity).padding(.top, 40)
        } else {
            ForEach(transcripts.items) { hit in
                VStack(spacing: 0) {
                    TranscriptRow(hit: hit) { onTranscriptClick(hit.id, transcripts.query) }
                    FbaColors.divider.frame(height: 1)
                }
                .padding(.horizontal, FbaDimens.margin)
            }
        }
    }

    // MARK: - Actions

    /// Search both podcasts' episodes. Results are kept per term.
    private func searchPodcasts(_ term: String) {
        podcastTask?.cancel()
        let key = term.lowercased()
        if let cached = podcastCache[key] {
            podcastResults = PodcastResults(query: term, items: cached)
            return
        }
        podcastResults.isLoading = true
        podcastResults.error = nil
        podcastTask = Task {
            do {
                let hits = try await TalkRepository.shared.searchPodcasts(term)
                if Task.isCancelled { return }
                podcastCache[key] = hits
                podcastResults = PodcastResults(query: term, items: hits)
            } catch {
                // A newer search replaced this one.
                if Task.isCancelled { return }
                podcastResults = PodcastResults(query: term, error: friendlyError(error))
            }
        }
    }

    private func open(_ result: SearchResult) {
        if result.isTalk { onTalkClick(result.catNum) } else { onItemClick(result) }
    }

    private func play(_ r: SearchResult) {
        if player.currentTalk?.catNum == r.catNum { player.togglePlayPause(); return }
        Task { if let talk = await TalkRepository.shared.getTalkDetailForPlayback(r.catNum) { player.playTalk(talk) } }
    }

    /// Choose a talk language; with no search term it lists that language's talks.
    private func setLanguage(_ code: String?) {
        language = code
        expanded = nil
        if query.trimmingCharacters(in: .whitespaces).count >= 3 { search(); return }
        guard let code else { results = SearchResults(); hasSearched = false; return }
        isLoading = true
        Task {
            if let p = try? await ContentRepository.shared.getPage(.browse("/browse?lang=\(code)"), page: 1) {
                results = SearchResults(talks: p.items)
            }
            hasSearched = true
            isLoading = false
        }
    }

    /// Detect a pasted FBA URL ("…details?num=X"). Returns (catNum, isSeries).
    private func extractCatNumFromUrl(_ text: String) -> (String, Bool)? {
        guard text.contains("num=") else { return nil }
        let after = text.components(separatedBy: "num=").last ?? ""
        let catNum = after.components(separatedBy: "&").first?
            .components(separatedBy: " ").first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !catNum.isEmpty else { return nil }
        return (catNum, text.contains("/series/"))
    }

    /// Each kind of search runs when its chip is first chosen for the term.
    private func setCategory(_ chosen: SearchCategory) {
        category = chosen
        expanded = nil
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 3 else { return }
        let stale: Bool
        if chosen == .transcripts {
            stale = transcripts.query.caseInsensitiveCompare(term) != .orderedSame
        } else if chosen == .podcasts {
            stale = podcastResults.query.caseInsensitiveCompare(term) != .orderedSame
        } else {
            stale = !hasSearched
        }
        if stale { search(in: chosen) }
    }

    private var accountKey: String { "\(auth.state.loggedIn)|\(auth.state.isOrderMember)" }

    /// Search inside transcripts. Results are kept per term until the account changes.
    private func searchTexts(_ term: String) {
        textTask?.cancel()
        let key = term.lowercased()
        if let cached = textCache[key] {
            transcripts = TranscriptResults(query: term, items: cached)
            return
        }
        transcripts.isLoading = true
        transcripts.error = nil
        textTask = Task {
            do {
                let hits = try await TalkRepository.shared.searchTexts(term)
                if Task.isCancelled { return }
                textCache[key] = hits
                transcripts = TranscriptResults(query: term, items: hits)
            } catch {
                // A newer search replaced this one.
                if Task.isCancelled { return }
                transcripts = TranscriptResults(query: term, error: friendlyError(error))
            }
        }
    }

    /// `chosen`: the chip just tapped (its state may not have settled yet).
    private func search(in chosen: SearchCategory? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if (chosen ?? category) == .transcripts {
            searchTexts(trimmed)
            return
        }
        if (chosen ?? category) == .podcasts {
            searchPodcasts(trimmed)
            return
        }

        // URL paste: navigate straight to the talk or series
        if let (catNum, isSeries) = extractCatNumFromUrl(trimmed) {
            if isSeries {
                onItemClick(SearchResult(catNum: catNum, path: "https://www.freebuddhistaudio.com/series/details?num=\(catNum)"))
            } else {
                onTalkClick(catNum)
            }
            return
        }

        isLoading = true
        error = nil
        let lang = language
        Task {
            do {
                var found = SearchResults()
                if trimmed.lowercased().hasPrefix("sangharakshita") {
                    // "sangharakshita <words>" answers from the bundled catalogue (works offline)
                    let words = trimmed.split(separator: " ").dropFirst().map(String.init)
                    let all = SharedDataLoader.sangharakshitaTalks
                    found.talks = words.isEmpty ? all : all.filter { r in
                        words.allSatisfy { r.title.localizedCaseInsensitiveContains($0) }
                    }
                } else {
                    // Sequential, not parallel: while logged in the site rotates the session
                    // cookie per response, so concurrent calls would invalidate each other.
                    // A language chosen in the row searches that language; otherwise the Talk languages setting applies.
                    let talkLanguages: [String]?
                    if let lang { talkLanguages = [lang] } else { talkLanguages = await ContentRepository.shared.talkLanguagesParam() }
                    let audio = try await TalkRepository.shared.searchAudio(trimmed, languages: talkLanguages)
                    let seriesResults = (try? await TalkRepository.shared.searchSeries(trimmed)) ?? []
                    var seen = Set<String>()
                    let unique = (seriesResults + audio).filter { seen.insert("\($0.isSeries ? "s" : "a"):\($0.catNum)").inserted }
                    // A language chosen in the row overrides the English-only setting.
                    let merged = lang != nil ? unique : await ContentRepository.shared.filterForLanguage(unique)
                    found.talks = merged.filter { !$0.isSeries }
                    found.series = merged.filter(\.isSeries)
                }
                // Speakers / places / collections come from FBA's indexes and curated menu
                // (the site's search only returns talks and series).
                let names = await ContentRepository.shared.matchNames(trimmed)
                found.speakers = names.speakers
                found.places = names.places
                found.collections = names.collections
                results = found
                hasSearched = true
            } catch {
                self.error = friendlyError(error)
            }
            isLoading = false
        }
    }
}
