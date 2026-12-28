import XCTest
@testable import FBAudio

/// SPEC "Tile icon set". Parity with Android TileIconRulesTest.
final class TileIconRulesTests: XCTestCase {
    private typealias Icon = TileIconRules.Icon
    private typealias Place = TileIconRules.Place

    private static func make(_ families: [(String, Int)]) -> [Icon] {
        families.flatMap { family, n in (1...n).map { Icon(id: "\(family)\($0)", family: family) } }
    }

    /// Shaped like the icons in the repo, and like the whole set of 18.
    private let twelve = TileIconRulesTests.make([("buddha", 3), ("meditator", 1), ("vajra", 3), ("lotus", 1), ("jewel", 2), ("bodhisattva", 1), ("stupa", 1)])
    private var eighteen: [Icon] {
        twelve + TileIconRulesTests.make([("wheel", 1), ("om", 1), ("vihara", 1)])
            + [Icon(id: "meditator2", family: "meditator"), Icon(id: "lotus2", family: "lotus"), Icon(id: "lotus3", family: "lotus")]
    }

    private func keys(_ n: Int, _ name: String = "t") -> [String] { (0..<n).map { "\(name)\($0)" } }

    private func select(_ places: [Place], _ icons: [Icon], seed: UInt64, kept: [String: Icon] = [:]) -> [String: Icon] {
        var random = TileIconRandom(seed: seed)
        return TileIconRules.select(places, from: icons, random: &random, kept: kept)
    }

    /// A screen of one to three sections in varied shapes, one tile of it tied to the Buddhas.
    private func randomScreen(_ r: inout TileIconRandom) -> [Place] {
        var out: [Place] = []
        for s in 0..<(1 + r.next(3)) {
            let k = keys(1 + r.next(30), "s\(s)-")
            let firstRow = (out.map(\.row).max() ?? -1) + 1
            let families: [String: String] = s == 0 ? [k[r.next(k.count)]: "buddha"] : [:]
            if r.next(2) == 0 {
                out += TileIconRules.grid(k, columns: 1 + r.next(3), firstRow: firstRow, families: families)
            } else {
                out += TileIconRules.sideways(k, rows: 1 + r.next(2), firstRow: firstRow, families: families)
            }
        }
        return out
    }

    private func touchingRelatives(_ places: [Place], _ chosen: [String: Icon]) -> Int {
        var n = 0
        for i in places.indices {
            for j in places.indices where j > i && TileIconRules.touch(places[i], places[j]) {
                if chosen[places[i].key]?.family == chosen[places[j].key]?.family { n += 1 }
            }
        }
        return n
    }

    private func closestRepeat(_ places: [Place], _ chosen: [String: Icon]) -> Int {
        var last: [String: Int] = [:]
        var closest = Int.max
        for (i, place) in places.enumerated() {
            guard let id = chosen[place.key]?.id else { continue }
            if let before = last[id] { closest = min(closest, i - before) }
            last[id] = i
        }
        return closest
    }

    func testWithTheWholeSetEveryRuleHoldsOnManyScreens() {
        for seed in 0..<500 {
            var r = TileIconRandom(seed: UInt64(seed))
            let places = randomScreen(&r)
            let chosen = TileIconRules.select(places, from: eighteen, random: &r)
            XCTAssertEqual(chosen.count, places.count)
            XCTAssertEqual(touchingRelatives(places, chosen), 0, "seed \(seed)")
            XCTAssertGreaterThan(closestRepeat(places, chosen), TileIconRules.repeatGap, "seed \(seed)")
            for place in places where place.family != nil { XCTAssertEqual(chosen[place.key]?.family, place.family) }
        }
    }

    func testWithOnlyThePublicIconsRelativesStillNeverTouch() {
        for seed in 0..<500 {
            var r = TileIconRandom(seed: UInt64(seed))
            let places = randomScreen(&r)
            let chosen = TileIconRules.select(places, from: twelve, random: &r)
            XCTAssertEqual(touchingRelatives(places, chosen), 0, "seed \(seed)")
            XCTAssertGreaterThanOrEqual(closestRepeat(places, chosen), 3, "seed \(seed)")
        }
    }

    func testHomeShowsEightDifferentIconsAndPeopleIsABuddha() {
        let places = TileIconRules.grid(keys(8), columns: 2, families: ["t5": "buddha"])
        for seed in 0..<500 {
            let chosen = select(places, twelve, seed: UInt64(seed))
            XCTAssertEqual(Set(chosen.values.map(\.id)).count, 8)
            XCTAssertEqual(chosen["t5"]?.family, "buddha")
        }
    }

    func testTheWholeSetGetsShown() {
        let chosen = select(TileIconRules.grid(keys(90), columns: 2), eighteen, seed: 4)
        for icon in eighteen {
            let uses = chosen.values.filter { $0.id == icon.id }.count
            XCTAssertTrue((3...7).contains(uses), "\(icon.id) \(uses)")
        }
    }

