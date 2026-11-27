package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.ui.home.FeaturedLink
import com.dharmachakra.fba_android.ui.home.FeaturedTarget
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

class FeaturedLinkTest {
    @Test fun routesTheSitesLinks() {
        assertEquals(FeaturedTarget.Series("X01"), FeaturedLink.target("https://www.freebuddhistaudio.com/series/details?num=X01"))
        assertEquals(FeaturedTarget.Talk("LOC6479"), FeaturedLink.target("https://www.freebuddhistaudio.com/audio/details?num=LOC6479"))
        assertEquals(FeaturedTarget.DigitalLegacy, FeaturedLink.target("https://www.freebuddhistaudio.com/digital-legacy"))
        assertEquals(FeaturedTarget.Web("https://www.freebuddhistaudio.com/about"), FeaturedLink.target("https://www.freebuddhistaudio.com/about"))
    }

    @Test fun bandColourComesFromFbaWhenItIsAColour() {
        assertEquals(0xFFDBAF55L, FeaturedLink.bandColor("#DBAF55"))
        assertEquals(0xFF006AA3L, FeaturedLink.bandColor(" #006aa3 "))
        assertNull(FeaturedLink.bandColor(""))            // none: the colour of the hour
        assertNull(FeaturedLink.bandColor("gold"))
        assertNull(FeaturedLink.bandColor("#FFF"))
    }

    @Test fun lightBandsGetDarkText() {
        assertTrue(FeaturedLink.needsDarkText(0xFFDBAF55L))    // remaster gold
        assertTrue(FeaturedLink.needsDarkText(0xFFFFFFFFL))
        assertFalse(FeaturedLink.needsDarkText(0xFF006AA3L))   // Order Only Blue
        assertFalse(FeaturedLink.needsDarkText(0xFFA85D21L))   // saffron
        assertFalse(FeaturedLink.needsDarkText(0xFF000000L))
    }
}
