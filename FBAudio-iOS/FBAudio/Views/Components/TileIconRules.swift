import Foundation

/// Which icon goes on which tile (SPEC "Tile icon set"): at random, but icons of one family never
/// touch (corners included), an icon doesn't come back within `repeatGap` tiles, the least used go
/// first, and the rules carry on from one section of a screen to the next. Pure and unit-tested;
/// `TileIcons` keeps one selection per visit. Mirrors Android `TileIconRules`.
enum TileIconRules {
    static let repeatGap = 8
    /// With few icons a random selection can run into a corner; then the best of this many is used.
    private static let tries = 40

    struct Icon: Equatable {
        let id: String
        let family: String
        /// White opacity: finely detailed icons need more to look as strong as the solid ones.
        var opacity = 0.22
        /// Multiplies the usual icon square (0.72 x tile height).
        var scale = 1.0
        /// The icon's centre as a share of the tile's width.
        var centreX = 0.76
    }

    /// A tile that needs an icon, where it sits on the screen, and the family it must come from, if any.
    struct Place: Equatable {
        let key: String
        let row: Int
        let column: Int
        var family: String? = nil
    }

    /// Tiles that fill rows of `columns` from the top; `firstRow` continues below an earlier section.
    static func grid(_ keys: [String], columns: Int, firstRow: Int = 0, families: [String: String] = [:]) -> [Place] {
        keys.enumerated().map { i, k in Place(key: k, row: firstRow + i / columns, column: i % columns, family: families[k]) }
    }

    /// Tiles in `rows` rows that scroll sideways: they fill a column first, then the next one.
    static func sideways(_ keys: [String], rows: Int, firstRow: Int = 0, families: [String: String] = [:]) -> [Place] {
        keys.enumerated().map { i, k in Place(key: k, row: firstRow + i % rows, column: i / rows, family: families[k]) }
    }

    static func touch(_ a: Place, _ b: Place) -> Bool { abs(a.row - b.row) <= 1 && abs(a.column - b.column) <= 1 }

    /// An icon for every place, by its key. `places` is in reading order over the whole screen.
    /// Tiles in `kept` keep the icon they already have; then those tied to a family are placed, then
    /// the rest in order. Never fails for want of icons: with too few, repeats come closer together
    /// first, and only when every family is taken around a tile may two of a family touch.
    static func select(_ places: [Place], from icons: [Icon], random: inout TileIconRandom, kept: [String: Icon] = [:]) -> [String: Icon] {
        guard !icons.isEmpty else { return kept }
        var best = trySelect(places, icons, &random, kept)
        var bestFaults = faults(places, best)
        for _ in 1..<tries where bestFaults > 0 {
            let next = trySelect(places, icons, &random, kept)
            let nextFaults = faults(places, next)
            if nextFaults < bestFaults { best = next; bestFaults = nextFaults }
        }
        var out: [String: Icon] = [:]
        for (i, place) in places.enumerated() { out[place.key] = best[i] }
        return out
    }

    /// How far a selection is from the rules: 0 when they all hold; the closer a repeat, the worse.
    private static func faults(_ places: [Place], _ chosen: [Icon]) -> Int {
        var sum = 0
        for i in places.indices {
            for j in places.indices where j > i {
                if j - i <= repeatGap && chosen[i].id == chosen[j].id { sum += repeatGap + 1 - (j - i) }
                if chosen[i].family == chosen[j].family && touch(places[i], places[j]) { sum += 100 }
            }
        }
        return sum
    }

    private static func trySelect(_ places: [Place], _ icons: [Icon], _ random: inout TileIconRandom, _ kept: [String: Icon]) -> [Icon] {
        var chosen: [Icon?] = places.map { kept[$0.key] }

        func pick(_ i: Int) -> Icon {
            let place = places[i]
            var pool = icons.filter { place.family == nil || $0.family == place.family }
            if pool.isEmpty { pool = icons }
            let taken = Set(places.indices.filter { $0 != i && touch(places[$0], place) }.compactMap { chosen[$0]?.family })
            var calm = pool.filter { !taken.contains($0.family) }
            if calm.isEmpty { calm = pool }
            for gap in stride(from: repeatGap, through: 0, by: -1) {
                let near = Set((max(i - gap, 0)...min(i + gap, places.count - 1)).compactMap { chosen[$0]?.id })
                let options = calm.filter { !near.contains($0.id) }
                if options.isEmpty { continue }
                let uses = options.map { o in chosen.filter { $0?.id == o.id }.count }
                let least = uses.min() ?? 0
                let fewest = zip(options, uses).filter { $0.1 == least }.map { $0.0 }
                return fewest[random.next(fewest.count)]
            }
            return calm[random.next(calm.count)]
        }

        for i in places.indices where chosen[i] == nil && places[i].family != nil { chosen[i] = pick(i) }
        for i in places.indices where chosen[i] == nil { chosen[i] = pick(i) }
        return chosen.compactMap { $0 }
    }
}

/// SplitMix64, so that a seed gives the same selection on Android and iOS (and in both test suites).
struct TileIconRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next(_ bound: Int) -> Int {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        return Int(z % UInt64(bound))
    }
}
