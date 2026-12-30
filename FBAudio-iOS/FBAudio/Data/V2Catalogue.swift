import Foundation

/// Reads the website catalogue from `/api/v2` via the generated client and maps
/// the v2 models back onto the app's domain shapes (`ListPage`, `SearchResult`,
/// `MenuNode`, `DigitalLegacy`), so the screens and `ContentSource` routing are
/// unchanged. Requests carry the bearer token when signed in, so Order members get
/// Order-only content and each talk carries the account's saved position.
enum V2Catalogue {
    private static let PAGE = ListPage.pageSize
    private static let INDEX_PAGE = 1000

    // MARK: - lists / collections / browse / series

    /// `languages` (the Talk languages setting) only reaches the site lists FBA filters by language.
    static func getPage(_ source: ContentSource, page: Int, sort: ListSort? = nil,
                        languages: [String]? = nil) async throws -> ListPage {
        if let sort, sort != .title, ListRules.isAllSeries(source) { return try await allSeries(source, sort: sort) }
        switch source {
        case .apiCollection(let type, let title):
            return try await apiCollection(type, title: title, page: page, languages: languages)
        case .namedCollection(let slug):
            return toListPage(try await CatalogueAPI.getCollection(slug: slug, sort: toApi(sort), page: page, pageSize: PAGE))
        case .browse(let path): return try await browse(path, page: page, sort: toApi(sort), languages: languages)
        case .series(let path): return toListPage(try await CatalogueAPI.getSeries(catNum: extractNum(path)))
        }
    }

    /// Every series in one page, in an order the API doesn't offer for this list.
    private static func allSeries(_ source: ContentSource, sort: ListSort) async throws -> ListPage {
        var title: String?
        if case .apiCollection(_, let name) = source { title = name }
        let first = try await CatalogueAPI.getList(kind: .allseries, page: 1, pageSize: 100)
        var found = first.items
        var number = 2
        while number <= first.paging.totalPages {
            found += try await CatalogueAPI.getList(kind: .allseries, page: number, pageSize: 100).items
            number += 1
        }
        var seen = Set<String>()
        let all = found.map(toSearchResult).filter { seen.insert($0.catNum).inserted }
        var result = toListPage(first, titleOverride: title)
        result.items = ListRules.sortSeries(all, by: sort)
        result.totalItems = all.count
        // Numbered as the last page: there is nothing more to load.
        result.page = (all.count + PAGE - 1) / PAGE
        return result
    }

    /// A speaker's series, most recent first (the series page's "More series" tab).
    static func getSpeakerSeries(_ slug: String) async throws -> [SearchResult] {
        try await CatalogueAPI.listSpeakerSeries(slug: slug, page: 1, pageSize: 100).items.map(toSearchResult)
    }

    /// Every curated collection, A to Z (the app's Themes).
    static func getCollections() async throws -> [SearchResult] {
        try await CatalogueAPI.listCollections(q: nil, page: 1, pageSize: INDEX_PAGE).items.map(toSearchResult)
    }

    private static func toApi(_ sort: ListSort?) -> V2TalkSort? {
        guard let sort else { return nil }
        switch sort {
        case .title: return V2TalkSort.title
        case .newest: return V2TalkSort.newest
        case .oldest: return V2TalkSort.oldest
        case .speaker: return V2TalkSort.speaker
        }
    }

    private static func apiCollection(_ type: String, title: String, page: Int,
                                      languages: [String]? = nil) async throws -> ListPage {
        if let kind = listKind(type) {
            // `languages` is only valid on the lists FBA filters by language.
            let langs: [String]? = TalkLanguages.appliesTo(type) ? languages : nil
            return toListPage(try await CatalogueAPI.getList(kind: kind, languages: langs, page: page, pageSize: PAGE),
                              titleOverride: title)
        }
        if let index = try await indexPage(type, page: page, pageSize: PAGE) {
            return toListPage(index, titleOverride: title)
        }
        return ListPage(items: [], totalItems: 0, page: page, title: title)
    }

