package com.dharmachakra.fba_android.domain.model

/** One of FBA's podcasts, with where else it can be followed. */
data class Podcast(
    val slug: String = "",
    val title: String = "",
    val tagline: String = "",
    val description: String = "",
    val imageUrl: String = "",
    val rssUrl: String = "",
    val appleUrl: String = "",
    val spotifyUrl: String = "",
    val youtubeUrl: String = "",
)

data class PodcastEpisode(
    val id: String = "",
    val podcast: String = "",
    val title: String = "",
    val speaker: String = "",
    /** ISO date-time the episode came out. */
    val publishedAt: String = "",
    val durationSeconds: Int = 0,
    val audioUrl: String = "",
    val imageUrl: String = "",
    val description: String = "",
)
