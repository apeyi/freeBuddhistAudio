package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.data.auth.Pkce
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PkceTest {
    /** The worked example in RFC 7636, appendix B. */
    @Test
    fun challengeMatchesRfc7636Example() {
        assertEquals(
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
            Pkce.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
        )
    }

    @Test
    fun verifierIsUrlSafeAndLongEnough() {
        val v = Pkce.randomUrlSafe(64)
        assertTrue(v.length in 43..128)                       // RFC 7636 4.1
        assertTrue(v.all { it.isLetterOrDigit() || it == '-' || it == '_' })
        assertNotEquals(v, Pkce.randomUrlSafe(64))
    }

    @Test
    fun authorizeUrlCarriesTheStandardParameters() {
        val url = Pkce.authorizeUrl("key123", "verifier", "st/ate")
        assertTrue(url.startsWith("https://www.freebuddhistaudio.com/api/v2/auth/authorize?response_type=code&client_id=key123"))
        assertTrue(url.contains("&redirect_uri=https%3A%2F%2Fwww.freebuddhistaudio.com%2Fapp%2Fauth"))
        assertTrue(url.contains("&code_challenge=${Pkce.challenge("verifier")}&code_challenge_method=S256"))
        assertTrue(url.contains("&state=st%2Fate&"))
        assertTrue("always asks for the login form", url.endsWith("&prompt=login"))
    }

    @Test
    fun onlyTheSignInAddressCountsAsTheRedirect() {
        assertTrue(Pkce.isRedirect("https", "www.freebuddhistaudio.com", "/app/auth"))
        assertFalse(Pkce.isRedirect("https", "www.freebuddhistaudio.com", "/audio/details"))
        assertFalse(Pkce.isRedirect("https", "evil.example", "/app/auth"))
        assertFalse(Pkce.isRedirect("fbaudio", "auth", null))
    }

    @Test
    fun redirectNeedsTheStateThisAppSent() {
        assertEquals(Pkce.Redirect.Code("c1"), Pkce.parseRedirect("c1", "s1", null, "s1"))
        assertTrue(Pkce.parseRedirect("c1", "other", null, "s1") is Pkce.Redirect.Rejected)
        assertTrue(Pkce.parseRedirect("c1", "s1", null, null) is Pkce.Redirect.Rejected)   // no sign-in in progress
        assertTrue(Pkce.parseRedirect(null, "s1", "invalid_request", "s1") is Pkce.Redirect.Rejected)
        assertTrue(Pkce.parseRedirect(null, "s1", null, "s1") is Pkce.Redirect.Rejected)
    }

    @Test
    fun retryAfterIsHonouredWithinSaneLimits() {
        val delay = com.dharmachakra.fba_android.data.remote.api.RetryAfter::delayMs
        assertEquals(1_000L, delay("1"))
        assertEquals(1_000L, delay(null))                 // header missing: FBA's usual second
        assertEquals(1_000L, delay("Wed, 21 Oct 2026 07:28:00 GMT"))   // date form: fall back
        assertEquals(5_000L, delay("120"))                // never hang a screen for minutes
        assertEquals(500L, delay("0"))
    }
}