    func testTilesKeepTheirIconWhenMoreArrive() {
        let first = select(TileIconRules.grid(keys(8), columns: 2), twelve, seed: 1)
        let all = select(TileIconRules.grid(keys(14), columns: 2), twelve, seed: 99, kept: first)
        for (key, icon) in first { XCTAssertEqual(all[key], icon) }
        XCTAssertEqual(all.count, 14)
    }

    func testTooFewIconsNeverFail() {
        let places = TileIconRules.grid(keys(12), columns: 3, families: ["t4": "buddha"])
        XCTAssertEqual(select(places, [Icon(id: "only", family: "stupa")], seed: 1).count, 12)
        XCTAssertTrue(select(places, [], seed: 1).isEmpty)
        XCTAssertTrue(select([], twelve, seed: 1).isEmpty)
    }

    func testShapesOfTheScreen() {
        XCTAssertEqual(TileIconRules.grid(keys(3), columns: 2).map { [$0.row, $0.column] }, [[0, 0], [0, 1], [1, 0]])
        XCTAssertEqual(TileIconRules.sideways(keys(3), rows: 2, firstRow: 1).map { [$0.row, $0.column] }, [[1, 0], [2, 0], [1, 1]])
        XCTAssertTrue(TileIconRules.touch(Place(key: "a", row: 0, column: 0), Place(key: "b", row: 1, column: 1)))
        XCTAssertFalse(TileIconRules.touch(Place(key: "a", row: 0, column: 0), Place(key: "b", row: 0, column: 2)))
    }

    /// Pinned: Android has the same numbers, so both apps choose alike from the same seed.
    func testASeedGivesTheSameSelectionOnBothPlatforms() {
        var r = TileIconRandom(seed: 42)
        XCTAssertEqual((1...8).map { _ in r.next(1000) }, [413, 291, 858, 764, 250, 62, 925, 908])
        let places = TileIconRules.grid(keys(8), columns: 2, families: ["t5": "buddha"])
        let chosen = select(places, twelve, seed: 42)
        XCTAssertEqual(places.map { chosen[$0.key]?.id },
                       ["vajra3", "meditator1", "stupa1", "jewel2", "lotus1", "buddha2", "vajra2", "jewel1"])
    }

    /// The files as bundled in the app, which hosts these tests.
    func testTheSharedFilesAreCompleteAndReadable() throws {
        let folder = "fbaudio-shared/tile-icons"
        let listing = try XCTUnwrap(Bundle.main.url(forResource: "icons", withExtension: "json", subdirectory: folder))
        let icons = try TileIconArt.icons(Data(contentsOf: listing))
        XCTAssertEqual(icons.count, 12)
        XCTAssertEqual(icons.filter { $0.family == "buddha" }.count, 3)
        for icon in icons {
            XCTAssertTrue((0.22...0.40).contains(icon.opacity) && (1...1.12).contains(icon.scale), icon.id)
            let url = try XCTUnwrap(Bundle.main.url(forResource: icon.id, withExtension: "svg", subdirectory: folder), icon.id)
            let art = try XCTUnwrap(TileIconArt.parse(String(contentsOf: url, encoding: .utf8)), icon.id)
            XCTAssertTrue(art.shapes.allSatisfy(\.evenOdd), icon.id)
            let place = CGAffineTransform(a: art.scale, b: 0, c: 0, d: art.scale, tx: art.translateX, ty: art.translateY)
            let box = art.shapes.reduce(CGRect.null) { $0.union(SVGPathShape.parse($1.path).applying(place).boundingRect) }
            XCTAssertTrue(CGRect(x: -1, y: -1, width: 642, height: 642).contains(box), "\(icon.id) \(box)")
            XCTAssertGreaterThan(max(box.width, box.height), 400, icon.id)
        }
    }

    func testReadsTheTransformTheFillRuleAndTwoTones() throws {
        let svg = ##"<svg viewBox="0 0 640 640"><!--note--><g transform="translate(-35.5 -31) scale(1.25)"><path opacity=".4" d="M0 0L1 1Z"/><path fill-rule="evenodd" d="M2 2L3 3Z"/></g></svg>"##
        let art = try XCTUnwrap(TileIconArt.parse(svg))
        XCTAssertEqual([art.translateX, art.translateY, art.scale], [-35.5, -31, 1.25])
        XCTAssertEqual(art.shapes, [TileIconArt.Shape(path: "M0 0L1 1Z", evenOdd: false, opacity: 0.4),
                                    TileIconArt.Shape(path: "M2 2L3 3Z", evenOdd: true, opacity: 1)])
        XCTAssertNil(TileIconArt.parse("<svg></svg>"))
    }
}
