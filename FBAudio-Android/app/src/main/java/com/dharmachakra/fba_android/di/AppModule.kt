package com.dharmachakra.fba_android.di

import android.content.Context
import com.dharmachakra.fba_android.data.local.FBADatabase
import com.dharmachakra.fba_android.data.local.TalkDao
import com.dharmachakra.fba_android.data.local.DownloadDao
import com.dharmachakra.fba_android.data.local.RecentlyListenedDao
import com.dharmachakra.fba_android.data.repository.TalkRepository
import com.dharmachakra.fba_android.data.repository.DownloadRepository
import com.dharmachakra.fba_android.data.repository.ContentRepository
import com.dharmachakra.fba_android.data.local.AppSettings
import com.dharmachakra.fba_android.data.local.ContentCache
import com.dharmachakra.fba_android.data.auth.AuthRepository
import com.dharmachakra.fba_android.data.auth.MembershipRepository
import com.dharmachakra.fba_android.data.repository.HistoryRepository
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import com.dharmachakra.fba_android.BuildConfig
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import okhttp3.OkHttpClient
import okhttp3.logging.HttpLoggingInterceptor
import java.util.concurrent.TimeUnit
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object AppModule {

    /**
     * Application-lifetime scope for persistence writes that must outlive the
     * ViewModel that issued them (e.g. the final playback-position save when
     * the player's ViewModel is cleared — viewModelScope cancels those mid-write).
     */
    @Provides
    @Singleton
    fun provideApplicationScope(): CoroutineScope =
        CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** For audio, images and file sizes. API calls use the clients in [ApiModule]. */
    @Provides
    @Singleton
    fun provideOkHttpClient(): OkHttpClient {
        return OkHttpClient.Builder()
            .connectTimeout(30, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .addInterceptor { chain ->
                chain.proceed(
                    chain.request().newBuilder()
                        .header("User-Agent", "FBAudio/${BuildConfig.VERSION_NAME} (Android)")
                        .build()
                )
            }
            .followRedirects(true)
            .addInterceptor(
                HttpLoggingInterceptor().apply {
                    level = if (BuildConfig.DEBUG) HttpLoggingInterceptor.Level.BASIC
                            else HttpLoggingInterceptor.Level.NONE
                }
            )
            .build()
    }

    @Provides
    @Singleton
    fun provideDatabase(@ApplicationContext context: Context): FBADatabase {
        return FBADatabase.create(context)
    }

    @Provides
    fun provideTalkDao(db: FBADatabase): TalkDao = db.talkDao()

    @Provides
    fun provideDownloadDao(db: FBADatabase): DownloadDao = db.downloadDao()

    @Provides
    fun provideRecentlyListenedDao(db: FBADatabase): RecentlyListenedDao = db.recentlyListenedDao()

    @Provides
    @Singleton
    fun provideTalkRepository(
        v2: com.dharmachakra.fba_android.data.remote.api.V2Catalogue,
        trackDurations: com.dharmachakra.fba_android.data.remote.TrackDurations,
        talkDao: TalkDao,
    ): TalkRepository {
        return TalkRepository(v2, trackDurations, talkDao)
    }

    @Provides
    @Singleton
    fun provideAppSettings(@ApplicationContext context: Context): AppSettings = AppSettings(context)

    @Provides
    @Singleton
    fun provideContentCache(@ApplicationContext context: Context): ContentCache = ContentCache(context)

    @Provides
    @Singleton
    fun provideContentRepository(
        v2: com.dharmachakra.fba_android.data.remote.api.V2Catalogue,
        cache: ContentCache,
        settings: AppSettings,
    ): ContentRepository = ContentRepository(v2, cache, settings)

    @Provides
    @Singleton
    fun provideAuthRepository(
        @ApplicationContext context: Context,
        tokens: com.dharmachakra.fba_android.data.auth.TokenStore,
        v2Auth: com.dharmachakra.fba_android.data.auth.V2Auth,
        meApi: com.dharmachakra.fba_android.api.apis.MeApi,
        authApi: com.dharmachakra.fba_android.api.apis.AuthApi,
    ): AuthRepository = AuthRepository(context, tokens, v2Auth, meApi, authApi)

    @Provides
    @Singleton
    fun provideMembershipRepository(): MembershipRepository = MembershipRepository()

    @Provides
    @Singleton
    fun provideHistoryRepository(
        me: com.dharmachakra.fba_android.api.apis.MeApi,
        auth: AuthRepository,
        recentlyListenedDao: RecentlyListenedDao,
        talkRepository: TalkRepository,
    ): HistoryRepository = HistoryRepository(me, auth, recentlyListenedDao, talkRepository)

    @Provides
    @Singleton
    fun provideDownloadRepository(
        downloadDao: DownloadDao,
        @ApplicationContext context: Context,
    ): DownloadRepository {
        return DownloadRepository(downloadDao, context)
    }
}
