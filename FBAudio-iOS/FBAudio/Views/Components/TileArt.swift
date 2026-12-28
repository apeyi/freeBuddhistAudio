import SwiftUI

/// Generated tile artwork (SPEC "Tile artwork", tokens.json `artwork`): colour sets and placement,
/// pure so it's unit-tested; `TileArtwork` draws it. Which icon a tile gets: `TileIconRules`.
/// Mirrors Android `TileArt`.
enum TileArt {
    struct Colors: Equatable { let main: UInt32; let partner: UInt32; let glow: UInt32 }
    struct Wash: Equatable { let x: Double; let y: Double }
    struct HomeTile {
        let title: String
        let colors: Colors
        let wash: Wash
        var orderOnly = false
        /// The family its icon must come from; any icon when nil.
        var iconFamily: String? = nil
    }

    static let washes = [Wash(x: -0.035, y: -0.035), Wash(x: 0.262, y: -0.214), Wash(x: -0.163, y: 0.259)]

    static let homeTiles: [HomeTile] = [
        HomeTile(title: "Introducing Buddhism", colors: Colors(main: 0x979DFB, partner: 0xFF42D3, glow: 0x00ADEF), wash: washes[0]),
        HomeTile(title: "Meditation & mindfulness", colors: Colors(main: 0x5ABA83, partner: 0x00ADEF, glow: 0x979DFB), wash: washes[1]),
        HomeTile(title: "Latest talks & meditations", colors: Colors(main: 0xEC5E2B, partner: 0xD13D7F, glow: 0xEA1221), wash: washes[2]),
        HomeTile(title: "Themes", colors: Colors(main: 0x00ADEF, partner: 0x8B3DF6, glow: 0xFF42D3), wash: washes[1]),
        HomeTile(title: "Series", colors: Colors(main: 0x659CAE, partner: 0x979DFB, glow: 0x5ABA83), wash: washes[0]),
        HomeTile(title: "People", colors: Colors(main: 0xEA1221, partner: 0xFF42D3, glow: 0xEC5E2B), wash: washes[1], iconFamily: "buddha"),
        HomeTile(title: "Places", colors: Colors(main: 0x3E8C27, partner: 0x659CAE, glow: 0x5ABA83), wash: washes[2]),
        HomeTile(title: "Order talks", colors: Colors(main: 0x006AA3, partner: 0x00ADEF, glow: 0x979DFB), wash: washes[0], orderOnly: true),
    ]

    static let rainbow: [Colors] = [
        Colors(main: 0xEA1221, partner: 0xFF42D3, glow: 0xFFC93C), Colors(main: 0xEC5E2B, partner: 0xFFC93C, glow: 0xFF42D3),
        Colors(main: 0x5ABA83, partner: 0xFFC93C, glow: 0xEC5E2B), Colors(main: 0x5ABA83, partner: 0x00ADEF, glow: 0xFFC93C),
        Colors(main: 0x659CAE, partner: 0x5ABA83, glow: 0xFFC93C), Colors(main: 0x00ADEF, partner: 0x979DFB, glow: 0x5ABA83),
        Colors(main: 0x979DFB, partner: 0xFF42D3, glow: 0x00ADEF), Colors(main: 0x8B3DF6, partner: 0xFF42D3, glow: 0x979DFB),
        Colors(main: 0xD13D7F, partner: 0x8B3DF6, glow: 0xFF42D3), Colors(main: 0xFF42D3, partner: 0xEC5E2B, glow: 0xFFC93C),
    ]

    static let symbolSafe: [Colors] = [
        Colors(main: 0xEA1221, partner: 0xFF42D3, glow: 0xEC5E2B), Colors(main: 0xEC5E2B, partner: 0xFF42D3, glow: 0xEA1221),
        Colors(main: 0x5ABA83, partner: 0x00ADEF, glow: 0x979DFB), Colors(main: 0x659CAE, partner: 0x5ABA83, glow: 0x00ADEF),
        Colors(main: 0xFF42D3, partner: 0xEC5E2B, glow: 0x979DFB),
    ]

    static func rainbowAt(_ index: Int, start: Int) -> Colors { rainbow[((start + index) % rainbow.count + rainbow.count) % rainbow.count] }
    static func symbolSafeAt(_ index: Int, start: Int) -> Colors { symbolSafe[((start + index) % symbolSafe.count + symbolSafe.count) % symbolSafe.count] }

    static func washAt(_ index: Int) -> Wash { washes[(index % washes.count + washes.count) % washes.count] }

    /// The Home tile a top-level collection page takes its colours and icon from, if it has one.
    static func homeTileFor(_ slug: String) -> HomeTile? {
        switch slug.lowercased() {
        case "introducing-buddhism": return homeTiles[0]
        case "meditation-mindfulness": return homeTiles[1]
        default: return nil
        }
    }

