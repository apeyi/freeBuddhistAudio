package com.dharmachakra.fba_android.data.usage

import com.dharmachakra.fba_android.domain.PodcastRules
import android.content.Context
import android.util.Log
import com.dharmachakra.fba_android.api.apis.UsageApi
import com.dharmachakra.fba_android.api.models.UsageBatch
import com.dharmachakra.fba_android.api.models.UsageEvent
import com.dharmachakra.fba_android.api.models.UsageEventKind
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.time.OffsetDateTime
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

/**
 * FBA's anonymous usage counts: an install, one "in use this month" per calendar month,
 * and one play per talk listened to for 30 seconds. Events wait in a queue on the phone
 * and are sent to `POST /usage` when there is a connection. Each event has its own random
 * id and nothing else: no device id, no account (the request carries no sign-in token).
 * The rules are in [UsageRules].
 */
@Singleton
class UsageTracker @Inject constructor(
    @ApplicationContext context: Context,
    private val api: UsageApi,
    private val appScope: CoroutineScope,
) {
    private val prefs = context.getSharedPreferences("usage_counts", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val queueSerializer = ListSerializer(QueuedUsage.serializer())
    private val countedSerializer = ListSerializer(String.serializer())
    private val playCounter = PlayCounter()
    private val sending = Mutex()

    /** The app is in use: count the install and this month if they haven't been, then send. */
    fun onAppActive() = appScope.launch {
        noteActive(OffsetDateTime.now())
        flush()
    }

    /** [elapsedMs] more of [catNum] was listened to (wall-clock, while playing). */
    fun onListened(catNum: String, elapsedMs: Long) {
        // The counts are of FBA's talks: podcast episodes are counted by the podcast host.
        if (PodcastRules.isEpisode(catNum)) return
        val due = synchronized(this) { playCounter.listened(catNum, elapsedMs, catNum in counted()) }
        if (!due) return
        appScope.launch {
            val now = OffsetDateTime.now()
            noteActive(now) // playing from the car or the notification also means the app is in use
            synchronized(this@UsageTracker) {
                saveCounted(UsageRules.rememberCounted(counted(), catNum))
                enqueue(UsageRules.PLAY, now, catNum)
            }
            flush()
        }
    }

    /** [catNum] was played to the end (or marked finished), so the next listen counts again. */
    fun onFinished(catNum: String) = synchronized(this) {
        if (PodcastRules.isEpisode(catNum)) return@synchronized
        playCounter.finished(catNum)
        saveCounted(counted() - catNum)
    }

    private fun noteActive(now: OffsetDateTime) = synchronized(this) {
        val month = UsageRules.monthKey(now)
        val kinds = UsageRules.launchKinds(prefs.getBoolean(KEY_INSTALL, false), prefs.getString(KEY_MONTH, null), month)
        if (kinds.isEmpty()) return@synchronized
        kinds.forEach { enqueue(it, now, null) }
        prefs.edit().putBoolean(KEY_INSTALL, true).putString(KEY_MONTH, month).apply()
    }

    private fun enqueue(kind: String, now: OffsetDateTime, catNum: String?) {
        val event = QueuedUsage(UUID.randomUUID().toString(), kind, UsageRules.timestamp(now), catNum)
        saveQueue(UsageRules.prune(queue() + event, now))
    }

    /** Sends what is waiting, 100 at a time. Anything not accepted stays for the next attempt. */
    private suspend fun flush() = sending.withLock {
        while (true) {
            val batch = synchronized(this) { queue().take(UsageRules.BATCH_SIZE) }
            if (batch.isEmpty()) return@withLock
            val events = batch.mapNotNull { it.toEvent() }
            val status = if (events.isEmpty()) 400 else try {
                api.recordUsageWithHttpInfo(UsageBatch(events)).statusCode
            } catch (e: Exception) {
                Log.d("FBAudio", "Usage counts not sent yet: ${e.javaClass.simpleName}")
                return@withLock
            }
            Log.d("FBAudio", "Usage counts: sent ${batch.size}, status $status")
            if (!UsageRules.dropAfter(status)) return@withLock
            val sent = batch.mapTo(HashSet()) { it.id }
            synchronized(this) { saveQueue(queue().filterNot { it.id in sent }) }
        }
    }

    private fun QueuedUsage.toEvent(): UsageEvent? {
        val kind = when (kind) {
            UsageRules.INSTALL -> UsageEventKind.INSTALL
            UsageRules.ACTIVE_MONTH -> UsageEventKind.ACTIVE_MONTH
            UsageRules.PLAY -> UsageEventKind.PLAY
            else -> return null
        }
        val at = runCatching { OffsetDateTime.parse(at) }.getOrNull() ?: return null
        return UsageEvent(id = id, kind = kind, at = at, catNum = catNum)
    }

    private fun queue(): List<QueuedUsage> = read(KEY_QUEUE, queueSerializer)
    private fun saveQueue(q: List<QueuedUsage>) = prefs.edit().putString(KEY_QUEUE, json.encodeToString(queueSerializer, q)).apply()
    private fun counted(): List<String> = read(KEY_COUNTED, countedSerializer)
    private fun saveCounted(c: List<String>) = prefs.edit().putString(KEY_COUNTED, json.encodeToString(countedSerializer, c)).apply()

    private fun <T> read(key: String, serializer: kotlinx.serialization.KSerializer<List<T>>): List<T> =
        prefs.getString(key, null)?.let { runCatching { json.decodeFromString(serializer, it) }.getOrNull() } ?: emptyList()

    private companion object {
        const val KEY_INSTALL = "install_sent"
        const val KEY_MONTH = "month_sent"
        const val KEY_QUEUE = "queue"
        const val KEY_COUNTED = "counted_talks"
    }
}
