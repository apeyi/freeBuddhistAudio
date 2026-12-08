package com.dharmachakra.fba_android.data.auth

import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64

/** PKCE (RFC 7636) and the authorize/redirect URL rules. Pure, unit-tested in `PkceTest`. */
object Pkce {
    const val REDIRECT_URI = "https://www.freebuddhistaudio.com/app/auth"
    const val AUTHORIZE_URL = "https://www.freebuddhistaudio.com/api/v2/auth/authorize"

    private val urlEncoder = Base64.getUrlEncoder().withoutPadding()

    fun randomUrlSafe(bytes: Int): String {
        val b = ByteArray(bytes); SecureRandom().nextBytes(b)
        return urlEncoder.encodeToString(b)
    }

    /** The S256 code challenge for a verifier. */
    fun challenge(verifier: String): String =
        urlEncoder.encodeToString(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII)))

    fun authorizeUrl(clientId: String, verifier: String, state: String): String {
        fun enc(v: String) = java.net.URLEncoder.encode(v, "UTF-8")
        return AUTHORIZE_URL +
            "?response_type=code" +
            "&client_id=${enc(clientId)}" +
            "&redirect_uri=${enc(REDIRECT_URI)}" +
            "&code_challenge=${enc(challenge(verifier))}" +
            "&code_challenge_method=S256" +
            "&state=${enc(state)}" +
            // Always show the login form, so whoever holds the phone signs in as themselves
            // even when the browser still has someone else's session (shared phones).
            "&prompt=login"
    }

    /** True for the sign-in return address (and nothing else on the site). */
    fun isRedirect(scheme: String?, host: String?, path: String?): Boolean =
        scheme == "https" && host == "www.freebuddhistaudio.com" && (path == "/app/auth" || path == "/app/auth/")

    sealed class Redirect {
        data class Code(val code: String) : Redirect()
        /** The server returned an error, or the state doesn't match the sign-in this app started. */
        data class Rejected(val reason: String) : Redirect()
    }

    /** Checks the redirect's `state` against the one this app sent, then yields the code. */
    fun parseRedirect(code: String?, state: String?, error: String?, expectedState: String?): Redirect = when {
        expectedState.isNullOrBlank() -> Redirect.Rejected("no sign-in in progress")
        state != expectedState -> Redirect.Rejected("state mismatch")
        !error.isNullOrBlank() -> Redirect.Rejected(error)
        code.isNullOrBlank() -> Redirect.Rejected("no code")
        else -> Redirect.Code(code)
    }
}
