package com.dharmachakra.fba_android.di

import com.dharmachakra.fba_android.api.apis.AuthApi
import com.dharmachakra.fba_android.api.apis.CatalogueApi
import com.dharmachakra.fba_android.api.apis.MeApi
import com.dharmachakra.fba_android.api.apis.SearchApi
import com.dharmachakra.fba_android.api.apis.ServiceApi
import com.dharmachakra.fba_android.api.apis.UsageApi
import com.dharmachakra.fba_android.data.auth.TokenStore
import com.dharmachakra.fba_android.data.auth.V2Auth
import com.dharmachakra.fba_android.data.remote.api.ApiHeadersInterceptor
import com.dharmachakra.fba_android.data.remote.api.BearerInterceptor
import com.dharmachakra.fba_android.data.remote.api.TokenAuthenticator
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import com.dharmachakra.fba_android.BuildConfig
import okhttp3.OkHttpClient
import okhttp3.logging.HttpLoggingInterceptor
import java.util.concurrent.TimeUnit
import javax.inject.Named
import javax.inject.Singleton

/**
 * The generated FBA v2 API client. Two OkHttp clients:
 *  - "plainApiClient": the two required headers only. Used by the token endpoint
 *    (login / refresh), so refreshing never recurses through the authenticator.
 *  - "apiClient": the same headers plus a bearer token (when signed in) and a
 *    401 → refresh → retry authenticator. Used by everything else, so logged-in
 *    calls carry the token (resume positions, Order-only content).
 */
@Module
@InstallIn(SingletonComponent::class)
object ApiModule {
    private const val BASE_URL = "https://www.freebuddhistaudio.com/api/v2"

    /** Request line + status only, and only in debug builds (never headers or bodies: they carry tokens). */
    private fun debugLogging() = HttpLoggingInterceptor().apply {
        level = if (BuildConfig.DEBUG) HttpLoggingInterceptor.Level.BASIC else HttpLoggingInterceptor.Level.NONE
    }

    @Provides @Singleton @Named("plainApiClient")
    fun providePlainHttpClient(): OkHttpClient =
        OkHttpClient.Builder()
            .addInterceptor(ApiHeadersInterceptor())
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .build()

    /**
     * Shares the plain client's connection pool, so every API call reuses one
     * HTTPS connection (FBA: a new connection costs about 300 ms).
     */
    @Provides @Singleton @Named("apiClient")
    fun provideApiHttpClient(
        @Named("plainApiClient") plain: OkHttpClient,
        tokenStore: TokenStore,
        v2Auth: V2Auth,
    ): OkHttpClient =
        plain.newBuilder()
            .addInterceptor(BearerInterceptor(tokenStore))
            .authenticator(TokenAuthenticator(tokenStore, v2Auth))
            .addInterceptor(debugLogging())
            .build()

    @Provides @Singleton
    fun provideServiceApi(@Named("apiClient") client: OkHttpClient): ServiceApi = ServiceApi(BASE_URL, client)

    @Provides @Singleton
    fun provideCatalogueApi(@Named("apiClient") client: OkHttpClient): CatalogueApi = CatalogueApi(BASE_URL, client)

    @Provides @Singleton
    fun provideSearchApi(@Named("apiClient") client: OkHttpClient): SearchApi = SearchApi(BASE_URL, client)

    @Provides @Singleton
    fun providePodcastsApi(@Named("apiClient") client: OkHttpClient): com.dharmachakra.fba_android.api.apis.PodcastsApi =
        com.dharmachakra.fba_android.api.apis.PodcastsApi(BASE_URL, client)

    @Provides @Singleton
    fun provideMeApi(@Named("apiClient") client: OkHttpClient): MeApi = MeApi(BASE_URL, client)

    /** Anonymous counts go out on the plain client: they must never carry a sign-in token. */
    @Provides @Singleton
    fun provideUsageApi(@Named("plainApiClient") client: OkHttpClient): UsageApi = UsageApi(BASE_URL, client)

    @Provides @Singleton
    fun provideAuthApi(@Named("apiClient") client: OkHttpClient): AuthApi = AuthApi(BASE_URL, client)
}
