package com.dharmachakra.fba_android.data.repository

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.dharmachakra.fba_android.data.local.DownloadDao
import com.dharmachakra.fba_android.data.local.DownloadEntity
import com.dharmachakra.fba_android.data.local.DownloadStatus
import com.dharmachakra.fba_android.download.DownloadWorker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.withContext
import java.util.concurrent.TimeUnit
import javax.inject.Inject

class DownloadRepository @Inject constructor(
    private val downloadDao: DownloadDao,
    private val context: Context,
) {
    fun observeAllDownloads(): Flow<List<DownloadEntity>> = downloadDao.getAllDownloads()

    fun observeCompletedDownloads(): Flow<List<DownloadEntity>> = downloadDao.getCompletedDownloads()

    fun observeDownload(catNum: String): Flow<DownloadEntity?> = downloadDao.observeDownload(catNum)

    suspend fun getDownload(catNum: String): DownloadEntity? = downloadDao.getDownload(catNum)

    suspend fun startDownload(
        catNum: String,
        title: String,
        speaker: String,
        imageUrl: String,
        audioUrl: String,
        trackUrls: List<String> = emptyList(),
        transcriptUrl: String = "",
        /** "remastered" / "original" — shown in the Downloads list. */
        audioVersion: String = "original",
    ) {
        val entity = DownloadEntity(
            catNum = catNum,
            title = title,
            speaker = speaker,
            imageUrl = imageUrl,
            filePath = "",
            status = DownloadStatus.PENDING,
            audioVersion = audioVersion,
        )
        downloadDao.insert(entity)

        // Pass all track URLs (or just the main audioUrl if single-track)
        val urls = if (trackUrls.isNotEmpty()) trackUrls else listOf(audioUrl)
        enqueue(catNum, Data.Builder()
            .putString(DownloadWorker.KEY_CAT_NUM, catNum)
            .putString(DownloadWorker.KEY_AUDIO_URL, audioUrl)
            .putString(DownloadWorker.KEY_TITLE, title)
            .putStringArray(DownloadWorker.KEY_TRACK_URLS, urls.toTypedArray())
            .putString(DownloadWorker.KEY_TRANSCRIPT_URL, transcriptUrl)
            .build())
    }

    /** Save just the transcript for offline reading (small; useful on retreat). */
    suspend fun startTranscriptDownload(
        catNum: String,
        title: String,
        speaker: String,
        imageUrl: String,
        transcriptUrl: String,
    ) {
        if (transcriptUrl.isBlank()) return
        // Don't replace an audio download row with a transcript-only one.
        val existing = downloadDao.getDownload(catNum)
        if (existing != null && !existing.isTranscriptOnly && existing.status != DownloadStatus.FAILED) return
        downloadDao.insert(
            DownloadEntity(
                catNum = catNum, title = title, speaker = speaker, imageUrl = imageUrl,
                filePath = "", status = DownloadStatus.PENDING, audioVersion = "",
            )
        )
        enqueue(catNum, Data.Builder()
            .putString(DownloadWorker.KEY_CAT_NUM, catNum)
            .putString(DownloadWorker.KEY_TITLE, title)
            .putString(DownloadWorker.KEY_TRANSCRIPT_URL, transcriptUrl)
            .putBoolean(DownloadWorker.KEY_TRANSCRIPT_ONLY, true)
            .build())
    }

    private fun enqueue(catNum: String, workData: Data) {

        val request = OneTimeWorkRequestBuilder<DownloadWorker>()
            .setInputData(workData)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(
                        if (com.dharmachakra.fba_android.data.local.AppSettings.wifiOnlyDownloads(context)) NetworkType.UNMETERED
                        else NetworkType.CONNECTED
                    )
                    .build()
            )
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.SECONDS)
            .addTag("download_$catNum")
            .build()

        // Unique work keyed by catNum: a double-tap (or retry racing a cancel) must
        // never run two workers writing the same files concurrently.
        // REPLACE, not KEEP: a zombie entry under this name (e.g. stuck in retry
        // backoff after a crash) would silently swallow the new request with KEEP,
        // leaving the UI at 0% forever. Replacement is safe — cancellation cleans
        // partial files and tracks stream to .part before renaming.
        WorkManager.getInstance(context).enqueueUniqueWork(
            "download_$catNum",
            ExistingWorkPolicy.REPLACE,
            request,
        )
    }

    /**
     * Reconcile DB state with WorkManager at app start: a row claiming
     * PENDING/DOWNLOADING with no live work behind it (e.g. after a crash loop or
     * WorkManager pruning) would otherwise show "0%" forever. Mark those FAILED so
     * the user gets a Retry button.
     */
    suspend fun reconcileStaleDownloads() = withContext(Dispatchers.IO) {
        val wm = WorkManager.getInstance(context)
        val active = downloadDao.getAllDownloadsOnce().filter {
            it.status == DownloadStatus.PENDING || it.status == DownloadStatus.DOWNLOADING
        }
        for (download in active) {
            val infos = try {
                wm.getWorkInfosForUniqueWork("download_${download.catNum}").get()
            } catch (_: Exception) {
                continue
            }
            val hasLiveWork = infos.any { !it.state.isFinished }
            if (!hasLiveWork) {
                downloadDao.updateStatus(download.catNum, DownloadStatus.FAILED)
            }
        }
        // After a restore from a backup the records are back but the audio is not.
        val gone = com.dharmachakra.fba_android.download.DownloadRules.orphaned(
            downloadDao.getAllDownloadsOnce(),
            transcriptPath = { DownloadWorker.transcriptFilePath(context, it) },
            exists = { java.io.File(it).exists() },
        )
        for (download in gone) downloadDao.delete(download.catNum)
    }

    suspend fun deleteAllDownloads() {
        val allDownloads = downloadDao.getAllDownloadsOnce()
        for (download in allDownloads) {
            deleteDownload(download.catNum)
        }
    }

    suspend fun deleteDownload(catNum: String) {
        // Cancel any in-flight worker FIRST so it stops writing files we're about
        // to delete (its own cancellation cleanup removes partial files).
        WorkManager.getInstance(context).cancelUniqueWork("download_$catNum")
        WorkManager.getInstance(context).cancelAllWorkByTag("download_$catNum")

        withContext(Dispatchers.IO) {
            val download = downloadDao.getDownload(catNum)
            // Delete old-style single file
            if (download != null && download.filePath.isNotBlank()) {
                val file = java.io.File(download.filePath)
                if (file.exists()) file.delete()
            }
            // Delete all track files and transcript
            val downloadsDir = java.io.File(context.filesDir, "downloads")
            if (downloadsDir.exists()) {
                downloadsDir.listFiles()?.filter { it.name.startsWith("${catNum}_") }?.forEach { it.delete() }
            }
            downloadDao.delete(catNum)
        }
    }
}
