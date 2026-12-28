package com.dharmachakra.fba_android.ui.components

/**
 * Generated tile artwork (SPEC "Tile artwork", tokens.json `artwork`): colour sets and placement,
 * pure so it's unit-tested; [TileArtwork] draws it. Which icon a tile gets: [TileIconRules].
 * Mirrors iOS `TileArt`.
 */
object TileArt {
    /** Main colour blends into [partner] along the diagonal; [glow] is the third colour's patch. */
    data class Colors(val main: Long, val partner: Long, val glow: Long)

    /** Where the soft white wash sits (unit coordinates of the tile), clear of icon and title. */
    data class Wash(val x: Float, val y: Float)

    val WASHES = listOf(Wash(-0.035f, -0.035f), Wash(0.262f, -0.214f), Wash(-0.163f, 0.259f))

    data class HomeTile(
        val title: String,
        val colors: Colors,
        val wash: Wash,
        val orderOnly: Boolean = false,
        /** The family its icon must come from; any icon when null. */
        val iconFamily: String? = null,
    )

    /** Home Collections tiles, in order (tokens.json `homeTiles`; People always shows a Buddha). */
    val homeTiles = listOf(
        HomeTile("Introducing Buddhism", Colors(0xFF979DFB, 0xFFFF42D3, 0xFF00ADEF), WASHES[0]),
        HomeTile("Meditation & mindfulness", Colors(0xFF5ABA83, 0xFF00ADEF, 0xFF979DFB), WASHES[1]),
        HomeTile("Latest talks & meditations", Colors(0xFFEC5E2B, 0xFFD13D7F, 0xFFEA1221), WASHES[2]),
        HomeTile("Themes", Colors(0xFF00ADEF, 0xFF8B3DF6, 0xFFFF42D3), WASHES[1]),
        HomeTile("Series", Colors(0xFF659CAE, 0xFF979DFB, 0xFF5ABA83), WASHES[0]),
        HomeTile("People", Colors(0xFFEA1221, 0xFFFF42D3, 0xFFEC5E2B), WASHES[1], iconFamily = "buddha"),
        HomeTile("Places", Colors(0xFF3E8C27, 0xFF659CAE, 0xFF5ABA83), WASHES[2]),
        HomeTile("Order talks", Colors(0xFF006AA3, 0xFF00ADEF, 0xFF979DFB), WASHES[0], orderOnly = true),
    )

    /** Rainbow sets for panels without an icon, in order (red, orange, lime, ... magenta). */
    val rainbow = listOf(
        Colors(0xFFEA1221, 0xFFFF42D3, 0xFFFFC93C),
        Colors(0xFFEC5E2B, 0xFFFFC93C, 0xFFFF42D3),
        Colors(0xFF5ABA83, 0xFFFFC93C, 0xFFEC5E2B),
        Colors(0xFF5ABA83, 0xFF00ADEF, 0xFFFFC93C),
        Colors(0xFF659CAE, 0xFF5ABA83, 0xFFFFC93C),
        Colors(0xFF00ADEF, 0xFF979DFB, 0xFF5ABA83),
        Colors(0xFF979DFB, 0xFFFF42D3, 0xFF00ADEF),
        Colors(0xFF8B3DF6, 0xFFFF42D3, 0xFF979DFB),
        Colors(0xFFD13D7F, 0xFF8B3DF6, 0xFFFF42D3),
        Colors(0xFFFF42D3, 0xFFEC5E2B, 0xFFFFC93C),
    )

    /** For panels with a white icon (Themes): the same order without yellow. */
    val symbolSafe = listOf(
        Colors(0xFFEA1221, 0xFFFF42D3, 0xFFEC5E2B),
        Colors(0xFFEC5E2B, 0xFFFF42D3, 0xFFEA1221),
        Colors(0xFF5ABA83, 0xFF00ADEF, 0xFF979DFB),
        Colors(0xFF659CAE, 0xFF5ABA83, 0xFF00ADEF),
        Colors(0xFFFF42D3, 0xFFEC5E2B, 0xFF979DFB),
    )

    /** Panels step through the rainbow from a random start, so neighbours never repeat. */
    fun rainbowAt(index: Int, start: Int): Colors = rainbow[Math.floorMod(start + index, rainbow.size)]
    fun symbolSafeAt(index: Int, start: Int): Colors = symbolSafe[Math.floorMod(start + index, symbolSafe.size)]
    fun washAt(index: Int): Wash = WASHES[Math.floorMod(index, WASHES.size)]

    /** The Home tile a top-level collection page takes its colours and icon from, if it has one. */
    fun homeTileFor(slug: String): HomeTile? = when (slug.lowercase()) {
        "introducing-buddhism" -> homeTiles[0]
        "meditation-mindfulness" -> homeTiles[1]
        else -> null
    }

    /** Sub-collection tiles step through the rainbow from their parent's place, so neighbours differ. */
    fun childColors(parentSlug: String, index: Int): Colors = rainbowAt(index, startFor(parentSlug))

    /**
     * A collection's place in the rainbow, from its slug, so its tile and its page header always
     * share one colour set. The same sum on both platforms (no platform hash).
     */
    fun startFor(slug: String): Int {
        var h = 7
        for (b in slug.lowercase().toByteArray(Charsets.UTF_8)) h = (h * 31 + (b.toInt() and 0xFF)) % 1_000_003
        return h % rainbow.size
    }

    const val YELLOW = 0xFFFFC93C
    /** The icon's square as a share of the tile's height, before the icon's own scale. */
    const val ICON_HEIGHT = 0.72f
    const val ICON_CENTRE_Y = 0.44f
    /** Theme titles wrap at this width, so long ones take two lines clear of the icon. */
    const val THEME_TITLE_WIDTH = 100
}
