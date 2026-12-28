package com.dharmachakra.fba_android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.mutableStateOf
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.dharmachakra.fba_android.ui.DeepLink
import com.dharmachakra.fba_android.ui.FBAApp
import com.dharmachakra.fba_android.ui.update.UpdateGate
import dagger.hilt.android.AndroidEntryPoint
import javax.inject.Inject

@AndroidEntryPoint
class MainActivity : ComponentActivity() {

    // Pending deep link, consumed exactly once by FBAApp. Held as state (rather
    // than re-calling setContent from onNewIntent, which would rebuild the whole
    // composition and wipe the back stack).
    private val pendingDeepLink = mutableStateOf<DeepLink?>(null)

    @Inject lateinit var usage: com.dharmachakra.fba_android.data.usage.UsageTracker

    @Inject lateinit var updates: com.dharmachakra.fba_android.data.update.UpdateChecker

    override fun onStart() {
        super.onStart()
        // FBA's anonymous counts: an install, and one "in use" per calendar month.
        usage.onAppActive()
        // Is this version still served? Asks at most once an hour; never blocks when it can't ask.
        updates.onAppActive()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The app is always light, so the system bars' symbols are always dark.
        val bars = SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = bars, navigationBarStyle = bars)
        requestNotificationPermission()
        readDebugMinimum(intent)
        // Only consume the launch intent's deep link on a fresh start — after a
        // configuration change the (persisted) intent has already been handled.
        if (savedInstanceState == null) {
            pendingDeepLink.value = extractDeepLink(intent)
        }
        setContent {
            UpdateGate {
                FBAApp(
                    deepLink = pendingDeepLink.value,
                    onDeepLinkConsumed = { pendingDeepLink.value = null },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        readDebugMinimum(intent)
        extractDeepLink(intent)?.let { pendingDeepLink.value = it }
    }

    /** Debug builds only: `--es fbaMinVersion 99.0.0` shows the update screen. */
    private fun readDebugMinimum(intent: Intent?) {
        if (BuildConfig.DEBUG) intent?.getStringExtra("fbaMinVersion")?.let { updates.debugMinimum = it }
    }

    private fun extractDeepLink(intent: Intent?): DeepLink? {
        val uri = intent?.data ?: return null

        // Custom scheme: fbaudio://talk/01, fbaudio://series/X04, fbaudio://speaker/Name
        if (uri.scheme == "fbaudio") {
            val id = uri.pathSegments.firstOrNull() ?: return null
            return when (uri.host) {
                "talk" -> DeepLink.Talk(id)
                "series" -> DeepLink.Series(id)
                "speaker" -> DeepLink.Speaker(id)
                else -> null
            }
        }

        // Back from signing in: https://www.freebuddhistaudio.com/app/auth?code=…&state=…
        if (com.dharmachakra.fba_android.data.auth.Pkce.isRedirect(uri.scheme, uri.host, uri.path)) {
            return DeepLink.AuthReturn(uri)
        }

        // HTTPS deep links: freebuddhistaudio.com/audio/details?num=01
        val host = uri.host ?: return null
        if (host != "www.freebuddhistaudio.com" && host != "freebuddhistaudio.com") return null
        val path = uri.path ?: return null
        return when {
            path.startsWith("/audio/details") ->
                uri.getQueryParameter("num")?.let { DeepLink.Talk(it) }
            path.startsWith("/series/details") ->
                uri.getQueryParameter("num")?.let { DeepLink.Series(it) }
            path.startsWith("/browse") ->
                uri.getQueryParameter("s")?.let { DeepLink.Speaker(it) }
            else -> null
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001,
                )
            }
        }
    }
}
