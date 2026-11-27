package com.dharmachakra.fba_android.data.auth

import android.net.Uri
import android.os.Build
import com.dharmachakra.fba_android.BuildConfig
import com.dharmachakra.fba_android.api.apis.AuthApi
import com.dharmachakra.fba_android.api.infrastructure.ClientException
import com.dharmachakra.fba_android.api.models.GrantType
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import javax.inject.Inject
import javax.inject.Named
import javax.inject.Singleton

/**
 * Sign-in with the FBA API: OAuth 2.1 authorization code + PKCE over the website's
 * Triratna single sign-on. The app opens [beginAuthorization] in the browser; the
 * site returns to `https://www.freebuddhistaudio.com/app/auth?code=…` (an App Link
 * only this app can receive), which [completeAuthorization] exchanges for tokens.
 * Uses a plain client (no bearer/authenticator) so refreshing can't recurse.
 */
@Singleton
class V2Auth @Inject constructor(
    @Named("plainApiClient") plainClient: OkHttpClient,
    private val tokenStore: TokenStore,
) {
    private val authApi = AuthApi(BASE, plainClient)
    private val refreshLock = Any()

    enum class Outcome { OK, REJECTED, NETWORK }

    /** Starts a sign-in: remembers a fresh verifier + state and returns the page to open. */
    fun beginAuthorization(): Uri {
        val verifier = Pkce.randomUrlSafe(64)
        val state = Pkce.randomUrlSafe(16)
        tokenStore.savePending(verifier, state)
        return Uri.parse(Pkce.authorizeUrl(BuildConfig.FBA_CLIENT_KEY, verifier, state))
    }

    suspend fun completeAuthorization(redirect: Uri): Outcome = withContext(Dispatchers.IO) {
        val parsed = Pkce.parseRedirect(
            code = redirect.getQueryParameter("code"),
            state = redirect.getQueryParameter("state"),
            error = redirect.getQueryParameter("error"),
            expectedState = tokenStore.pendingState(),
        )
        val verifier = tokenStore.pendingVerifier()
        if (parsed !is Pkce.Redirect.Code || verifier == null) return@withContext Outcome.REJECTED
        try {
            val t = authApi.token(
                grantType = GrantType.AUTHORIZATION_CODE,
                code = parsed.code,
                codeVerifier = verifier,
                redirectUri = Pkce.REDIRECT_URI,
                clientId = BuildConfig.FBA_CLIENT_KEY,
                deviceName = Build.MODEL.take(80),
            )
            tokenStore.save(t.accessToken, t.refreshToken, t.expiresIn)   // also clears the pending pair
            Outcome.OK
        } catch (e: ClientException) {
            if (!refused(e)) return@withContext Outcome.NETWORK
            tokenStore.clearPending()
            Outcome.REJECTED
        } catch (_: Exception) {
            Outcome.NETWORK   // the code is good for 5 minutes; the pending pair is kept for a retry
        }
    }

    /**
     * Swaps the refresh token for a new pair, one caller at a time (the server rotates
     * the refresh token on every use). [staleAccess] is the token the failed request
     * carried: if another thread has refreshed since, nothing more is needed.
     * Only a refusal from the server ends the session; a network error keeps it.
     */
    fun refreshBlocking(staleAccess: String?): Outcome = synchronized(refreshLock) {
        val current = tokenStore.accessToken()
        if (current != null && staleAccess != null && current != staleAccess) return Outcome.OK
        val rt = tokenStore.refreshToken() ?: return Outcome.REJECTED
        try {
            val t = authApi.token(grantType = GrantType.REFRESH_TOKEN, refreshToken = rt, clientId = BuildConfig.FBA_CLIENT_KEY)
            tokenStore.save(t.accessToken, t.refreshToken, t.expiresIn)
            Outcome.OK
        } catch (e: ClientException) {
            if (refused(e)) Outcome.REJECTED else Outcome.NETWORK
        } catch (_: Exception) {
            Outcome.NETWORK
        }
    }

    /** The token endpoint said no (invalid_grant and friends), as opposed to "try again later" (429). */
    private fun refused(e: ClientException) = e.statusCode == 400 || e.statusCode == 401 || e.statusCode == 403

    /** Ends this device's session on the server. Best effort. */
    suspend fun revoke(bearerClient: AuthApi) = withContext(Dispatchers.IO) {
        try { bearerClient.revoke() } catch (_: Exception) { }
    }

    companion object {
        const val BASE = "https://www.freebuddhistaudio.com/api/v2"
    }
}
