package com.dharmachakra.fba_android.data.local

import android.content.Context
import android.content.SharedPreferences
import com.dharmachakra.fba_android.domain.TalkLanguages
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import com.dharmachakra.fba_android.domain.TranscriptText

/** User settings shown on My FBA. Backed by SharedPreferences, exposed as flows. */
class AppSettings(context: Context) {
    private val prefs: SharedPreferences = context.getSharedPreferences("app_settings", Context.MODE_PRIVATE)

    private val _talkLanguages = MutableStateFlow(readTalkLanguages())
    /** Talk languages: ISO codes whose talks appear in the site lists and search (default English; empty = all). */
    val talkLanguages: StateFlow<Set<String>> = _talkLanguages

    private val _englishOnly = MutableStateFlow(TalkLanguages.isEnglishOnly(_talkLanguages.value))
    /** True while only English is ticked: menus and lists then hide entries marked as another language. */
    val englishOnly: StateFlow<Boolean> = _englishOnly

    /** The stored choice, or the old English only switch's value for someone updating. */
    private fun readTalkLanguages(): Set<String> =
        prefs.getStringSet(KEY_TALK_LANGUAGES, null)?.toSet()
            ?: TalkLanguages.fromLegacy(if (prefs.contains(KEY_ENGLISH_ONLY)) prefs.getBoolean(KEY_ENGLISH_ONLY, true) else null)

    fun setTalkLanguages(codes: Set<String>) {
        prefs.edit().putStringSet(KEY_TALK_LANGUAGES, codes.toSet()).apply()
        _talkLanguages.value = codes.toSet()
        _englishOnly.value = TalkLanguages.isEnglishOnly(codes)
    }

    private val _preferRemastered = MutableStateFlow(prefs.getBoolean(KEY_PREFER_REMASTERED, true))
    /** Play the remastered version when a talk has one (default on). */
    val preferRemastered: StateFlow<Boolean> = _preferRemastered

    private val _wifiOnlyDownloads = MutableStateFlow(prefs.getBoolean(KEY_WIFI_ONLY_DOWNLOADS, false))
    /** Download over Wi-Fi only (default off): downloads wait for an unmetered network. */
    val wifiOnlyDownloads: StateFlow<Boolean> = _wifiOnlyDownloads

    private val _autoplayNext = MutableStateFlow(prefs.getBoolean(KEY_AUTOPLAY_NEXT, false))
    /** Play the next talk automatically, 10 seconds after a talk ends (default off). */
    val autoplayNext: StateFlow<Boolean> = _autoplayNext

    private val _transcriptTextSize = MutableStateFlow(
        prefs.getInt(KEY_TRANSCRIPT_TEXT_SIZE, TranscriptText.DEFAULT_SIZE).coerceIn(0, TranscriptText.TEXT_SIZES.lastIndex))
    /** The transcript reader's text size: an index into [TranscriptText.TEXT_SIZES]. */
    val transcriptTextSize: StateFlow<Int> = _transcriptTextSize

    fun setTranscriptTextSize(index: Int) {
        val value = index.coerceIn(0, TranscriptText.TEXT_SIZES.lastIndex)
        prefs.edit().putInt(KEY_TRANSCRIPT_TEXT_SIZE, value).apply()
        _transcriptTextSize.value = value
    }

    private val _followedPodcasts = MutableStateFlow(prefs.getStringSet(KEY_FOLLOWED_PODCASTS, emptySet())?.toSet() ?: emptySet())
    /** Podcasts followed in this app (their slugs): their new episodes show first in Explore and on My FBA. */
    val followedPodcasts: StateFlow<Set<String>> = _followedPodcasts

    fun setPodcastFollowed(slug: String, followed: Boolean) {
        val value = if (followed) _followedPodcasts.value + slug else _followedPodcasts.value - slug
        prefs.edit().putStringSet(KEY_FOLLOWED_PODCASTS, value).apply()
        _followedPodcasts.value = value
    }

    fun setAutoplayNext(value: Boolean) {
        prefs.edit().putBoolean(KEY_AUTOPLAY_NEXT, value).apply()
        _autoplayNext.value = value
    }

    fun setWifiOnlyDownloads(value: Boolean) {
        prefs.edit().putBoolean(KEY_WIFI_ONLY_DOWNLOADS, value).apply()
        _wifiOnlyDownloads.value = value
    }

    fun setPreferRemastered(value: Boolean) {
        prefs.edit().putBoolean(KEY_PREFER_REMASTERED, value).apply()
        _preferRemastered.value = value
    }

    /** Per-talk override of the remastered/original choice; null = follow the setting. */
    fun remasterChoice(catNum: String): Boolean? =
        if (prefs.contains("remaster_$catNum")) prefs.getBoolean("remaster_$catNum", true) else null

    fun setRemasterChoice(catNum: String, useRemaster: Boolean) {
        prefs.edit().putBoolean("remaster_$catNum", useRemaster).apply()
    }

    /** Resolved choice for a talk: explicit per-talk choice, else the global default. */
    fun useRemaster(catNum: String): Boolean = remasterChoice(catNum) ?: preferRemastered.value

    companion object {
        private const val KEY_ENGLISH_ONLY = "english_only"
        private const val KEY_TALK_LANGUAGES = "talk_languages"
        private const val KEY_AUTOPLAY_NEXT = "autoplay_next"
        private const val KEY_FOLLOWED_PODCASTS = "followed_podcasts"
        private const val KEY_TRANSCRIPT_TEXT_SIZE = "transcript_text_size"
        private const val KEY_PREFER_REMASTERED = "prefer_remastered"
        private const val KEY_WIFI_ONLY_DOWNLOADS = "wifi_only_downloads"

        /** Read without an instance (DownloadRepository builds work requests from a plain Context). */
        fun wifiOnlyDownloads(context: Context): Boolean =
            context.getSharedPreferences("app_settings", Context.MODE_PRIVATE).getBoolean(KEY_WIFI_ONLY_DOWNLOADS, false)
    }
}
