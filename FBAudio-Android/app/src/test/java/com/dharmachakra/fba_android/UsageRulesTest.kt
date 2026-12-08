package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.data.usage.PlayCounter
import com.dharmachakra.fba_android.data.usage.QueuedUsage
import com.dharmachakra.fba_android.data.usage.UsageRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.OffsetDateTime

class UsageRulesTest {
    private val now = OffsetDateTime.parse("2026-12-01T00:30:15.123+02:00")

    @Test
    fun monthAndTimestampUseThePhonesOwnCalendar() {
        // 00:30 on 1 December local time is still November in UTC: the phone's month wins.
        assertEquals("2026-12", UsageRules.monthKey(now))
        assertEquals("2026-12-01T00:30:15+02:00", UsageRules.timestamp(now))
        assertEquals("2027-01", UsageRules.monthKey(OffsetDateTime.parse("2027-01-31T23:59:59-08:00")))
    }

    @Test
    fun firstLaunchSendsInstallWithActiveMonth() {
        assertEquals(listOf("install", "activeMonth"), UsageRules.launchKinds(false, null, "2026-12"))
        // Even if a month was somehow noted already, an install always brings its month with it.
        assertEquals(listOf("install", "activeMonth"), UsageRules.launchKinds(false, "2026-12", "2026-12"))
    }

    @Test
    fun activeMonthIsSentOncePerCalendarMonth() {
        assertEquals(emptyList<String>(), UsageRules.launchKinds(true, "2026-12", "2026-12"))
        assertEquals(listOf("activeMonth"), UsageRules.launchKinds(true, "2026-12", "2027-01"))
        assertEquals(listOf("activeMonth"), UsageRules.launchKinds(true, null, "2026-12"))
    }

    @Test
    fun aPlayCountsOnceAfterThirtySecondsOfListening() {
        val c = PlayCounter()
        assertFalse(c.listened("LOC1", 5_000, alreadyCounted = false))
        assertFalse(c.listened("LOC1", 20_000, alreadyCounted = false))
        assertTrue("reaches 30 s", c.listened("LOC1", 5_000, alreadyCounted = false))
        assertFalse("not again while it keeps playing", c.listened("LOC1", 5_000, alreadyCounted = false))
    }

    @Test
    fun pausingCarriesOnButAnotherTalkStartsAgain() {
        val c = PlayCounter()
        c.listened("LOC1", 25_000, false)
        assertFalse(c.listened("LOC1", 0, false)) // paused: no time passes
        assertFalse("another talk starts from nothing", c.listened("LOC2", 10_000, false))
        assertFalse("going back also starts from nothing", c.listened("LOC1", 10_000, false))
        assertTrue(c.listened("LOC1", 20_000, false))
    }

    @Test
    fun aTalkAlreadyCountedIsNotCountedAgainUntilFinished() {
        val c = PlayCounter()
        assertFalse("resumed another day", c.listened("LOC1", 60_000, alreadyCounted = true))
        c.finished("LOC1")
        assertTrue("listening again after finishing is a new play", c.listened("LOC1", 30_000, alreadyCounted = false))
    }

    @Test
    fun queueDropsEventsTheServerWouldIgnoreAndStaysBounded() {
        fun event(id: String, at: String) = QueuedUsage(id, "play", at, "LOC1")
        val kept = UsageRules.prune(
            listOf(event("old", "2026-09-30T10:00:00+02:00"), event("edge", "2026-10-02T00:30:16+02:00"), event("bad", "yesterday"), event("new", "2026-11-30T10:00:00+02:00")),
            now,
        )
        assertEquals(listOf("edge", "new"), kept.map { it.id })
        val many = (1..600).map { event("e$it", "2026-11-30T10:00:00+02:00") }
        val bounded = UsageRules.prune(many, now)
        assertEquals(UsageRules.MAX_QUEUE, bounded.size)
        assertEquals("keeps the newest", "e600", bounded.last().id)
    }

    @Test
    fun batchLeavesTheQueueOnlyWhenTheServerHasTakenItOrNeverWill() {
        assertTrue(UsageRules.dropAfter(200))
        assertTrue("a malformed batch is never accepted", UsageRules.dropAfter(400))
        for (status in listOf(429, 500, 503, 501, 404, 401)) assertFalse("$status is retried", UsageRules.dropAfter(status))
    }

    @Test
    fun countedTalksAreRememberedMostRecentLast() {
        assertEquals(listOf("B", "A"), UsageRules.rememberCounted(listOf("A", "B"), "A"))
        val full = (1..UsageRules.MAX_COUNTED).map { "T$it" }
        val next = UsageRules.rememberCounted(full, "NEW")
        assertEquals(UsageRules.MAX_COUNTED, next.size)
        assertFalse("T1" in next); assertEquals("NEW", next.last())
    }
}
