package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.player.UpNextRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UpNextRulesTest {
    private fun talk(catNum: String) = SearchResult(catNum, "Talk $catNum", "Speaker", "", "/audio/details?num=$catNum")
    private fun series(catNum: String) = SearchResult(catNum, "Series $catNum", "Speaker", "", "/series/details?num=$catNum")

    @Test
    fun `a talk in a series is followed by the next talk of the series`() {
        val pick = UpNextRules.pick("B", listOf(talk("A"), talk("B"), talk("C")), listOf(talk("R1"), talk("R2"), talk("R3")))!!
        assertEquals("C", pick.next.catNum)
        assertEquals(listOf("R1", "R2"), pick.more.map { it.catNum })
    }

    @Test
    fun `the last talk of a series and a single talk are followed by a related talk`() {
        val last = UpNextRules.pick("C", listOf(talk("A"), talk("B"), talk("C")), listOf(talk("R1"), talk("R2"), talk("R3")))!!
        assertEquals("R1", last.next.catNum)
        assertEquals(listOf("R2", "R3"), last.more.map { it.catNum })
        val single = UpNextRules.pick("X", emptyList(), listOf(talk("R1")))!!
        assertEquals("R1", single.next.catNum)
        assertEquals(emptyList<String>(), single.more.map { it.catNum })
    }

    @Test
    fun `the finished talk, repeats and non-talks are never offered`() {
        val pick = UpNextRules.pick("X", emptyList(), listOf(talk("X"), series("S1"), talk("R1"), talk("R1"), talk("R2")))!!
        assertEquals("R1", pick.next.catNum)
        assertEquals(listOf("R2"), pick.more.map { it.catNum })
        // The next talk of the series is not repeated under "More related talks".
        val inSeries = UpNextRules.pick("A", listOf(talk("A"), talk("B")), listOf(talk("B"), talk("R1")))!!
        assertEquals("B", inSeries.next.catNum)
        assertEquals(listOf("R1"), inSeries.more.map { it.catNum })
    }

    @Test
    fun `nothing to offer`() {
        assertNull(UpNextRules.pick("X", emptyList(), emptyList()))
        assertNull(UpNextRules.pick("X", listOf(talk("X")), listOf(talk("X"))))
    }

    @Test
    fun `countdown wording`() {
        assertEquals("Starting in 10 seconds", UpNextRules.countdownLabel(10))
        assertEquals("Starting in 1 second", UpNextRules.countdownLabel(1))
        assertEquals("Starting in 0 seconds", UpNextRules.countdownLabel(0))
        assertNull(UpNextRules.countdownLabel(null))
    }

    @Test
    fun `the support box shows on every third finished talk, and not soon after Support was tapped`() {
        val day = 24L * 60 * 60 * 1000
        val now = 100 * day
        assertFalse(UpNextRules.showSupport(0, 0, now))
        assertFalse(UpNextRules.showSupport(1, 0, now))
        assertFalse(UpNextRules.showSupport(2, 0, now))
        assertTrue(UpNextRules.showSupport(3, 0, now))
        assertFalse(UpNextRules.showSupport(4, 0, now))
        assertTrue(UpNextRules.showSupport(6, 0, now))
        assertFalse(UpNextRules.showSupport(3, now - 2 * day, now))
        assertTrue(UpNextRules.showSupport(3, now - 3 * day, now))
    }
}
