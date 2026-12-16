import Foundation

/// Website content beyond single talks: the curated menu, collections, series,
/// Digital Legacy. Cached on disk (24 h) so Home/Collections open offline; when
/// the network fails a stale cache entry is still returned.
@MainActor
final class ContentRepository {
    static let shared = ContentRepository()

    private let cache = ContentCache()
    private var menuMemo: [MenuNode]?
    private var pageMemo: [String: ListPage] = [:]

    private struct MenuEnvelope: Codable { let nodes: [MenuNode] }

    /// The full curated menu (not language-filtered).
    func getMenu(forceRefresh: Bool = false) async throws -> [MenuNode] {
        if !forceRefresh, let memo = menuMemo { return memo }
        let cached: (MenuEnvelope, Bool)? = await cache.get("menu", MenuEnvelope.self)
        if !forceRefresh, let cached, cached.1, !cached.0.nodes.isEmpty {
            menuMemo = cached.0.nodes
            return cached.0.nodes
        }
        do {
            let fresh = try await V2Catalogue.getMenu()
            if !fresh.isEmpty {
                menuMemo = fresh
                await cache.put("menu", MenuEnvelope(nodes: fresh))
                return fresh
            }
        } catch {
            if cached == nil || cached!.0.nodes.isEmpty { throw error }
        }
        let stale = cached?.0.nodes ?? []
        if !stale.isEmpty { menuMemo = stale }
        return stale
    }

    private var englishOnly: Bool { AppSettings.shared.englishOnly }

    /// Children of a nested menu path, e.g. ["collections", "meditation & mindfulness"].
    func getNodeChildren(_ path: [String]) async throws -> [MenuNode] {
        var nodes = try await getMenu()
        for label in path {
            guard let next = nodes.first(where: { $0.label.caseInsensitiveCompare(label) == .orderedSame }) else { return [] }
            nodes = next.children
        }
        return LanguageFilter.filterMenu(nodes, englishOnly: englishOnly)
    }

    /// Curated collections for the Collections grid.
    func getCollectionTiles() async throws -> [MenuNode] {
        LanguageFilter.filterMenu(SiteMenuParser.collectionTiles(try await getMenu()), englishOnly: englishOnly)
    }

    /// Load one page of a source. Page 1 of each source is cached for offline use.
    func getPage(_ source: ContentSource, page: Int, previous: ListPage? = nil, sort: ListSort? = nil) async throws -> ListPage {
        // The site lists FBA filters by language take the Talk languages setting; the rest are
        // only thinned here, by FBA's own markers, while English alone is ticked.
        let serverFiltered = TalkLanguages.appliesTo(Self.listType(source))
        let languages: [String]?
        if serverFiltered { languages = await talkLanguagesParam() } else { languages = nil }
        let sortPart = sort.map { ":\($0.api)" } ?? ""
        let languagePart = languages.map { ":l=" + $0.joined(separator: ",") } ?? ""
        let key = "page:\(source.encode()):\(page)" + sortPart + languagePart
        if page == 1, let memo = pageMemo[key] {
            if serverFiltered { return memo }
            return await applyLanguage(memo)
        }

        func fetch() async throws -> ListPage {
            // Catalogue lists, collections, browse listings and series now come
            // from /api/v2 (V2Catalogue), mapped back onto ListPage.
            try await V2Catalogue.getPage(source, page: page, sort: sort, languages: languages)
        }

        let result: ListPage
        if page == 1 {
            let cached: (ListPage, Bool)? = await cache.get(key, ListPage.self)
            if let cached, cached.1 {
                result = cached.0
            } else {
                do {
                    result = try await fetch()
                    await cache.put(key, result)
                } catch {
                    guard let cached else { throw error }
                    result = cached.0
                }
            }
            if pageMemo.count >= 40 { pageMemo.removeAll() }
            pageMemo[key] = result
        } else {
            result = try await fetch()
        }
        if serverFiltered { return result }
        return await applyLanguage(result)
    }

