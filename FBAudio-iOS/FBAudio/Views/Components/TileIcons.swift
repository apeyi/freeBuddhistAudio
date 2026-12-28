import SwiftUI

/// The tile icons and this visit's selection: chosen when a screen first shows its tiles and kept
/// until the app is started again, so tiles don't change while someone scrolls or goes back.
/// Mirrors Android `TileIcons`.
@MainActor
enum TileIcons {
    /// Folders in the app's copy of `fbaudio-shared`; the second may be missing.
    private static let folders = ["tile-icons", "tile-icons-private"]

    private static var random = TileIconRandom(seed: UInt64.random(in: .min ... .max))
    private static var visit: [String: TileIconRules.Icon] = [:]
    private static var opened: [String: TileIconRules.Icon] = [:]
    private static var files: [String: URL] = [:]
    private static var drawings: [String: [Layer]] = [:]

    /// A path in the icon's 640 x 640 square, with its own opacity.
    struct Layer { let path: Path; let evenOdd: Bool; let opacity: Double }

    private static let icons: [TileIconRules.Icon] = folders.flatMap { folder -> [TileIconRules.Icon] in
        let directory = "fbaudio-shared/\(folder)"
        guard let url = Bundle.main.url(forResource: "icons", withExtension: "json", subdirectory: directory),
              let data = try? Data(contentsOf: url), let listed = try? TileIconArt.icons(data) else { return [] }
        for icon in listed { files[icon.id] = Bundle.main.url(forResource: icon.id, withExtension: "svg", subdirectory: directory) }
        return listed
    }

    /// The icons for a screen's tiles, by key: the ones it already has, and new ones for the rest.
    static func forTiles(_ places: [TileIconRules.Place]) -> [String: TileIconRules.Icon] {
        let keys = Set(places.map(\.key))
        let kept = visit.filter { keys.contains($0.key) }
        if kept.count == keys.count { return kept }
        let chosen = TileIconRules.select(places, from: icons, random: &random, kept: kept)
        visit.merge(chosen) { _, new in new }
        return chosen
    }

    /// Home's Collections grid.
    static func forHome(_ tiles: [TileArt.HomeTile]) -> [String: TileIconRules.Icon] {
        var families: [String: String] = [:]
        for tile in tiles { families[homeKey(tile)] = tile.iconFamily }
        return forTiles(TileIconRules.grid(tiles.map(homeKey), columns: 2, families: families))
    }

    static func homeKey(_ tile: TileArt.HomeTile) -> String { "home:\(tile.title)" }

    /// Remember the icon of the tile that was tapped, for the collection's page; nil when it had none.
    static func tapped(_ slug: String, _ icon: TileIconRules.Icon?) { opened[slug] = icon }

    /// A collection page's header: the icon of the tapped tile, else of its tile on Home, if it has one.
    static func forHeader(_ slug: String) -> TileIconRules.Icon? {
        if let icon = opened[slug] { return icon }
        guard let tile = TileArt.homeTileFor(slug) else { return nil }
        return forHome(TileArt.homeTiles.filter { !$0.orderOnly })[homeKey(tile)]
    }

    static func drawing(_ icon: TileIconRules.Icon) -> [Layer] {
        if let known = drawings[icon.id] { return known }
        var layers: [Layer] = []
        if let url = files[icon.id], let svg = try? String(contentsOf: url, encoding: .utf8), let art = TileIconArt.parse(svg) {
            let place = CGAffineTransform(a: art.scale, b: 0, c: 0, d: art.scale, tx: art.translateX, ty: art.translateY)
            layers = art.shapes.map { Layer(path: SVGPathShape.parse($0.path).applying(place), evenOdd: $0.evenOdd, opacity: $0.opacity) }
        }
        drawings[icon.id] = layers
        return layers
    }
}

/// The white icon alone, filling its square. Decorative: the tile's title is the label.
struct TileIcon: View {
    let icon: TileIconRules.Icon

    var body: some View {
        let layers = TileIcons.drawing(icon)
        Canvas { context, size in
            context.scaleBy(x: size.width / TileIconArt.size, y: size.height / TileIconArt.size)
            for layer in layers {
                context.fill(layer.path, with: .color(.white.opacity(icon.opacity * layer.opacity)), style: FillStyle(eoFill: layer.evenOdd))
            }
        }
        .accessibilityHidden(true)
    }
}
