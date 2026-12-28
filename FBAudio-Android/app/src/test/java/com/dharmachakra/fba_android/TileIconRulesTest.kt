package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.ui.components.TileIconArt
import com.dharmachakra.fba_android.ui.components.TileIconRandom
import com.dharmachakra.fba_android.ui.components.TileIconRules
import com.dharmachakra.fba_android.ui.components.TileIconRules.Icon
import com.dharmachakra.fba_android.ui.components.TileIconRules.Place
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.abs

/** SPEC "Tile icon set". Parity with iOS TileIconRulesTests. */
class TileIconRulesTest {
    private fun set(vararg families: Pair<String, Int>) =
        families.flatMap { (f, n) -> (1..n).map { Icon("$f$it", f) } }

    /** Shaped like the icons in the repo, and like the whole set of 18. */
    private val twelve = set("buddha" to 3, "meditator" to 1, "vajra" to 3, "lotus" to 1, "jewel" to 2, "bodhisattva" to 1, "stupa" to 1)
    private val eighteen = twelve + set("wheel" to 1, "om" to 1, "vihara" to 1) +
        listOf(Icon("meditator2", "meditator"), Icon("lotus2", "lotus"), Icon("lotus3", "lotus"))

    private fun keys(n: Int, name: String = "t") = (0 until n).map { "$name$it" }

    /** A screen of one to three sections in varied shapes, one tile of it tied to the Buddhas. */
    private fun randomScreen(r: TileIconRandom): List<Place> {
        val out = mutableListOf<Place>()
        repeat(1 + r.next(3)) { s ->
            val k = keys(1 + r.next(30), "s$s-")
            val firstRow = out.maxOfOrNull { it.row + 1 } ?: 0
            val families = if (s == 0) mapOf(k[r.next(k.size)] to "buddha") else emptyMap()
            out += if (r.next(2) == 0) TileIconRules.grid(k, 1 + r.next(3), firstRow, families)
            else TileIconRules.sideways(k, 1 + r.next(2), firstRow, families)
        }
        return out
    }

    private fun touchingRelatives(places: List<Place>, chosen: Map<String, Icon>) = places.indices.sumOf { i ->
        (i + 1 until places.size).count { j ->
            TileIconRules.touch(places[i], places[j]) && chosen[places[i].key]!!.family == chosen[places[j].key]!!.family
        }
    }

    private fun closestRepeat(places: List<Place>, chosen: Map<String, Icon>): Int {
        val ids = places.map { chosen[it.key]!!.id }
        return ids.indices.minOf { i -> (i + 1 until ids.size).firstOrNull { ids[it] == ids[i] }?.minus(i) ?: Int.MAX_VALUE }
    }

    @Test fun withTheWholeSetEveryRuleHoldsOnManyScreens() {
        repeat(3000) { seed ->
            val r = TileIconRandom(seed.toLong())
            val places = randomScreen(r)
            val chosen = TileIconRules.select(places, eighteen, r)
            assertEquals(places.size, chosen.size)
            assertEquals("seed $seed", 0, touchingRelatives(places, chosen))
            assertTrue("seed $seed", closestRepeat(places, chosen) > TileIconRules.REPEAT_GAP)
            places.filter { it.family != null }.forEach { assertEquals(it.family, chosen[it.key]!!.family) }
        }
    }

    @Test fun withOnlyThePublicIconsRelativesStillNeverTouch() {
        repeat(3000) { seed ->
            val r = TileIconRandom(seed.toLong())
            val places = randomScreen(r)
            val chosen = TileIconRules.select(places, twelve, r)
            assertEquals("seed $seed", 0, touchingRelatives(places, chosen))
            assertTrue("seed $seed", closestRepeat(places, chosen) >= 3)
        }
    }

    @Test fun homeShowsEightDifferentIconsAndPeopleIsABuddha() {
        val places = TileIconRules.grid(keys(8), columns = 2, families = mapOf("t5" to "buddha"))
        repeat(500) { seed ->
            val chosen = TileIconRules.select(places, twelve, TileIconRandom(seed.toLong()))
            assertEquals(8, chosen.values.map { it.id }.toSet().size)
            assertEquals("buddha", chosen["t5"]!!.family)
        }
    }

