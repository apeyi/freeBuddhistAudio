package com.dharmachakra.fba_android

import androidx.room.Room
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.dharmachakra.fba_android.data.local.DownloadEntity
import com.dharmachakra.fba_android.data.local.DownloadStatus
import com.dharmachakra.fba_android.data.local.FBADatabase
import com.dharmachakra.fba_android.data.local.TalkEntity
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

/** The clean-up of old talk details leaves downloaded talks alone, so they still open offline. */
@RunWith(AndroidJUnit4::class)
class TalkDaoTest {
    private fun row(catNum: String) = TalkEntity(
        catNum = catNum, title = "T", speaker = "S", year = 2020, genre = "", durationSeconds = 60,
        imageUrl = "", audioUrl = "https://x/1.mp3", description = "")

    @Test
    fun oldDetailsOfDownloadedTalksAreKept() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(
            InstrumentationRegistry.getInstrumentation().targetContext, FBADatabase::class.java).build()
        try {
            for (catNum in listOf("A1", "B2")) db.talkDao().insertTalk(row(catNum).copy(cachedAt = 1_000))
            db.talkDao().insertTalk(row("C3").copy(cachedAt = 9_000))
            db.downloadDao().insert(DownloadEntity(
                catNum = "A1", title = "T", speaker = "S", imageUrl = "", filePath = "/x.mp3", status = DownloadStatus.COMPLETE))
            db.talkDao().deleteOlderThan(5_000)
            assertNotNull(db.talkDao().getTalk("A1"))
            assertNull(db.talkDao().getTalk("B2"))
            assertNotNull(db.talkDao().getTalk("C3"))
        } finally {
            db.close()
        }
    }
}
