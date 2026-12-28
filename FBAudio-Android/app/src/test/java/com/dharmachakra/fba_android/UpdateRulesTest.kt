package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.domain.UpdateRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mirrors iOS `UpdateRulesTests`. */
class UpdateRulesTest {

    @Test fun olderThanTheMinimumMustUpdate() {
        assertTrue(UpdateRules.isUpdateRequired("0.11.0", "1.0.0"))
        assertTrue(UpdateRules.isUpdateRequired("1.0.0", "1.0.1"))
        // Numbers, not text: 9 comes before 11.
        assertTrue(UpdateRules.isUpdateRequired("0.9.0", "0.11.0"))
    }

    @Test fun equalOrNewerIsFine() {
        assertFalse(UpdateRules.isUpdateRequired("1.0.0", "1.0.0"))
        assertFalse(UpdateRules.isUpdateRequired("1.0.1", "1.0.0"))
        assertFalse(UpdateRules.isUpdateRequired("0.11.0", "0.9.9"))
        assertFalse(UpdateRules.isUpdateRequired("2.0", "1.9.9"))
    }

    @Test fun missingPartsCountAsZero() {
        assertFalse(UpdateRules.isUpdateRequired("1.0", "1.0.0"))
        assertFalse(UpdateRules.isUpdateRequired("1.0.0", "1"))
        assertTrue(UpdateRules.isUpdateRequired("1.0", "1.0.1"))
        assertFalse(UpdateRules.isUpdateRequired("1.0.0.1", "1.0.0"))
    }

    @Test fun suffixesAreLeftOut() {
        assertFalse(UpdateRules.isUpdateRequired("1.0.0-beta", "1.0.0"))
        assertFalse(UpdateRules.isUpdateRequired("1.0.0+17", "1.0.0"))
        assertTrue(UpdateRules.isUpdateRequired("0.11.0-debug", "1.0.0"))
        assertTrue(UpdateRules.isUpdateRequired(" 0.11.0 ", "1.0.0-rc1"))
    }

    @Test fun unclearVersionsNeverBlock() {
        for (odd in listOf(null, "", " ", "latest", "v2.0.0", "2..0", "2.0.", ".2", "-2", "2,0", "99999999999999999999")) {
            assertFalse("minimum $odd", UpdateRules.isUpdateRequired("1.0.0", odd))
            assertFalse("installed $odd", UpdateRules.isUpdateRequired(odd, "9.0.0"))
        }
    }

    @Test fun minimumOfZeroNeverBlocks() {
        assertFalse(UpdateRules.isUpdateRequired("0.11.0", "0.0.0"))
        assertFalse(UpdateRules.isUpdateRequired("0.0.0", "0.0.0"))
        assertFalse(UpdateRules.isUpdateRequired("0.0.1", "0"))
    }

    @Test fun asksAtLaunchThenAtMostOnceAnHour() {
        val hour = UpdateRules.CHECK_INTERVAL_MS
        assertEquals(3_600_000L, hour)
        assertTrue(UpdateRules.shouldCheck(null, 1_000, blocked = false))
        assertFalse(UpdateRules.shouldCheck(1_000, 1_000 + hour - 1, blocked = false))
        assertTrue(UpdateRules.shouldCheck(1_000, 1_000 + hour, blocked = false))
        assertTrue(UpdateRules.shouldCheck(5_000, 1_000, blocked = false))
    }

    @Test fun asksOnEveryReturnWhileTheScreenIsUp() {
        assertTrue(UpdateRules.shouldCheck(1_000, 1_001, blocked = true))
    }
}
