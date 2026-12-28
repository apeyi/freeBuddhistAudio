package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.ui.components.firstParagraph
import com.dharmachakra.fba_android.ui.components.formatDuration
import com.dharmachakra.fba_android.ui.components.formatFileSize
import com.dharmachakra.fba_android.ui.components.safeFraction
import com.dharmachakra.fba_android.api.infrastructure.ClientException
import com.dharmachakra.fba_android.api.infrastructure.ServerException
import com.dharmachakra.fba_android.ui.friendlyError
import com.dharmachakra.fba_android.ui.httpErrorMessage
import org.junit.Assert.*
import org.junit.Test

class HelpersTest {

    @Test
    fun `safeFraction passes through valid fractions`() {
        assertEquals(0f, 0f.safeFraction())
        assertEquals(0.5f, 0.5f.safeFraction())
        assertEquals(1f, 1f.safeFraction())
    }

    @Test
    fun `safeFraction coerces out-of-range into 0_1`() {
        assertEquals(0f, (-0.3f).safeFraction())
        assertEquals(1f, 1.7f.safeFraction())
    }

    @Test
    fun `safeFraction maps NaN and infinity to 0 (the crash guard)`() {
        // These are the values that crash a Slider / progress bar with
        // "current must not be NaN" if they reach it unguarded.
        assertEquals(0f, Float.NaN.safeFraction())
        assertEquals(0f, (0f / 0f).safeFraction())          // 0/0 -> NaN
        assertEquals(0f, (1f / 0f).safeFraction())          // +Inf
        assertEquals(0f, Float.POSITIVE_INFINITY.safeFraction())
        assertEquals(0f, Float.NEGATIVE_INFINITY.safeFraction())
    }

    @Test
    fun `formatDuration minutes and seconds`() {
        assertEquals("0:00", formatDuration(0))
        assertEquals("1:05", formatDuration(65))
        assertEquals("10:00", formatDuration(600))
    }

    @Test
    fun `formatDuration hours`() {
        assertEquals("1:00:00", formatDuration(3600))
        assertEquals("1:01:01", formatDuration(3661))
        assertEquals("2:00:00", formatDuration(7200))
    }

    @Test
    fun `server errors are worded for a listener`() {
        assertEquals("Free Buddhist Audio is busy just now. Please try again in a moment.", httpErrorMessage(429))
        assertEquals("Free Buddhist Audio isn't responding just now. Please try again in a moment.", httpErrorMessage(503))
        assertEquals("We couldn't find that on Free Buddhist Audio.", httpErrorMessage(404))
        assertEquals("Something went wrong. Please try again.", httpErrorMessage(400))
        // The API client's errors never show their own technical message.
        assertEquals(httpErrorMessage(500), friendlyError(ServerException("Server error : 500 Internal Server Error", 500)))
        assertEquals(httpErrorMessage(404), friendlyError(ClientException("Client error : 404 Not Found", 404)))
        assertEquals("Connection error", friendlyError(java.net.UnknownHostException("www.freebuddhistaudio.com")))
    }

    @Test
    fun `formatFileSize various sizes`() {
        assertEquals("", formatFileSize(0))
        assertEquals("512 B", formatFileSize(512))
        // Decimal units, the same as My FBA's "1 talk · 86 MB" for the same download.
        assertEquals("86.3 MB", formatFileSize(86_300_000))
        assertEquals("1.50 GB", formatFileSize(1_500_000_000))
        assertTrue(formatFileSize(1500).contains("KB"))
        assertTrue(formatFileSize(1_500_000).contains("MB"))
        assertTrue(formatFileSize(1_500_000_000).contains("GB"))
    }

    @Test
    fun `firstParagraph stops at the first line break`() {
        assertEquals("One. Two.", firstParagraph("One. Two.\n\nThree."))
        assertEquals("One.", firstParagraph("\n One. \r\n\r\nTwo."))
        assertEquals("Only one.", firstParagraph("Only one."))
        assertEquals("", firstParagraph("  "))
    }

    @Test
    fun `copy names a phone or a tablet`() {
        assertEquals("phone", com.dharmachakra.fba_android.ui.components.deviceWord(411))
        assertEquals("phone", com.dharmachakra.fba_android.ui.components.deviceWord(599))
        assertEquals("tablet", com.dharmachakra.fba_android.ui.components.deviceWord(600))
    }
}