    /// Sub-collection tiles step through the rainbow from their parent's place, so neighbours differ.
    static func childColors(parentSlug: String, index: Int) -> Colors { rainbowAt(index, start: startFor(parentSlug)) }

    /// A collection's place in the rainbow, from its slug, so its tile and its page header always
    /// share one colour set. The same sum on both platforms (no platform hash).
    static func startFor(_ slug: String) -> Int {
        var h = 7
        for b in slug.lowercased().utf8 { h = (h * 31 + Int(b)) % 1_000_003 }
        return h % rainbow.count
    }

    static let yellow: UInt32 = 0xFFC93C
    /// The icon's square as a share of the tile's height, before the icon's own scale.
    static let iconHeight = 0.72
    static let iconCentreY = 0.44
    /// Theme titles wrap at this width, so long ones take two lines clear of the icon.
    static let themeTitleWidth = 100.0
}

/// Draws a generated tile: main colour into its partner along the diagonal, a broad glow of the
/// third colour bottom right, the main colour again bottom left, a soft white wash clear of the
/// icon and title, then one white icon (`TileIcon`, decorative) and the title. Mirrors Android `TileArtwork`.
struct TileArtwork: View {
    let colors: TileArt.Colors
    var icon: TileIconRules.Icon? = nil
    var wash: TileArt.Wash = TileArt.washes[0]
    var title: String? = nil
    var caption: String? = nil
    var titleWidth: Double? = nil

    var body: some View {
        let main = Color(hex: colors.main), partner = Color(hex: colors.partner), glow = Color(hex: colors.glow)
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                LinearGradient(stops: [.init(color: main, location: 0.143), .init(color: partner, location: 0.571),
                                       .init(color: partner, location: 0.857)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                EllipticalGradient(stops: [.init(color: glow, location: 0), .init(color: glow.opacity(0.85), location: 0.35),
                                           .init(color: glow.opacity(0.35), location: 0.7), .init(color: glow.opacity(0), location: 1)],
                                   center: UnitPoint(x: 1, y: 0.95), startRadiusFraction: 0, endRadiusFraction: 0.70)
                EllipticalGradient(stops: [.init(color: main.opacity(0.7), location: 0), .init(color: main.opacity(0.35), location: 0.5),
                                           .init(color: main.opacity(0), location: 1)],
                                   center: UnitPoint(x: 0, y: 1), startRadiusFraction: 0, endRadiusFraction: 0.45)
                EllipticalGradient(stops: [.init(color: .white.opacity(0.85), location: 0), .init(color: .white.opacity(0.765), location: 0.3),
                                           .init(color: .white.opacity(0.3825), location: 0.6), .init(color: .white.opacity(0), location: 1)],
                                   center: UnitPoint(x: wash.x, y: wash.y), startRadiusFraction: 0, endRadiusFraction: 0.675)
                if let icon {
                    let side = geo.size.height * TileArt.iconHeight * icon.scale
                    TileIcon(icon: icon)
                        .frame(width: side, height: side)
                        .position(x: geo.size.width * icon.centreX, y: geo.size.height * TileArt.iconCentreY)
                }
                if let caption {
                    Text(caption).font(.caption2).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(14)
                }
                if let title {
                    Text(title).font(.callout.weight(.medium)).foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: titleWidth.map { CGFloat($0) }, alignment: .leading)
                        .padding(.horizontal, 14).padding(.bottom, 12)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Where a featured post opens (pure, tested): talks and series natively, the Digital Legacy page
/// natively, anything else on the website. Mirrors Android `FeaturedLink`.
enum FeaturedTarget: Equatable { case talk(String), series(String), digitalLegacy, web(String) }

enum FeaturedLink {
    static func target(_ url: String) -> FeaturedTarget {
        let num = ContentSource.queryValue("num", in: url)
        if url.contains("/audio/details"), let num { return .talk(num) }
        if url.contains("/series/details"), let num { return .series(num) }
        if url.range(of: #"/digital-legacy/?($|[?#])"#, options: .regularExpression) != nil { return .digitalLegacy }
        return .web(url)
    }

    /// FBA's `#RRGGBB` for a post's band, or nil when there is none (or it isn't a colour).
    static func bandColor(_ hex: String) -> UInt32? {
        let h = hex.trimmingCharacters(in: .whitespaces)
        guard h.count == 7, h.hasPrefix("#"), let v = UInt32(h.dropFirst(), radix: 16) else { return nil }
        return v
    }

    /// True when white text would be hard to read on `rgb` (e.g. the remaster gold): use black.
    static func needsDarkText(_ rgb: UInt32) -> Bool {
        func channel(_ shift: UInt32) -> Double {
            let c = Double((rgb >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        // Contrast of white on the band below 3:1 (WCAG's floor for large bold text).
        return 1.05 / (luminance + 0.05) < 3.0
    }
}