    @Test fun theWholeSetGetsShown() {
        val chosen = TileIconRules.select(TileIconRules.grid(keys(90), 2), eighteen, TileIconRandom(4))
        val uses = eighteen.map { i -> chosen.values.count { it.id == i.id } }
        assertTrue(uses.toString(), uses.min() >= 3 && uses.max() <= 7)
    }

    @Test fun tilesKeepTheirIconWhenMoreArrive() {
        val first = TileIconRules.select(TileIconRules.grid(keys(8), 2), twelve, TileIconRandom(1))
        val all = TileIconRules.select(TileIconRules.grid(keys(14), 2), twelve, TileIconRandom(99), kept = first)
        first.forEach { (k, icon) -> assertEquals(icon, all[k]) }
        assertEquals(14, all.size)
    }

    @Test fun tooFewIconsNeverFail() {
        val places = TileIconRules.grid(keys(12), 3, families = mapOf("t4" to "buddha"))
        assertEquals(12, TileIconRules.select(places, listOf(Icon("only", "stupa")), TileIconRandom(1)).size)
        assertTrue(TileIconRules.select(places, emptyList(), TileIconRandom(1)).isEmpty())
        assertTrue(TileIconRules.select(emptyList(), twelve, TileIconRandom(1)).isEmpty())
    }

    @Test fun shapesOfTheScreen() {
        assertEquals(listOf(0 to 0, 0 to 1, 1 to 0), TileIconRules.grid(keys(3), 2).map { it.row to it.column })
        assertEquals(listOf(1 to 0, 2 to 0, 1 to 1), TileIconRules.sideways(keys(3), 2, firstRow = 1).map { it.row to it.column })
        assertTrue(TileIconRules.touch(Place("a", 0, 0), Place("b", 1, 1)))
        assertFalse(TileIconRules.touch(Place("a", 0, 0), Place("b", 0, 2)))
    }

    /** Pinned: iOS has the same numbers, so both apps choose alike from the same seed. */
    @Test fun aSeedGivesTheSameSelectionOnBothPlatforms() {
        val r = TileIconRandom(42)
        assertEquals(PINNED_NUMBERS, (1..8).map { r.next(1000) })
        val places = TileIconRules.grid(keys(8), columns = 2, families = mapOf("t5" to "buddha"))
        val chosen = TileIconRules.select(places, twelve, TileIconRandom(42))
        assertEquals(PINNED_SELECTION, places.map { chosen[it.key]!!.id })
        assertNotEquals(chosen, TileIconRules.select(places, twelve, TileIconRandom(43)))
    }

    private val shared = File("../../fbaudio-shared/tile-icons")

    @Test fun theSharedFilesAreCompleteAndReadable() {
        val icons = TileIconArt.icons(File(shared, "icons.json").readText())
        assertEquals(12, icons.size)
        assertEquals(3, icons.count { it.family == "buddha" })
        assertEquals(shared.listFiles { f -> f.extension == "svg" }!!.map { it.nameWithoutExtension }.toSet(), icons.map { it.id }.toSet())
        icons.forEach { icon ->
            assertTrue(icon.id, icon.opacity in 0.22f..0.40f && icon.scale in 1f..1.12f && abs(icon.centreX - 0.76f) < 0.07f)
            val art = TileIconArt.parse(File(shared, "${icon.id}.svg").readText())!!
            assertTrue(icon.id, art.scale > 1f && art.shapes.all { it.evenOdd && it.path.startsWith("M") })
        }
    }

    @Test fun readsTheTransformTheFillRuleAndTwoTones() {
        val art = TileIconArt.parse(
            """<svg viewBox="0 0 640 640"><!--note--><g transform="translate(-35.5 -31) scale(1.25)"><path opacity=".4" d="M0 0L1 1Z"/><path fill-rule="evenodd" d="M2 2L3 3Z"/></g></svg>""",
        )!!
        assertEquals(listOf(-35.5f, -31f, 1.25f), listOf(art.translateX, art.translateY, art.scale))
        assertEquals(listOf(TileIconArt.Shape("M0 0L1 1Z", false, 0.4f), TileIconArt.Shape("M2 2L3 3Z", true, 1f)), art.shapes)
        assertNull(TileIconArt.parse("<svg></svg>"))
    }

    private companion object {
        val PINNED_NUMBERS = listOf(413, 291, 858, 764, 250, 62, 925, 908)
        val PINNED_SELECTION = listOf("vajra3", "meditator1", "stupa1", "jewel2", "lotus1", "buddha2", "vajra2", "jewel1")
    }
}
