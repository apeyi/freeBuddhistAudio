import Foundation

/// What the CarPlay lists show. Pure, unit-tested; the menu itself is `CarPlayMenu`.
/// The same four lists as Android Auto (`LibraryTree`).
enum CarPlayRules {

    /// A talk in a CarPlay list.
    struct Row: Equatable {
        let catNum: String
        let title: String
        let subtitle: String
        let imageUrl: String
    }

    static let maxRecent = 20
    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 1.75, 2]

    /// Recently listened, most recent first.
    static func recent(_ list: [PersistenceManager.RecentlyListened]) -> [Row] {
        list.sorted { $0.timestamp > $1.timestamp }.prefix(maxRecent).map {
            Row(catNum: $0.catNum, title: $0.title, subtitle: $0.speaker, imageUrl: $0.imageUrl)
        }
    }

    /// Finished audio downloads by title. A transcript has nothing to play.
    static func downloads(_ list: [DownloadManager.DownloadState]) -> [Row] {
        list.filter { $0.status == .complete && !$0.transcriptOnly }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { Row(catNum: $0.catNum, title: $0.title, subtitle: $0.speaker, imageUrl: $0.imageUrl) }
    }

    /// The talks of a list page, each once.
    static func talks(_ items: [SearchResult]) -> [Row] {
        var seen = Set<String>()
        return items.filter { $0.isTalk && seen.insert($0.catNum).inserted }.map {
            Row(catNum: $0.catNum, title: $0.title, subtitle: $0.speaker, imageUrl: $0.imageUrl)
        }
    }

    /// The speed button steps through the player's speeds and starts again after the fastest.
    static func nextSpeed(after speed: Float) -> Float {
        speeds.first { $0 > speed + 0.01 } ?? speeds[0]
    }
}
