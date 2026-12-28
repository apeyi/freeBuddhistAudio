package com.dharmachakra.fba_android.ui.components

import android.content.res.AssetManager
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.vector.PathParser
import java.io.IOException
import kotlin.random.Random

/**
 * The tile icons and this visit's selection: chosen when a screen first shows its tiles and kept
 * until the app is started again, so tiles don't change while someone scrolls or goes back. Used
 * from the main thread only. Mirrors iOS `TileIcons`.
 */
object TileIcons {
    /** Folders under `assets`, filled from `fbaudio-shared` at build time; the second may be missing. */
    private val folders = listOf("tile-icons", "tile-icons-private")

    private val random = TileIconRandom(Random.nextLong())
    private val visit = mutableMapOf<String, TileIconRules.Icon>()
    private val opened = mutableMapOf<String, TileIconRules.Icon>()
    private val files = mutableMapOf<String, String>()
    private val drawings = mutableMapOf<String, Drawing?>()
    private var icons: List<TileIconRules.Icon>? = null

    /** An icon ready to draw: its paths, and how to place them in the 640 x 640 square. */
    class Drawing(val art: TileIconArt, val paths: List<Path>)

    private fun icons(assets: AssetManager): List<TileIconRules.Icon> = icons ?: folders.flatMap { folder ->
        val listed = try { TileIconArt.icons(read(assets, "$folder/icons.json")) } catch (e: IOException) { emptyList() }
        listed.onEach { files[it.id] = "$folder/${it.id}.svg" }
    }.also { icons = it }

    private fun read(assets: AssetManager, name: String) = assets.open(name).bufferedReader().use { it.readText() }

    /** The icons for a screen's tiles, by key: the ones it already has, and new ones for the rest. */
    fun forTiles(assets: AssetManager, places: List<TileIconRules.Place>): Map<String, TileIconRules.Icon> =
        TileIconRules.select(places, icons(assets), random, visit.filterKeys { k -> places.any { it.key == k } })
            .also { visit.putAll(it) }

    /** Home's Collections grid. */
    fun forHome(assets: AssetManager, tiles: List<TileArt.HomeTile>): Map<String, TileIconRules.Icon> = forTiles(
        assets,
        TileIconRules.grid(
            tiles.map { homeKey(it) }, columns = 2,
            families = tiles.mapNotNull { t -> t.iconFamily?.let { homeKey(t) to it } }.toMap(),
        ),
    )

    fun homeKey(tile: TileArt.HomeTile) = "home:${tile.title}"

    /** Remember the icon of the tile that was tapped, for the collection's page; null when it had none. */
    fun tapped(slug: String, icon: TileIconRules.Icon?) {
        if (icon != null) opened[slug] = icon else opened.remove(slug)
    }

    /** A collection page's header: the icon of the tapped tile, else of its tile on Home, if it has one. */
    fun forHeader(assets: AssetManager, slug: String): TileIconRules.Icon? =
        opened[slug] ?: TileArt.homeTileFor(slug)?.let { tile ->
            forHome(assets, TileArt.homeTiles.filter { !it.orderOnly })[homeKey(tile)]
        }

    fun drawing(assets: AssetManager, icon: TileIconRules.Icon): Drawing? = drawings.getOrPut(icon.id) {
        val art = files[icon.id]?.let { TileIconArt.parse(read(assets, it)) } ?: return null
        Drawing(art, art.shapes.map { s ->
            PathParser().parsePathString(s.path).toPath()
                .apply { fillType = if (s.evenOdd) PathFillType.EvenOdd else PathFillType.NonZero }
        })
    }
}
