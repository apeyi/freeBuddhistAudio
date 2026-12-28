package com.dharmachakra.fba_android.ui.update

import android.app.Activity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dharmachakra.fba_android.ui.AppViewModel
import com.dharmachakra.fba_android.ui.components.FbaPrimaryButton
import com.dharmachakra.fba_android.ui.theme.FBATheme
import com.dharmachakra.fba_android.ui.theme.FbaColors

/**
 * Shows the app, or the update screen in its place when FBA no longer serves this version.
 * Playback lives in the service, so a talk that is playing carries on, with its controls in the
 * notification and on the lock screen. Mirrors iOS `UpdateGate`.
 */
@Composable
fun UpdateGate(viewModel: AppViewModel = hiltViewModel(), content: @Composable () -> Unit) {
    val updateRequired by viewModel.updateRequired.collectAsStateWithLifecycle()
    if (!updateRequired) {
        content()
        return
    }
    val activity = LocalContext.current as? Activity
    FBATheme { UpdateScreen(onUpdate = { activity?.let(StoreUpdate::start) }) }
}

@Composable
private fun UpdateScreen(onUpdate: () -> Unit) {
    Box(Modifier.fillMaxSize().background(FbaColors.white).safeDrawingPadding(), contentAlignment = Alignment.Center) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).widthIn(max = 420.dp).padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Please update the app", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() })
            Text(
                "This version is too old to work with Free Buddhist Audio. Your downloads and listening history will still be here after the update.",
                fontSize = 16.sp, lineHeight = 24.sp, color = FbaColors.black, textAlign = TextAlign.Center,
            )
            FbaPrimaryButton("Update", onUpdate, Modifier.padding(top = 12.dp))
        }
    }
}
