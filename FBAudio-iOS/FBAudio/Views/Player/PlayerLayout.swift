import CoreGraphics

/// Where the full-screen player puts its parts (pure, unit-tested): play and pause must be in
/// view without scrolling, on a small phone and with the phone on its side.
struct PlayerLayout: Equatable {
    /// Artwork and title on the left, the controls on the right.
    let sideBySide: Bool
    let artworkHeight: CGFloat

    private static let fullArtwork: CGFloat = 272
    /// The height at which everything down to the play button fits under the full artwork.
    private static let fullHeight: CGFloat = 740

    static func forSize(width: CGFloat, height: CGFloat) -> PlayerLayout {
        if width > height && height < 500 {
            return PlayerLayout(sideBySide: true, artworkHeight: min(max(height * 0.42, 110), 200))
        }
        let missing = max(fullHeight - height, 0)
        return PlayerLayout(sideBySide: false, artworkHeight: max(fullArtwork - missing, 140))
    }
}