    private static func indexPage(_ type: String, page: Int, pageSize: Int) async throws -> V2ListItemPage? {
        switch type.lowercased().replacingOccurrences(of: "_", with: "") {
        case "speakers": return try await CatalogueAPI.listSpeakers(q: nil, page: page, pageSize: pageSize)
        case "places": return try await CatalogueAPI.listPlaces(q: nil, page: page, pageSize: pageSize)
        case "years": return try await CatalogueAPI.listYears(page: page, pageSize: pageSize)
        case "themes": return try await CatalogueAPI.listThemes(page: page, pageSize: pageSize)
        case "genres": return try await CatalogueAPI.listGenres(q: nil, page: page, pageSize: pageSize)
        default: return nil
        }
    }

    private static func browse(_ path: String, page: Int, sort: V2TalkSort? = nil,
                               languages: [String]? = nil) async throws -> ListPage {
        func param(_ k: String) -> String? {
            guard let v = ContentSource.queryValue(k, in: path), !v.isEmpty else { return nil }
            return v.removingPercentEncoding ?? v
        }
        if let s = param("s") { return toListPage(try await CatalogueAPI.listSpeakerTalks(slug: s, sort: sort, page: page, pageSize: PAGE)) }
        if let p = param("p") { return toListPage(try await CatalogueAPI.listPlaceTalks(slug: p, sort: sort, page: page, pageSize: PAGE)) }
        if let th = param("th") { return toListPage(try await CatalogueAPI.listThemeTalks(slug: th, sort: sort, page: page, pageSize: PAGE)) }
        if let g = param("genre") { return toListPage(try await CatalogueAPI.listGenreTalks(slug: g, sort: sort, page: page, pageSize: PAGE)) }
        if let l = param("lang") { return toListPage(try await CatalogueAPI.listLanguageTalks(code: l, sort: sort, page: page, pageSize: PAGE)) }
        if let y = param("y"), let yr = Int(y) { return toListPage(try await CatalogueAPI.listYearTalks(year: yr, page: page, pageSize: PAGE)) }
        if let cat = param("cat") { return try await apiCollection(cat, title: "", page: page, languages: languages) }
        return ListPage(items: [], totalItems: 0, page: page)
    }

    // MARK: - menu

    static func getMenu() async throws -> [MenuNode] {
        try await ServiceAPI.getMenu().items.map(toDomainNode)
    }

    /// Synthesise the domain MenuNode's `link` from the v2 kind/target so
    /// MenuNode.toSource()/collectionSlug and the English-only label filter keep working.
    private static func toDomainNode(_ n: V2MenuNode) -> MenuNode {
        MenuNode(label: n.label, link: menuLink(n.kind, target: n.target, webUrl: n.webUrl),
                 om: n.omOnly, children: n.children.map(toDomainNode))
    }

    /// The domain MenuNode `link` for a v2 menu kind/target, in the website's URL shapes so
    /// MenuNode.toSource()/collectionSlug/talkCatNum keep routing it. `index` targets
    /// (speakers/places/years/themes) become `/browse?cat=…`, served from the full index endpoints.
    static func menuLink(_ kind: V2MenuNodeKind, target: String?, webUrl: String?) -> String {
        let t = target ?? ""
        switch kind {
        case .list: return "/browse?cat=\(t)"
        case .collection: return "/collection/\(t)"
        case .talk: return "/audio/details?num=\(t)"
        case .series: return "/series/details?num=\(t)"
        case .speaker: return "/browse?s=\(t)"
        case .place: return "/browse?p=\(t)"
        case .theme: return "/browse?th=\(t)"
        case .year: return "/browse?y=\(t)"
        case .language: return "/browse?lang=\(t)"
        case .index: return "/browse?cat=\(t)"
        case .group: return "#"
        case .page, .external, .unknown: return webUrl ?? "#"
        }
    }

    // MARK: - indexes (People/Places lists + fuzzy search)

