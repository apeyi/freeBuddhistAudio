package com.dharmachakra.fba_android.download

import com.dharmachakra.fba_android.data.local.DownloadEntity
import com.dharmachakra.fba_android.data.local.DownloadStatus

/** Pure rules about download records. Mirrors iOS `DownloadRules`. */
object DownloadRules {

    /**
     * Finished downloads whose file is no longer on the phone. A restore from a backup brings
     * the records back but not the audio (it is left out of backups), and such a record would
     * otherwise say "downloaded" for a talk that can only be streamed.
     *
     * An audio download needs its first track ([DownloadEntity.filePath]); a transcript-only
     * download (blank path) needs its transcript file.
     */
    fun orphaned(
        downloads: List<DownloadEntity>,
        transcriptPath: (catNum: String) -> String,
        exists: (path: String) -> Boolean,
    ): List<DownloadEntity> = downloads.filter { d ->
        d.status == DownloadStatus.COMPLETE && !exists(d.filePath.ifBlank { transcriptPath(d.catNum) })
    }
}