    /// "latest", "popular", ... for a site list (also when reached as `/browse?cat=`); "" otherwise.
    private static func listType(_ source: ContentSource) -> String {
        switch source {
        case .apiCollection(let type, _): return type
        case .browse(let path): return ContentSource.queryValue("cat", in: path) ?? ""
        default: return ""
        }
    }

    /// The Talk languages setting as the API's `languages` value; nil = every language.
    func talkLanguagesParam() async -> [String]? {
        let selected = AppSettings.shared.talkLanguages
        if selected.isEmpty { return nil }
        let all = await getLanguages()
        return TalkLanguages.param(selected, known: Set(all.map { $0.code }))
    }

    private func applyLanguage(_ page: ListPage) async -> ListPage {
        guard englishOnly else { return page }
        let menu = (try? await getMenu()) ?? []
        var copy = page
        copy.items = LanguageFilter.filterItems(page.items, englishOnly: true,
                                                nonEnglishSpeakers: LanguageFilter.nonEnglishSpeakers(menu),
                                                nonEnglishCentres: LanguageFilter.nonEnglishCentres(menu))
        return copy
    }

    /// Language-filter any list (e.g. search results).
    func filterForLanguage(_ items: [SearchResult]) async -> [SearchResult] {
        guard englishOnly else { return items }
        let menu = (try? await getMenu()) ?? []
        return LanguageFilter.filterItems(items, englishOnly: true,
                                          nonEnglishSpeakers: LanguageFilter.nonEnglishSpeakers(menu),
                                          nonEnglishCentres: LanguageFilter.nonEnglishCentres(menu))
    }

    private struct ImageMap: Codable { let images: [String: String] }

    /// Images for the curated People / Places lists, from FBA's speaker and place
    /// indexes (keyed by normalized browse path). Cached; empty on failure.
    func getIndexImages(_ type: String) async -> [String: String] {
        let key = "images:\(type)"
        let cached: (ImageMap, Bool)? = await cache.get(key, ImageMap.self)
        if let cached, cached.1 { return cached.0.images }
        if let fresh = try? await V2Catalogue.getIndexImages(type) {
            await cache.put(key, ImageMap(images: fresh))
            return fresh
        }
        return cached?.0.images ?? [:]
    }

    private struct EntryList: Codable { let items: [SearchResult] }

    /// All speakers or places as browse links (cached daily). Not language-filtered:
    /// these are navigation targets matched by name — someone typing "Valencia"
    /// wants Valencia regardless of the English-only setting.
    func getIndexEntries(_ type: String) async -> [SearchResult] {
        let key = "index:\(type)"
        let cached: (EntryList, Bool)? = await cache.get(key, EntryList.self)
        if let cached, cached.1 { return cached.0.items }
        if let fresh = try? await V2Catalogue.getIndexEntries(type) {
            await cache.put(key, EntryList(items: fresh))
            return fresh
        }
        return cached?.0.items ?? []
    }

    /// A speaker's series, most recent first, cached like the other lists. Empty on failure.
    func getSpeakerSeries(_ slug: String) async -> [SearchResult] {
        guard !slug.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let key = "speaker_series:\(slug)"
        let cached: (EntryList, Bool)? = await cache.get(key, EntryList.self)
        if let cached, cached.1 { return cached.0.items }
        if let fresh = try? await V2Catalogue.getSpeakerSeries(slug) {
            await cache.put(key, EntryList(items: fresh))
            return fresh
        }
        return cached?.0.items ?? []
    }

    /// Every curated collection, A to Z (the app's Themes), cached. Empty on failure.
    func getCollections() async -> [SearchResult] {
        let cached: (EntryList, Bool)? = await cache.get("collections", EntryList.self)
        if let cached, cached.1 { return cached.0.items }
        if let fresh = try? await V2Catalogue.getCollections() {
            await cache.put("collections", EntryList(items: fresh))
            return fresh
        }
        return cached?.0.items ?? []
    }

    private struct PodcastList: Codable { let items: [Podcast] }
    private struct EpisodeList: Codable { let items: [PodcastEpisode] }

