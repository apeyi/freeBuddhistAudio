package com.dharmachakra.fba_android.ui.components

import android.net.ConnectivityManager
import android.net.Network
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.launch

/** Runs [onRetry] when the phone gets a connection back while this is on screen. */
@Composable
fun RetryWhenOnline(onRetry: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val retry by rememberUpdatedState(onRetry)
    DisposableEffect(Unit) {
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        // Android reports the present connection as "available" straight away: that is no news.
        var online = connectivity?.activeNetwork != null
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (!online) scope.launch { retry() }
                online = true
            }

            override fun onLost(network: Network) { online = false }
        }
        runCatching { connectivity?.registerDefaultNetworkCallback(callback) }
        onDispose { runCatching { connectivity?.unregisterNetworkCallback(callback) } }
    }
}
