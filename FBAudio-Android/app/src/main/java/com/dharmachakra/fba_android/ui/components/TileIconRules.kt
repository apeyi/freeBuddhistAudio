package com.dharmachakra.fba_android.ui.components

import kotlin.math.abs

/**
 * Which icon goes on which tile (SPEC "Tile icon set"): at random, but icons of one family never
 * touch (corners included), an icon doesn't come back within [REPEAT_GAP] tiles, the least used go
 * first, and the rules carry on from one section of a screen to the next. Pure and unit-tested;
 * [TileIcons] keeps one selection per visit. Mirrors iOS `TileIconRules`.
 */
object TileIconRules {
    const val REPEAT_GAP = 8
    /** With few icons a random selection can run into a corner; then the best of this many is used. */
    private const val TRIES = 40

    data class Icon(
        val id: String,
        val family: String,
        /** White opacity: finely detailed icons need more to look as strong as the solid ones. */
        val opacity: Float = 0.22f,
        /** Multiplies the usual icon square (0.72 x tile height). */
        val scale: Float = 1f,
        /** The icon's centre as a share of the tile's width. */
        val centreX: Float = 0.76f,
    )

    /** A tile that needs an icon, where it sits on the screen, and the family it must come from, if any. */
    data class Place(val key: String, val row: Int, val column: Int, val family: String? = null)

    /** Tiles that fill rows of [columns] from the top; [firstRow] continues below an earlier section. */
    fun grid(keys: List<String>, columns: Int, firstRow: Int = 0, families: Map<String, String> = emptyMap()): List<Place> =
        keys.mapIndexed { i, k -> Place(k, firstRow + i / columns, i % columns, families[k]) }

    /** Tiles in [rows] rows that scroll sideways: they fill a column first, then the next one. */
    fun sideways(keys: List<String>, rows: Int, firstRow: Int = 0, families: Map<String, String> = emptyMap()): List<Place> =
        keys.mapIndexed { i, k -> Place(k, firstRow + i % rows, i / rows, families[k]) }

    fun touch(a: Place, b: Place): Boolean = abs(a.row - b.row) <= 1 && abs(a.column - b.column) <= 1

    /**
     * An icon for every place, by its key. [places] is in reading order over the whole screen.
     * Tiles in [kept] keep the icon they already have; then those tied to a family are placed, then
     * the rest in order. Never fails for want of icons: with too few, repeats come closer together
     * first, and only when every family is taken around a tile may two of a family touch.
     */
    fun select(
        places: List<Place>,
        icons: List<Icon>,
        random: TileIconRandom,
        kept: Map<String, Icon> = emptyMap(),
    ): Map<String, Icon> {
        if (icons.isEmpty()) return kept
        var best = trySelect(places, icons, random, kept)
        var bestFaults = faults(places, best)
        repeat(TRIES - 1) {
            if (bestFaults == 0) return@repeat
            val next = trySelect(places, icons, random, kept)
            val nextFaults = faults(places, next)
            if (nextFaults < bestFaults) { best = next; bestFaults = nextFaults }
        }
        return places.indices.associate { places[it].key to best[it] }
    }

    /** How far a selection is from the rules: 0 when they all hold; the closer a repeat, the worse. */
    private fun faults(places: List<Place>, chosen: List<Icon>): Int = places.indices.sumOf { i ->
        (i + 1 until places.size).sumOf { j ->
            val repeats = if (j - i <= REPEAT_GAP && chosen[i].id == chosen[j].id) REPEAT_GAP + 1 - (j - i) else 0
            val touches = if (chosen[i].family == chosen[j].family && touch(places[i], places[j])) 100 else 0
            repeats + touches
        }
    }

    private fun trySelect(places: List<Place>, icons: List<Icon>, random: TileIconRandom, kept: Map<String, Icon>): List<Icon> {
        val chosen = arrayOfNulls<Icon>(places.size)
        places.forEachIndexed { i, p -> chosen[i] = kept[p.key] }

        fun pick(i: Int): Icon {
            val place = places[i]
            val pool = icons.filter { place.family == null || it.family == place.family }.ifEmpty { icons }
            val taken = places.indices.filter { it != i && touch(places[it], place) }.mapNotNull { chosen[it]?.family }
            val calm = pool.filter { it.family !in taken }.ifEmpty { pool }
            for (gap in REPEAT_GAP downTo 0) {
                val near = (i - gap..i + gap).mapNotNull { chosen.getOrNull(it)?.id }
                val options = calm.filter { it.id !in near }
                if (options.isEmpty()) continue
                val uses = options.map { o -> chosen.count { it?.id == o.id } }
                val fewest = options.filterIndexed { n, _ -> uses[n] == uses.min() }
                return fewest[random.next(fewest.size)]
            }
            return calm[random.next(calm.size)]
        }

        places.indices.filter { chosen[it] == null && places[it].family != null }.forEach { chosen[it] = pick(it) }
        places.indices.filter { chosen[it] == null }.forEach { chosen[it] = pick(it) }
        return chosen.map { it!! }
    }
}

/** SplitMix64, so that a seed gives the same selection on Android and iOS (and in both test suites). */
class TileIconRandom(seed: Long) {
    private var state = seed.toULong()

    fun next(bound: Int): Int {
        state += 0x9E3779B97F4A7C15uL
        var z = state
        z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
        z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
        z = z xor (z shr 31)
        return (z % bound.toULong()).toInt()
    }
}
