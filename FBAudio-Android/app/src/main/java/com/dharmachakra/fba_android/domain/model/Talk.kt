package com.dharmachakra.fba_android.domain.model

data class Track(
    val title: String,
    val durationSeconds: Int,
    val audioUrl: String,
    /** Website track id — needed for resume-position sync with the FBA account. */
    val trackId: String = "",
    /** Digitally remastered version of this track, or "" when none exists. */
    val remasterAudioUrl: String = "",
    val remasterDurationSeconds: Int = 0,
) {
    val hasRemaster: Boolean get() = remasterAudioUrl.isNotBlank()
}

/** The listener's saved position on the FBA website (only present when logged in). */
data class Checkpoint(
    val trackId: String,
    val timeSeconds: Int,
)

data class Talk(
    val catNum: String,
    val title: String,
    val speaker: String,
    val year: Int,
    val genre: String,
    val durationSeconds: Int,
    val imageUrl: String,
    val audioUrl: String,
    val description: String,
    val tracks: List<Track> = emptyList(),
    val transcriptUrl: String = "",
    val series: String = "",
    val seriesHref: String = "",
    /** Restricted to members of the Triratna Buddhist Order. */
    val omOnly: Boolean = false,
    val checkpoint: Checkpoint? = null,
    /** Wide banner ("marquee") image, first choice for talk artwork. */
    val bannerUrl: String = "",
    /** The speaker's image, second choice for talk artwork. */
    val speakerImageUrl: String = "",
    /** Where the talk was given (link to all talks from that place). */
    val placeName: String = "",
    /** The place's browse slug (`/browse?p=…`). */
    val placeSlug: String = "",
) {
    val hasRemaster: Boolean get() = tracks.any { it.hasRemaster }
}

data class SearchResult(
    val catNum: String,
    val title: String,
    val speaker: String,
    val imageUrl: String,
    val path: String,
    val year: Int = 0,
    /** Centre / place the talk was recorded at (used by the language filter). */
    val centre: String = "",
    val omOnly: Boolean = false,
    /** Length of the talk, or of a whole series; 0 when FBA does not know it. */
    val durationSeconds: Int = 0,
    /** Talks in a series, collection, speaker, place or year; 0 when not given. */
    val talkCount: Int = 0,
    /** The speaker's slug (talks and series), for links to the speaker's page. */
    val speakerSlug: String = "",
) {
    val isSeries: Boolean get() = path.contains("/series/")
    /** Speaker / place / year / genre entries link to a browse listing, not a talk. */
    val isBrowseLink: Boolean get() = path.contains("/browse")
    /** Curated `/collection/<slug>` pages (themes, collections). */
    val isCollection: Boolean get() = path.contains("/collection/")
    val isTalk: Boolean get() = !isSeries && !isBrowseLink && !isCollection
}

data class BrowseCategory(
    val id: String,
    val name: String,
    val type: CategoryType,
    // Full absolute browse URL to fetch talks for this category
    val browseUrl: String = "",
)

enum class CategoryType {
    SPEAKER, THEME, SERIES, PLACE, YEAR, LANGUAGE,
    SANGHARAKSHITA,
}
