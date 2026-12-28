package com.dharmachakra.fba_android.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration

/** "phone" or "tablet" (600 dp and wider either way up), for copy that names the device in hand. */
fun deviceWord(smallestScreenWidthDp: Int): String = if (smallestScreenWidthDp >= 600) "tablet" else "phone"

@Composable
fun thisDevice(): String = deviceWord(LocalConfiguration.current.smallestScreenWidthDp)
