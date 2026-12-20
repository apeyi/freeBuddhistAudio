package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.data.local.DownloadEntity
import com.dharmachakra.fba_android.data.local.DownloadStatus
import com.dharmachakra.fba_android.download.DownloadRules
import org.junit.Assert.assertEquals
import org.junit.Test

/** Mirrors iOS `DownloadRulesTests`. */
class DownloadRulesTest {

    private fun row(catNum: String, path: String, status: DownloadStatus = DownloadStatus.COMPLETE) =
        DownloadEntity(catNum = catNum, title = catNum, speaker = "", imageUrl = "", filePath = path, status = status)

    private val transcript = { catNum: String -> "/files/downloads/${catNum}_transcript.txt" }

    @Test
    fun `a finished download whose audio is gone is orphaned`() {
        val rows = listOf(row("131", "/files/downloads/131_track0.mp3"), row("LOC7132", "/files/downloads/LOC7132_track0.mp3"))
        val onDisk = setOf("/files/downloads/131_track0.mp3")
        assertEquals(listOf("LOC7132"), DownloadRules.orphaned(rows, transcript) { it in onDisk }.map { it.catNum })
    }

    @Test
    fun `a transcript-only download is judged by its transcript file`() {
        val rows = listOf(row("131", ""), row("132", ""))
        val onDisk = setOf("/files/downloads/131_transcript.txt")
        assertEquals(listOf("132"), DownloadRules.orphaned(rows, transcript) { it in onDisk }.map { it.catNum })
    }

    @Test
    fun `downloads still running or failed are left alone`() {
        val rows = listOf(
            row("1", "", DownloadStatus.PENDING),
            row("2", "", DownloadStatus.DOWNLOADING),
            row("3", "/files/downloads/3_track0.mp3", DownloadStatus.FAILED),
        )
        assertEquals(emptyList<String>(), DownloadRules.orphaned(rows, transcript) { false }.map { it.catNum })
    }

    @Test
    fun `nothing is orphaned when every file is there`() {
        val rows = listOf(row("131", "/files/downloads/131_track0.mp3"), row("132", ""))
        assertEquals(emptyList<String>(), DownloadRules.orphaned(rows, transcript) { true }.map { it.catNum })
    }
}
