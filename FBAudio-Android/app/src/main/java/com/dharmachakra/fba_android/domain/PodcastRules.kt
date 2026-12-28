package com.dharmachakra.fba_android.domain

/**
 * Pure rules for the podcasts (The FBA Podcast, Dharmabytes): how an episode is addressed as
 * something the player can play, and how its date, line of details and description read.
 */
object PodcastRules {
    /**
     * Episodes play through the same queue as talks, under an id of their own ("pod:43712384")
     * so they are never mistaken for a catalogue number: nothing about them is sent to the
     * account's history or to the usage counts, which are about FBA's talks.
     */
    const val PREFIX = "pod:"

    fun talkId(episodeId: String): String = PREFIX + episodeId
    fun isEpisode(catNum: String): Boolean = catNum.startsWith(PREFIX)
    fun episodeId(catNum: String): String = catNum.removePrefix(PREFIX)

    private val MONTHS = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")
    private val DATE = Regex("^(\\d{4})-(\\d{2})-(\\d{2})")

    /** "31 Oct" for this year's episodes, "5 Jul 2021" for older ones; "" when [iso] is not a date. */
    fun dateLabel(iso: String, currentYear: Int): String {
        val m = DATE.find(iso) ?: return ""
        val (y, mo, d) = m.destructured
        val month = MONTHS.getOrNull(mo.toInt() - 1) ?: return ""
        return "${d.toInt()} $month" + if (y.toInt() == currentYear) "" else " $y"
    }

    /** "Shraddhasiddhi · 31 Oct · 58 min", leaving out what is not known. */
    fun metaLine(speaker: String, publishedAt: String, length: String?, currentYear: Int): String =
        listOf(speaker.trim(), dateLabel(publishedAt, currentYear), length.orEmpty()).filter { it.isNotBlank() }.joinToString(" · ")

    private val PROMO = listOf("help us keep fba podcasts free", "subscribe to the fba podcast", "subscribe to dharmabytes",
        "apple podcasts | spotify", "follow free buddhist audio")

    /** An episode's description without the feed's standing lines (donate, subscribe, the service links). */
    fun cleanDescription(text: String): String =
        text.split(Regex("\\n\\s*\\n")).map { it.trim() }
            .filter { p -> p.isNotEmpty() && PROMO.none { p.lowercase().startsWith(it) } }
            .joinToString("\n\n")

    /** The two lines of description under a search result: the cleaned text run together, without line breaks. */
    fun rowDescription(text: String): String = cleanDescription(text).split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")

    /** FBA's podcasts page: what Share and Copy link give for an episode (episodes have no talk page on the site). */
    const val PODCASTS_URL = "https://www.freebuddhistaudio.com/community/podcasts"

    /** The link to share for something playing: the talk's page, or the podcasts page for an episode. */
    fun shareUrl(catNum: String): String =
        if (isEpisode(catNum)) PODCASTS_URL else "https://www.freebuddhistaudio.com/audio/details?num=" + java.net.URLEncoder.encode(catNum, "UTF-8")

    /** How many of the latest episodes an Explore row shows after the cover. */
    const val EXPLORE_EPISODES = 8
}
