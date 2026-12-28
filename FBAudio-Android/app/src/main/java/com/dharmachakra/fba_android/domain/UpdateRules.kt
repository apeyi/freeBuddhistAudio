package com.dharmachakra.fba_android.domain

/**
 * When the "Please update the app" screen appears: only when FBA's `/meta` names a minimum version
 * for this platform that is clearly newer than this one. Anything unclear never blocks the listener.
 * Mirrors iOS `UpdateRules`.
 */
object UpdateRules {
    /** Coming back to the app asks `/meta` again only after this long. */
    const val CHECK_INTERVAL_MS = 60 * 60 * 1000L

    /** True when [installed] is older than [minimum]. An empty or malformed version is never "older". */
    fun isUpdateRequired(installed: String?, minimum: String?): Boolean {
        val have = parse(installed) ?: return false
        val need = parse(minimum) ?: return false
        for (i in 0 until maxOf(have.size, need.size)) {
            val h = have.getOrElse(i) { 0L }
            val n = need.getOrElse(i) { 0L }
            if (h != n) return h < n
        }
        return false
    }

    /**
     * Whether to ask `/meta` now. [lastCheckedAt] is the last answer since the app started (null:
     * none yet). While the screen is up, every return to the app asks again, so it can go away.
     */
    fun shouldCheck(lastCheckedAt: Long?, now: Long, blocked: Boolean): Boolean {
        if (lastCheckedAt == null || blocked) return true
        val since = now - lastCheckedAt
        return since < 0 || since >= CHECK_INTERVAL_MS // below zero: the clock was changed
    }

    /** "1.2.3" to its numbers. A "-beta" or "+7" ending is left out; null when it isn't a version. */
    internal fun parse(version: String?): List<Long>? {
        val core = version?.trim()?.takeWhile { it != '-' && it != '+' } ?: return null
        val parts = core.split('.')
        if (parts.any { part -> part.isEmpty() || part.any { it !in '0'..'9' } }) return null
        val numbers = parts.map { it.toLongOrNull() }
        return if (numbers.any { it == null }) null else numbers.filterNotNull()
    }
}