    /// FBA's podcasts, cached. Empty on failure.
    func getPodcasts() async -> [Podcast] {
        let cached: (PodcastList, Bool)? = await cache.get("podcasts", PodcastList.self)
        if let cached, cached.1 { return cached.0.items }
        if let fresh = try? await V2Catalogue.getPodcasts() {
            await cache.put("podcasts", PodcastList(items: fresh))
            return fresh
        }
        return cached?.0.items ?? []
    }

    /// A podcast's episodes, newest first. The first page is cached with the other lists.
    func getEpisodes(_ slug: String, page: Int = 1) async throws -> [PodcastEpisode] {
        if page > 1 { return try await V2Catalogue.getEpisodes(slug, page: page) }
        let key = "podcast:\(slug)"
        let cached: (EpisodeList, Bool)? = await cache.get(key, EpisodeList.self)
        if let cached, cached.1 { return cached.0.items }
        do {
            let fresh = try await V2Catalogue.getEpisodes(slug, page: 1)
            await cache.put(key, EpisodeList(items: fresh))
            return fresh
        } catch {
            guard let cached else { throw error }
            return cached.0.items
        }
    }

    /// A podcast with its `count` latest episodes; none when they cannot be loaded.
    func getPodcastRow(_ podcast: Podcast, count: Int) async -> PodcastRow {
        let episodes = (try? await getEpisodes(podcast.slug)) ?? []
        return PodcastRow(podcast: podcast, episodes: Array(episodes.prefix(count)))
    }

    /// Index entries plus FBA's curated menu entries for the same section (People /
    /// Places), so labels like "talks from east london (lbc)" are searchable too.
    /// `centre` temporarily carries the curated label for index entries.
    private func nameEntries(type: String, section: String) async -> [SearchResult] {
        var byPath: [String: SearchResult] = [:]
        for item in await getIndexEntries(type) { byPath[V2TalkMapper.normalizeBrowsePath(item.path)] = item }
        let menu = (try? await getMenu()) ?? []
        func visit(_ node: MenuNode) {
            var path: String?
            switch node.toSource() {
            case .browse(let p): path = p
            case .namedCollection(let slug): path = "/collection/\(slug)"
            default: path = nil
            }
            if let path {
                let key = V2TalkMapper.normalizeBrowsePath(path)
                let label = capitalizedFirst(node.label)
                if let existing = byPath[key] {
                    if existing.title.caseInsensitiveCompare(label) != .orderedSame {
                        byPath[key] = SearchResult(catNum: existing.catNum, title: existing.title, speaker: existing.speaker,
                                                   imageUrl: existing.imageUrl, path: existing.path, year: existing.year,
                                                   centre: label, omOnly: existing.omOnly)
                    }
                } else {
                    byPath[key] = SearchResult(catNum: path, title: label, path: path)
                }
            }
            node.children.forEach(visit)
        }
        (SiteMenuParser.section(menu, section)?.children ?? []).forEach(visit)
        return Array(byPath.values)
    }

    /// Curated collections + themes as `/collection/` links (for search).
    func getCollectionEntries() async -> [SearchResult] {
        guard let menu = try? await getMenu() else { return [] }
        let nodes = SiteMenuParser.collectionTiles(menu)
            + (SiteMenuParser.section(menu, "themes")?.children ?? []).filter { $0.collectionSlug != nil }
        var seen = Set<String>()
        return LanguageFilter.filterMenu(nodes, englishOnly: englishOnly).compactMap { node in
            guard let slug = node.collectionSlug, seen.insert(slug).inserted else { return nil }
            return SearchResult(catNum: slug, title: node.label, path: "/collection/\(slug)")
        }
    }

    struct NameMatches {
        var speakers: [SearchResult] = []
        var places: [SearchResult] = []
        var collections: [SearchResult] = []
    }