    static func getIndexEntries(_ type: String) async throws -> [SearchResult] {
        (try await indexPage(type, page: 1, pageSize: INDEX_PAGE)?.items ?? []).map(toSearchResult)
    }

    static func getIndexImages(_ type: String) async throws -> [String: String] {
        var out: [String: String] = [:]
        for item in (try await indexPage(type, page: 1, pageSize: INDEX_PAGE)?.items ?? []) {
            let r = toSearchResult(item)
            if !r.imageUrl.isEmpty { out[V2TalkMapper.normalizeBrowsePath(r.path)] = r.imageUrl }
        }
        return out
    }

    // MARK: - talk + transcript

    /// A talk with its chapters; nil when FBA has no such talk. Throws `OrderOnlyError` on Order-only talks.
    static func getTalk(_ catNum: String) async throws -> Talk? {
        do {
            return V2TalkMapper.toDomain(try await CatalogueAPI.getTalk(catNum: catNum))
        } catch ErrorResponse.error(404, _, _, _) {
            return nil
        } catch ErrorResponse.error(403, _, _, _) {
            throw OrderOnlyError()
        }
    }

    /// A talk's transcript as plain text with paragraph breaks.
    static func getTranscriptText(_ catNum: String) async throws -> String {
        do {
            return try await CatalogueAPI.getTranscript(catNum: catNum, format: .text).content
        } catch ErrorResponse.error(403, _, _, _) {
            throw OrderOnlyError()
        }
    }

