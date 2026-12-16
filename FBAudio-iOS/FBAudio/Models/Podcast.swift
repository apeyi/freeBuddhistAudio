import Foundation

/// One of FBA's podcasts, with where else it can be followed. Mirrors Android `Podcast`.
struct Podcast: Codable, Equatable, Hashable, Identifiable {
    var slug = ""
    var title = ""
    var tagline = ""
    var description = ""
    var imageUrl = ""
    var rssUrl = ""
    var appleUrl = ""
    var spotifyUrl = ""
    var youtubeUrl = ""

    var id: String { slug }
}

/// An episode of a podcast. Mirrors Android `PodcastEpisode`.
struct PodcastEpisode: Codable, Equatable, Hashable, Identifiable {
    var id = ""
    /// The podcast's slug.
    var podcast = ""
    var title = ""
    var speaker = ""
    /// ISO date-time the episode came out ("2026-12-05T04:00:00Z").
    var publishedAt = ""
    var durationSeconds = 0
    var audioUrl = ""
    var imageUrl = ""
    var description = ""
}

/// A podcast with its latest episodes (an Explore row; My FBA shows the newest).
struct PodcastRow: Equatable, Identifiable {
    let podcast: Podcast
    let episodes: [PodcastEpisode]

    var id: String { podcast.slug }
}