    /// Speakers, places and collections whose name contains the query (for the search screen).
    func matchNames(_ query: String) async -> NameMatches {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2 else { return NameMatches() }
        // Typo-tolerant, like the site's own talk search ("adhistana" → Adhisthana)
        func matching(_ items: [SearchResult]) -> [SearchResult] {
            Array(items.filter { FuzzyMatch.matches(q, $0.title) || FuzzyMatch.matches(q, $0.centre) }
                .map { SearchResult(catNum: $0.catNum, title: $0.title, speaker: $0.speaker, imageUrl: $0.imageUrl,
                                    path: $0.path, year: $0.year, centre: "", omOnly: $0.omOnly) }
                .sorted { a, b in
                    let ea = a.title.lowercased().contains(q), eb = b.title.lowercased().contains(q)
                    return ea != eb ? ea : a.title.lowercased() < b.title.lowercased()
                }
                .prefix(20))
        }
        return NameMatches(
            speakers: matching(await nameEntries(type: "speakers", section: "people")),
            places: matching(await nameEntries(type: "places", section: "places")),
            collections: matching(await getCollectionEntries())
        )
    }

    /// Home carousel posts (cached like the other site content).
    func getFeatured() async -> [Featured] {
        let cached: ([Featured], Bool)? = await cache.get("featured2", [Featured].self)
        if let cached, cached.1 { return cached.0 }
        if let fresh = try? await V2Catalogue.getFeatured() {
            await cache.put("featured2", fresh)
            return fresh
        }
        return cached?.0 ?? []
    }

    /// /home sections (speakers, places, ...) for Explore, cached.
    func getHomeSections() async -> [String: [SearchResult]] {
        let cached: ([String: [SearchResult]], Bool)? = await cache.get("home_sections", [String: [SearchResult]].self)
        if let cached, cached.1 { return cached.0 }
        if let fresh = try? await V2Catalogue.getHomeSections() {
            await cache.put("home_sections", fresh)
            return fresh
        }
        return cached?.0 ?? [:]
    }

    func getLanguages() async -> [V2Catalogue.LanguageEntry] {
        let cached: ([V2Catalogue.LanguageEntry], Bool)? = await cache.get("languages", [V2Catalogue.LanguageEntry].self)
        if let cached, cached.1 { return cached.0 }
        if let fresh = try? await V2Catalogue.getLanguages() {
            await cache.put("languages", fresh)
            return fresh
        }
        return cached?.0 ?? []
    }

    func getDigitalLegacy() async -> DigitalLegacy? {
        let cached: (DigitalLegacy, Bool)? = await cache.get("digital_legacy", DigitalLegacy.self)
        if let cached, cached.1 { return cached.0 }
        if let fresh = try? await V2Catalogue.getDigitalLegacy() {
            await cache.put("digital_legacy", fresh)
            return fresh
        }
        return cached?.0
    }

    /// Drop in-memory page copies (e.g. after the language setting changes).
    func invalidateMemo() { pageMemo.removeAll() }

    /// Signed in or out: what FBA returns has changed (Order-only content), so forget every cached copy.
    func onSessionChanged() async {
        menuMemo = nil
        pageMemo.removeAll()
        await cache.clear()
    }
}

/// Small on-disk JSON cache with a TTL; stale entries are still readable.
actor ContentCache {
    private let dir: URL
    private let ttl: TimeInterval

    private struct Envelope<T: Codable>: Codable { let savedAt: Date; let value: T }

    init(ttl: TimeInterval = 24 * 3600) {
        self.ttl = ttl
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("content")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func file(_ key: String) -> URL {
        let safe = key.replacing(/[^a-zA-Z0-9_.-]/, with: "_")
        return dir.appendingPathComponent(safe + ".json")
    }

    func put<T: Codable>(_ key: String, _ value: T) {
        if let data = try? JSONEncoder().encode(Envelope(savedAt: Date(), value: value)) {
            try? data.write(to: file(key), options: .atomic)
        }
    }

    func clear() {
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: f)
        }
    }

    /// Returns the value and whether it is still fresh; nil when absent or unreadable.
    func get<T: Codable>(_ key: String, _ type: T.Type) -> (T, Bool)? {
        guard let data = try? Data(contentsOf: file(key)),
              let env = try? JSONDecoder().decode(Envelope<T>.self, from: data) else { return nil }
        return (env.value, Date().timeIntervalSince(env.savedAt) < ttl)
    }
}