    /// A transcript for the reader, with `query`'s matches marked. `textId` is a text's own id
    /// (from transcript search); without one, the transcript of talk `catNum` is fetched.
    /// Throws `OrderOnlyError` when the text is for Order members only.
    static func getTranscriptDoc(textId: String, catNum: String, query: String?) async throws -> TranscriptDoc {
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let q: String? = trimmed.isEmpty ? nil : trimmed
        do {
            let t: V2Transcript
            if !textId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                t = try await CatalogueAPI.getText(id: textId, format: .html, q: q)
            } else {
                t = try await CatalogueAPI.getTranscript(catNum: catNum, format: .html, q: q)
            }
            return TranscriptDoc(
                id: t.id,
                title: t.title,
                speaker: t.speaker?.name ?? t.author ?? "",
                speakerImageUrl: t.speaker?.image ?? "",
                kindLabel: TranscriptText.kindLabel(t.kind.rawValue),
                paragraphs: TranscriptText.parse(t.content),
                pdfUrl: t.pdfUrl ?? "",
                webUrl: t.webUrl,
                talkCatNum: t.talk?.id ?? "",
                language: t.talk?.language ?? ""
            )
        } catch ErrorResponse.error(403, _, _, _) {
            throw OrderOnlyError()
        }
    }

    // MARK: - search

    /// Talks matching `query`; `languages` narrows them to those ISO codes (nil = every language).
    static func searchTalks(_ query: String, languages: [String]? = nil) async throws -> [SearchResult] {
        let langs: [String]? = (languages?.isEmpty == false) ? languages : nil
        return try await SearchAPI.search(kind: .talk, q: query, languages: langs, pageSize: 50).items.map { toSearchResult($0.item) }
    }

    static func searchSeries(_ query: String) async throws -> [SearchResult] {
        try await SearchAPI.search(kind: .series, q: query, pageSize: 50).items.map { toSearchResult($0.item) }
    }

    /// Transcripts and other texts containing `query` (signed-in Order members also get seminars).
    static func searchTexts(_ query: String) async throws -> [TranscriptHit] {
        try await SearchAPI.search(kind: .text, q: query, pageSize: 50).items.map { hit in
            TranscriptHit(
                id: hit.item.id,
                title: hit.item.title,
                // `subtitle` is the speaker's name as shown; `speaker` is the slug.
                speaker: hit.item.subtitle ?? hit.item.speaker ?? "",
                imageUrl: hit.item.image ?? "",
                kindLabel: TranscriptText.kindLabelForId(hit.item.id),
                excerpt: TranscriptText.excerpt(hit.excerptHtml)
            )
        }
    }

    // MARK: - podcasts

    static func getPodcasts() async throws -> [Podcast] {
        try await PodcastsAPI.listPodcasts().items.map { p in
            Podcast(slug: p.slug, title: p.title, tagline: p.tagline, description: p.description ?? "",
                    imageUrl: p.image ?? "", rssUrl: p.links.rss, appleUrl: p.links.apple ?? "",
                    spotifyUrl: p.links.spotify ?? "", youtubeUrl: p.links.youtube ?? "")
        }
    }

    /// A podcast's episodes, newest first, 24 to a page.
    static func getEpisodes(_ slug: String, page: Int) async throws -> [PodcastEpisode] {
        let found = try await PodcastsAPI.listPodcastEpisodes(slug: slug, page: page, pageSize: PodcastRules.pageSize)
        return found.items.map { toEpisode($0) }
    }

    /// One episode; nil when FBA has no such episode.
    static func getEpisode(_ id: String) async throws -> PodcastEpisode? {
        do {
            return toEpisode(try await PodcastsAPI.getPodcastEpisode(id: id))
        } catch ErrorResponse.error(404, _, _, _) {
            return nil
        }
    }

    /// Episodes of either podcast matching `query`. Search doesn't give their audio: `getEpisode` does.
    static func searchPodcasts(_ query: String) async throws -> [PodcastEpisode] {
        try await SearchAPI.search(kind: .podcast, q: query, pageSize: 50).items.map { hit in
            // `subtitle` is the name to show; `speaker` is the speaker's slug.
            PodcastEpisode(id: hit.item.id, title: hit.item.title,
                           speaker: hit.item.subtitle ?? hit.item.speaker ?? "",
                           publishedAt: hit.item.publishedAt.map { episodeDates.string(from: $0) } ?? "",
                           durationSeconds: max(hit.item.durationSeconds ?? 0, 0), imageUrl: hit.item.image ?? "",
                           description: PodcastRules.cleanDescription(hit.item.descriptionText ?? ""))
        }
    }

    /// The generated model's date as the ISO text `PodcastRules.dateLabel` reads, in UTC.
    private static let episodeDates = ISO8601DateFormatter()

    private static func toEpisode(_ e: V2PodcastEpisode) -> PodcastEpisode {
        PodcastEpisode(id: e.id, podcast: e.podcast, title: e.title, speaker: e.speaker ?? "",
                       publishedAt: episodeDates.string(from: e.publishedAt),
                       durationSeconds: max(e.durationSeconds ?? 0, 0), audioUrl: e.mp3, imageUrl: e.image ?? "",
                       description: PodcastRules.cleanDescription(e.descriptionText))
    }

    // MARK: - related talks

    static func getRelatedTalks(_ catNum: String) async throws -> [SearchResult] {
        try await CatalogueAPI.listRelatedTalks(catNum: catNum, pageSize: 24).items.map(toSearchResult)
    }

    // MARK: - home

    /// Featured posts for the Home carousel (no description or band colour in v2 yet).
    static func getFeatured() async throws -> [Featured] {
        try await ServiceAPI.getHome().highlightedContent.map {
            Featured(title: $0.title, imageUrl: $0.image ?? "", webUrl: $0.webUrl,
                     description: $0.description ?? $0.subtitle ?? "", bandColor: $0.bandColor ?? "")
        }
    }

    /// Home sections by kind ("speakers", "places", ...), for Explore rows.
    static func getHomeSections() async throws -> [String: [SearchResult]] {
        var out: [String: [SearchResult]] = [:]
        for section in try await ServiceAPI.getHome().sections { out[section.kind.rawValue] = section.items.map(toSearchResult) }
        return out
    }

    struct LanguageEntry: Codable, Equatable { let code: String; let name: String; let nativeName: String }

    /// The site's talk languages (from /meta), for Explore and the Talk languages setting.
    static func getLanguages() async throws -> [LanguageEntry] {
        try await ServiceAPI.getMeta().languages.map { LanguageEntry(code: $0.code, name: $0.name, nativeName: $0.nativeName ?? $0.name) }
    }

    // MARK: - digital legacy

    static func getDigitalLegacy() async throws -> DigitalLegacy {
        let p = try await ServiceAPI.getDigitalLegacyPage()
        return DigitalLegacy(title: p.title, description: p.bodyText, sampleCatNum: p.sample.catNum,
                             seriesPath: "/series/details?num=\(p.seriesCatNum)")
    }

    // MARK: - mappers

    private static func toSearchResult(_ i: V2ListItem) -> SearchResult {
        let path: String
        switch i.kind {
        case .talk: path = "/audio/details?num=\(i.id)"
        case .series: path = "/series/details?num=\(i.id)"
        case .speaker: path = "/browse?s=\(i.id)"
        case .place: path = "/browse?p=\(i.id)"
        case .theme: path = "/browse?th=\(i.id)"
        case .genre: path = "/browse?genre=\(i.id)"
        case .year: path = "/browse?y=\(i.id)"
        case .collection: path = "/collection/\(i.id)"
        // Podcast episodes and texts aren't routed in this build: open them on the site.
        case .podcastepisode, .text, .unknown: path = i.webUrl
        }
        return SearchResult(catNum: i.id, title: i.title, speaker: i.subtitle ?? "", imageUrl: i.image ?? "",
                            path: path, year: i.year ?? 0, centre: i.placeName ?? "", omOnly: i.omOnly,
                            durationSeconds: max(i.durationSeconds ?? 0, 0), talkCount: max(i.talkCount ?? 0, 0),
                            speakerSlug: i.speaker ?? "")
    }

    private static func toListPage(_ p: V2ListItemPage, titleOverride: String? = nil) -> ListPage {
        let title = (titleOverride?.isEmpty == false) ? titleOverride! : (p.title ?? "")
        return ListPage(items: p.items.map(toSearchResult), totalItems: p.paging.total, page: p.paging.page, title: title)
    }

    private static func toListPage(_ p: V2CollectionPage) -> ListPage {
        ListPage(items: p.items.map(toSearchResult), totalItems: p.paging.total, page: p.paging.page,
                 title: p.title, description: p.descriptionText ?? "", imageUrl: p.image ?? "",
                 children: p.children.map(toSearchResult), parentSlug: p.parent?.slug ?? "", parentTitle: p.parent?.title ?? "")
    }

    private static func toListPage(_ s: V2Series) -> ListPage {
        ListPage(items: s.members.map(toSearchResult), totalItems: s.members.count, page: 1,
                 title: s.title, description: s.blurbText, imageUrl: s.image ?? "",
                 hasRemaster: s.hasRemaster, omOnly: s.omOnly,
                 speaker: s.speaker?.name ?? s.speakers.first?.name ?? "", year: s.year ?? 0,
                 bannerUrl: s.marqueeImage ?? "", catNum: s.catNum,
                 speakers: s.speakers.map(\.name), speakerSlug: s.speaker?.slug ?? s.speakers.first?.slug ?? "")
    }

    private static func extractNum(_ path: String) -> String {
        (ContentSource.queryValue("num", in: path)?.removingPercentEncoding) ?? (ContentSource.queryValue("num", in: path) ?? path)
    }

    private static func listKind(_ type: String) -> V2ListKind? {
        switch type.lowercased().replacingOccurrences(of: "_", with: "") {
        case "latest": return .latest
        case "popular": return .popular
        case "titles": return .titles
        case "introductions": return .introductions
        case "meditation": return .meditation
        case "serieslatest": return .serieslatest
        case "seriessangharakshita": return .seriessangharakshita
        case "seriesotherspeakers": return .seriesotherspeakers
        case "allseries": return .allseries
        case "ordertalks", "order": return .ordertalks
        case "remastered": return .remastered
        default: return nil
        }
    }
}
