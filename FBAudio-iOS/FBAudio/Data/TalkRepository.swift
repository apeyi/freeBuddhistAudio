import Foundation

@MainActor
class TalkRepository: ObservableObject {
    static let shared = TalkRepository()

    private let persistence = PersistenceManager.shared
    private static let paged = "v2"

    /// `forceRefresh` bypasses the cache — used when signed in, so the talk carries
    /// the account's saved position and Order-only visibility. When the network
    /// fails, a cached copy (however old) is returned so downloads still open offline.
    func getTalkDetail(_ catNum: String, forceRefresh: Bool = false) async -> Talk? {
        let cached = persistence.getCachedTalk(catNum)
        if !forceRefresh, let cached, Self.isCurrentSchema(cached) { return cached }
        do {
            guard let fetched = try await V2Catalogue.getTalk(catNum) else { return nil }
            let talk = await TrackDurations.fillMissing(fetched)
            persistence.cacheTalk(talk, key: catNum)
            return talk
        } catch is OrderOnlyError {
            return nil
        } catch {
            return cached
        }
    }

    /// Talks cached before the app read them from /api/v2 are refetched once: their
    /// transcript link is a website address rather than the API marker, and their
    /// chapter ids may differ.
    nonisolated static func isCurrentSchema(_ talk: Talk) -> Bool {
        // Cached before the v1.0 talk page fields (banner, place…) came with the talk.
        if talk.extrasVersion < 1 { return false }
        if talk.tracks.isEmpty { return true }
        guard talk.tracks.contains(where: { !$0.trackId.isEmpty }) else { return false }
        if !talk.transcriptUrl.isEmpty, V2TalkMapper.catNumFromTranscriptUrl(talk.transcriptUrl) == nil { return false }
        // Chapters without a length are estimated from file sizes — refetch once.
        let known = talk.tracks.contains { $0.durationSeconds > 0 }
        let missing = talk.tracks.contains { $0.durationSeconds <= 0 }
        return !(known && missing)
    }

    func searchAudio(_ query: String, language: String? = nil) async throws -> [SearchResult] {
        try await V2Catalogue.searchTalks(query, language: language)
    }

    /// Talks related to `catNum`, for the talk page's Related talks tab and Up next.
    func getRelatedTalks(_ catNum: String) async -> [SearchResult] {
        ((try? await V2Catalogue.getRelatedTalks(catNum)) ?? []).filter { $0.catNum != catNum }
    }

    func searchSeries(_ query: String) async throws -> [SearchResult] {
        try await V2Catalogue.searchSeries(query)
    }

    func browseBySpeaker(_ name: String) async throws -> BrowsePage {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
        return try await getTalksByBrowseUrl("/browse?s=\(encoded)")
    }

    /// The Browse screen's fixed starting points.
    nonisolated static func browseCategories(currentYear: Int) -> [BrowseCategory] {
        var categories = [BrowseCategory(id: "Sangharakshita", name: "Sangharakshita", type: .sangharakshita, browseUrl: "sang://root")]
        for year in stride(from: currentYear, through: 2010, by: -1) {
            categories.append(BrowseCategory(id: "year_\(year)", name: "\(year)", type: .year,
                                             browseUrl: "\(V2TalkMapper.site)/browse?y=\(year)"))
        }
        return categories
    }

    func getBrowseCategories() -> [BrowseCategory] {
        Self.browseCategories(currentYear: Calendar.current.component(.year, from: Date()))
    }

    /// First page of a speaker / place / year listing or a whole series, addressed by its website URL.
    func getTalksByBrowseUrl(_ browseUrl: String) async throws -> BrowsePage {
        var path = browseUrl.trimmingCharacters(in: .whitespaces)
        if path.hasPrefix(V2TalkMapper.site) { path = String(path.dropFirst(V2TalkMapper.site.count)) }
        if path.hasPrefix("/series/") {
            let page = try await V2Catalogue.getPage(.series(path), page: 1)
            return BrowsePage(items: page.items, totalItems: page.items.count, apiBaseUrl: "", browseQueryString: path, title: page.title)
        }
        let page = try await V2Catalogue.getPage(.browse(path), page: 1)
        return BrowsePage(items: page.items, totalItems: page.totalItems, apiBaseUrl: Self.paged, browseQueryString: path, title: page.title)
    }

    /// Later pages of the list `getTalksByBrowseUrl` started; `startIndex` is 1-based.
    func fetchMoreItems(apiBaseUrl: String, browseQueryString: String, startIndex: Int, count: Int) async -> [SearchResult] {
        guard apiBaseUrl == Self.paged else { return [] }
        let page = (startIndex - 1) / ListPage.pageSize + 1
        return (try? await V2Catalogue.getPage(.browse(browseQueryString), page: page).items) ?? []
    }

    /// Transcript text for a talk. `transcriptUrl` is only a fallback source for the catNum.
    func fetchTranscript(_ transcriptUrl: String, catNum: String = "") async throws -> String {
        let cat = catNum.isEmpty ? V2TalkMapper.catNumFromTranscriptUrl(transcriptUrl) : catNum
        guard let cat, !cat.isEmpty else { throw URLError(.resourceUnavailable) }
        return try await V2Catalogue.getTranscriptText(cat)
    }

    /// Fresh fetch when signed in (saved position, Order-only visibility), cached otherwise.
    func getTalkDetailForPlayback(_ catNum: String) async -> Talk? {
        if AuthRepository.shared.isLoggedIn, let fresh = await getTalkDetail(catNum, forceRefresh: true) {
            return fresh
        }
        return await getTalkDetail(catNum)
    }
}
