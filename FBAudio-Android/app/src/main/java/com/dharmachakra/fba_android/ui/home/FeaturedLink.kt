package com.dharmachakra.fba_android.ui.home

/**
 * Where a featured post opens (pure, tested): talks and series natively, the Digital Legacy page
 * natively, anything else on the website. The band under the image is the colour FBA chose for
 * the post, else the colour of the hour. Mirrors iOS `FeaturedLink`.
 */
sealed class FeaturedTarget {
    data class Talk(val catNum: String) : FeaturedTarget()
    data class Series(val catNum: String) : FeaturedTarget()
    data object DigitalLegacy : FeaturedTarget()
    data class Web(val url: String) : FeaturedTarget()
}

object FeaturedLink {
    fun target(url: String): FeaturedTarget {
        val num = Regex("[?&]num=([^&#]+)").find(url)?.groupValues?.get(1)
        return when {
            url.contains("/audio/details") && num != null -> FeaturedTarget.Talk(num)
            url.contains("/series/details") && num != null -> FeaturedTarget.Series(num)
            Regex("/digital-legacy/?($|[?#])").containsMatchIn(url) -> FeaturedTarget.DigitalLegacy
            else -> FeaturedTarget.Web(url)
        }
    }

    /** FBA's `#RRGGBB` for a post's band as opaque ARGB, or null when there is none (or it isn't a colour). */
    fun bandColor(hex: String): Long? {
        val m = Regex("^#([0-9a-fA-F]{6})$").find(hex.trim()) ?: return null
        return 0xFF000000L or m.groupValues[1].toLong(16)
    }

    /** True when white text would be hard to read on [argb] (e.g. the remaster gold): use black. */
    fun needsDarkText(argb: Long): Boolean {
        fun channel(shift: Int): Double {
            val c = ((argb shr shift) and 0xFF) / 255.0
            return if (c <= 0.03928) c / 12.92 else Math.pow((c + 0.055) / 1.055, 2.4)
        }
        val luminance = 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        // Contrast of white on the band below 3:1 (WCAG's floor for large bold text).
        return 1.05 / (luminance + 0.05) < 3.0
    }
}
