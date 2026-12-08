package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.domain.TalkLanguages
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TalkLanguagesTest {

    @Test
    fun `someone updating keeps what the old switch said`() {
        assertEquals(setOf("en"), TalkLanguages.fromLegacy(null))
        assertEquals(setOf("en"), TalkLanguages.fromLegacy(true))
        assertEquals(emptySet<String>(), TalkLanguages.fromLegacy(false))
    }

    @Test
    fun `ticking and unticking`() {
        assertEquals(setOf("en", "de"), TalkLanguages.toggle(setOf("en"), "de"))
        assertEquals(setOf("de"), TalkLanguages.toggle(setOf("en", "de"), "en"))
        assertEquals(emptySet<String>(), TalkLanguages.toggle(setOf("en"), "en"))
        assertTrue(TalkLanguages.isEnglishOnly(setOf("en")))
        assertFalse(TalkLanguages.isEnglishOnly(setOf("en", "de")))
        assertFalse(TalkLanguages.isEnglishOnly(emptySet()))
    }

    @Test
    fun `nothing ticked means every language and unknown codes are never sent`() {
        assertNull(TalkLanguages.param(emptySet()))
        assertEquals(listOf("en"), TalkLanguages.param(setOf("en")))
        assertEquals(listOf("en", "de", "fr"), TalkLanguages.param(setOf("fr", "EN", " de ")))
        assertEquals(listOf("en", "de"), TalkLanguages.param(setOf("en", "de", "xx"), known = setOf("en", "de", "fr")))
        assertNull(TalkLanguages.param(setOf("xx"), known = setOf("en", "de")))
        assertNull(TalkLanguages.param(setOf("e", "toolong")))
    }

    @Test
    fun `only the site lists FBA filters take the setting`() {
        for (type in listOf("latest", "popular", "introductions", "meditation", "remastered", "Latest")) assertTrue(type, TalkLanguages.appliesTo(type))
        for (type in listOf("all_series", "series_latest", "order_talks", "titles", "speakers", "")) assertFalse(type, TalkLanguages.appliesTo(type))
    }

    @Test
    fun `languages keep the designed order and new ones follow`() {
        assertEquals(listOf("en", "hi", "de", "sv", "it", "ja"), TalkLanguages.sort(listOf("ja", "sv", "de", "it", "en", "hi")))
    }

    @Test
    fun `labels and the settings summary`() {
        assertEquals("हिंदी (Hindi)", TalkLanguages.label("hi", "Hindi", "हिंदी"))
        assertEquals("Deutsch", TalkLanguages.label("de", "German", "Deutsch"))
        assertEquals("English", TalkLanguages.label("en", "English", ""))
        val names = mapOf("en" to "English", "de" to "Deutsch", "fr" to "Français")
        assertEquals("All languages", TalkLanguages.summary(emptySet(), names))
        assertEquals("English", TalkLanguages.summary(setOf("en"), names))
        assertEquals("English, Deutsch", TalkLanguages.summary(setOf("de", "en"), names))
        assertEquals("3 languages", TalkLanguages.summary(setOf("de", "en", "fr"), names))
        assertEquals("English", TalkLanguages.summary(setOf("en"), emptyMap()))
    }
}
