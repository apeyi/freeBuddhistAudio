package com.dharmachakra.fba_android.data.auth

import android.content.Context
import android.net.Uri
import com.dharmachakra.fba_android.api.apis.AuthApi
import com.dharmachakra.fba_android.api.apis.MeApi
import com.dharmachakra.fba_android.api.infrastructure.ClientException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext

data class AuthState(
    val loggedIn: Boolean = false,
    val username: String = "",
    val email: String = "",
    val avatarUrl: String = "",
    val isOrderMember: Boolean = false,
    /** True while the stored session is being verified at startup. */
    val checking: Boolean = false,
)

/** Where a browser sign-in has got to, for the sign-in screen. */
sealed class SignInStatus {
    data object Idle : SignInStatus()
    /** Back from the browser; swapping the code for tokens. */
    data object Finishing : SignInStatus()
    data class Failed(val message: String) : SignInStatus()
}

/**
 * The listener's FBA account. Signing in happens in the system browser ([V2Auth]);
 * the app only ever holds tokens ([TokenStore]), never the password. The profile
 * from `/me` is remembered so the account still shows offline.
 */
class AuthRepository(
    context: Context,
    private val tokens: TokenStore,
    private val v2Auth: V2Auth,
    private val meApi: MeApi,
    private val authApi: AuthApi,
) {
    private val profile = context.getSharedPreferences("auth_profile", Context.MODE_PRIVATE)

    private val _state = MutableStateFlow(storedState(checking = tokens.isLoggedIn))
    val state: StateFlow<AuthState> = _state

    val isLoggedIn: Boolean get() = _state.value.loggedIn

    /** Bumps whenever the listener signs in or out, so cached lists can be refetched. */
    private val _sessionChanges = MutableStateFlow(0)
    val sessionChanges: StateFlow<Int> = _sessionChanges

    init {
        // The refresh token was refused (expired, or revoked elsewhere): the session is over.
        tokens.onSignedOut = { forgetLocally() }
    }

    private val _signIn = MutableStateFlow<SignInStatus>(SignInStatus.Idle)
    val signIn: StateFlow<SignInStatus> = _signIn

    /** The page to open in the browser to sign in. */
    fun beginSignIn(): Uri {
        _signIn.value = SignInStatus.Idle
        return v2Auth.beginAuthorization()
    }

    /** Finishes a sign-in from the `/app/auth?code=…` return link. */
    suspend fun completeSignIn(redirect: Uri) {
        _signIn.value = SignInStatus.Finishing
        _signIn.value = when (v2Auth.completeAuthorization(redirect)) {
            V2Auth.Outcome.OK -> {
                _state.value = AuthState(loggedIn = true, checking = true)
                refresh()
                _sessionChanges.value += 1
                SignInStatus.Idle
            }
            V2Auth.Outcome.NETWORK -> SignInStatus.Failed("Couldn't finish signing in. Check your connection and try again.")
            V2Auth.Outcome.REJECTED -> SignInStatus.Failed("Couldn't finish signing in. Please try again.")
        }
    }

    /**
     * Re-check the session with FBA and refresh the profile (Order membership is as
     * of the last sign-in). Without a connection the remembered profile is kept.
     */
    suspend fun refresh(): Boolean {
        if (!tokens.isLoggedIn) {
            _state.value = AuthState()
            return false
        }
        _state.value = _state.value.copy(loggedIn = true, checking = true)
        return try {
            val me = withContext(Dispatchers.IO) { meApi.getMe() }
            profile.edit()
                .putString(KEY_NAME, me.displayName.ifBlank { me.username })
                .putString(KEY_EMAIL, me.email ?: "")
                .putString(KEY_AVATAR, me.avatar ?: "")
                .putBoolean(KEY_ORDER, me.isOrderMember)
                .apply()
            _state.value = storedState(checking = false)
            true
        } catch (e: ClientException) {
            // 401 after a refused refresh: TokenStore has already signed the user out.
            _state.value = if (tokens.isLoggedIn) storedState(checking = false) else AuthState()
            tokens.isLoggedIn
        } catch (_: Exception) {
            _state.value = storedState(checking = false)
            true
        }
    }

    /** Sign out on this device. Other devices and the website session are untouched. */
    suspend fun logout() {
        if (tokens.isLoggedIn) v2Auth.revoke(authApi)
        tokens.clear()
        forgetLocally()
    }

    private fun forgetLocally() {
        profile.edit().clear().apply()
        _state.value = AuthState()
        _sessionChanges.value += 1
    }

    private fun storedState(checking: Boolean) = AuthState(
        loggedIn = tokens.isLoggedIn,
        username = profile.getString(KEY_NAME, "") ?: "",
        email = profile.getString(KEY_EMAIL, "") ?: "",
        avatarUrl = profile.getString(KEY_AVATAR, "") ?: "",
        isOrderMember = profile.getBoolean(KEY_ORDER, false),
        checking = checking && tokens.isLoggedIn,
    )

    companion object {
        /** Triratna's account pages (opened in the browser). */
        const val FORGOT_DETAILS_URL = "https://thebuddhistcentre.com/user/password"
        private const val KEY_NAME = "name"
        private const val KEY_EMAIL = "email"
        private const val KEY_AVATAR = "avatar"
        private const val KEY_ORDER = "order"
    }
}
