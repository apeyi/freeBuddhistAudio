package com.dharmachakra.fba_android.ui.components

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Reads the shared icon files (`fbaudio-shared/tile-icons`): `icons.json` and the plain SVGs, which
 * hold one group with a translate and a scale around their paths. Pure and unit-tested. Mirrors iOS
 * `TileIconArt`.
 */
data class TileIconArt(val translateX: Float, val translateY: Float, val scale: Float, val shapes: List<Shape>) {
    /** One path; [opacity] is the softer layer of a two-tone icon. */
    data class Shape(val path: String, val evenOdd: Boolean, val opacity: Float)

    companion object {
        /** The side of the square every icon is drawn in. */
        const val SIZE = 640f

        private val transform = Regex("""<g\b[^>]*\btransform="translate\(([-\d.]+)[ ,]+([-\d.]+)\)\s*scale\(([-\d.]+)\)"""")
        private val path = Regex("""<path\b([^>]*)>""")

        private fun attribute(name: String, tag: String) = Regex("""\s$name="([^"]*)"""").find(tag)?.groupValues?.get(1)

        fun parse(svg: String): TileIconArt? {
            val shapes = path.findAll(svg).mapNotNull { m ->
                val tag = m.groupValues[1]
                attribute("d", tag)?.let {
                    Shape(it, evenOdd = attribute("fill-rule", tag) == "evenodd", opacity = attribute("opacity", tag)?.toFloatOrNull() ?: 1f)
                }
            }.toList()
            if (shapes.isEmpty()) return null
            val t = transform.find(svg)?.groupValues?.drop(1)?.map { it.toFloat() } ?: listOf(0f, 0f, 1f)
            return TileIconArt(t[0], t[1], t[2], shapes)
        }

        @Serializable private data class Listing(val icons: List<Entry>)
        @Serializable private data class Entry(
            val id: String, val family: String,
            val opacity: Float = 0.22f, val scale: Float = 1f, val centreX: Float = 0.76f,
        )

        private val json = Json { ignoreUnknownKeys = true }

        /** The icons a folder's `icons.json` lists. */
        fun icons(listing: String): List<TileIconRules.Icon> =
            json.decodeFromString<Listing>(listing).icons.map { TileIconRules.Icon(it.id, it.family, it.opacity, it.scale, it.centreX) }
    }
}
