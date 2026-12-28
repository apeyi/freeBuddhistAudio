import Foundation

/// Reads the shared icon files (`fbaudio-shared/tile-icons`): `icons.json` and the plain SVGs, which
/// hold one group with a translate and a scale around their paths. Pure and unit-tested. Mirrors
/// Android `TileIconArt`.
struct TileIconArt: Equatable {
    /// One path; `opacity` is the softer layer of a two-tone icon.
    struct Shape: Equatable {
        let path: String
        let evenOdd: Bool
        let opacity: Double
    }

    /// The side of the square every icon is drawn in.
    static let size = 640.0

    let translateX: Double
    let translateY: Double
    let scale: Double
    let shapes: [Shape]

    static func parse(_ svg: String) -> TileIconArt? {
        let shapes: [Shape] = matches(#"<path\b([^>]*)>"#, in: svg).compactMap { groups in
            guard let d = attribute("d", in: groups[0]) else { return nil }
            return Shape(path: d, evenOdd: attribute("fill-rule", in: groups[0]) == "evenodd",
                         opacity: attribute("opacity", in: groups[0]).flatMap(Double.init) ?? 1)
        }
        if shapes.isEmpty { return nil }
        let transform = #"<g\b[^>]*\btransform="translate\(([-\d.]+)[ ,]+([-\d.]+)\)\s*scale\(([-\d.]+)\)""#
        let t = matches(transform, in: svg).first?.compactMap { Double($0) } ?? []
        return t.count == 3 ? TileIconArt(translateX: t[0], translateY: t[1], scale: t[2], shapes: shapes)
            : TileIconArt(translateX: 0, translateY: 0, scale: 1, shapes: shapes)
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        matches("\\s\(name)=\"([^\"]*)\"", in: tag).first?[0]
    }

    /// The captured groups of every match.
    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { m in
            (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
        }
    }

    private struct Listing: Decodable { let icons: [Entry] }
    private struct Entry: Decodable {
        let id: String
        let family: String
        let opacity: Double?
        let scale: Double?
        let centreX: Double?
    }

    /// The icons a folder's `icons.json` lists.
    static func icons(_ listing: Data) throws -> [TileIconRules.Icon] {
        try JSONDecoder().decode(Listing.self, from: listing).icons.map {
            TileIconRules.Icon(id: $0.id, family: $0.family, opacity: $0.opacity ?? 0.22, scale: $0.scale ?? 1, centreX: $0.centreX ?? 0.76)
        }
    }
}
