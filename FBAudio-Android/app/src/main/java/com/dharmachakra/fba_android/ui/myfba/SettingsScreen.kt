package com.dharmachakra.fba_android.ui.myfba

import com.dharmachakra.fba_android.ui.components.FbaSheet
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.draw.clip
import com.dharmachakra.fba_android.ui.components.thisDevice
import com.dharmachakra.fba_android.data.remote.api.V2Catalogue
import com.dharmachakra.fba_android.domain.TalkLanguages
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dharmachakra.fba_android.BuildConfig
import com.dharmachakra.fba_android.ui.theme.FbaColors

/**
 * Settings (SPEC "Settings"): Playback (Play the next talk automatically, Download over Wi-Fi only), Talks (Talk languages),
 * Listening history (Clear listening history), Storage (Downloads, Remove all downloads) and
 * About (Contact support, Privacy policy, Version). No remastered setting: the switch is on each remastered talk.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    onBack: () -> Unit,
    onDownloadsClick: () -> Unit = {},
    onContactSupport: () -> Unit = {},
    onPrivacyPolicy: () -> Unit = {},
    /** The history is gone: also clear a talk waiting in the Now Playing bar. */
    onHistoryCleared: () -> Unit = {},
    viewModel: MyFbaViewModel = hiltViewModel(),
) {
    val talkLanguages by viewModel.talkLanguages.collectAsStateWithLifecycle()
    val allLanguages by viewModel.languages.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { viewModel.loadLanguages() }
    val wifiOnly by viewModel.wifiOnlyDownloads.collectAsStateWithLifecycle()
    val autoplayNext by viewModel.autoplayNext.collectAsStateWithLifecycle()
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val auth by viewModel.authState.collectAsStateWithLifecycle()
    var languages by remember { mutableStateOf(false) }
    var clearHistory by remember { mutableStateOf(false) }
    var removeDownloads by remember { mutableStateOf(false) }

    if (languages) {
        BackHandler { languages = false }
        TalkLanguagesPage(allLanguages, talkLanguages, onToggle = { viewModel.toggleTalkLanguage(it) }, onBack = { languages = false })
        return
    }

    Scaffold(
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        containerColor = Color.White,
        topBar = {
            Row(Modifier.fillMaxWidth().height(54.dp).padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack, modifier = Modifier.size(40.dp)) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = FbaColors.black)
                }
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
            Text("Settings", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                modifier = Modifier.padding(horizontal = PageMargin))

            GroupHeader("Playback")
            SwitchRow("Play the next talk automatically", autoplayNext) { viewModel.setAutoplayNext(it) }
            Footnote("When on, the Up next sheet starts the next talk 10 seconds after a talk ends.")
            SwitchRow("Download over Wi-Fi only", wifiOnly) { viewModel.setWifiOnlyDownloads(it) }
            Footnote("Downloads wait for Wi-Fi, so they don't use mobile data.")

            GroupHeader("Talks")
            NavRow(
                "Talk languages",
                TalkLanguages.summary(talkLanguages, allLanguages.associate { it.code to TalkLanguages.label(it.code, it.name, it.nativeName) }),
                { languages = true },
            )

            GroupHeader("Listening history")
            NavRow("Clear listening history", null, { clearHistory = true }, titleColor = FbaColors.destructive)
            Footnote("Removes the talks you've played and your place in them from this ${thisDevice()}.")

            GroupHeader("Storage")
            NavRow("Downloads", MyFbaRules.formatBytes(state.downloadBytes), onDownloadsClick)
            if (state.downloadCount > 0) {
                NavRow("Remove all downloads", null, { removeDownloads = true }, titleColor = FbaColors.destructive)
            }

            GroupHeader("About")
            NavRow("Contact support", null, onContactSupport)
            NavRow("Privacy policy", null, onPrivacyPolicy)
            Row(Modifier.fillMaxWidth().padding(horizontal = PageMargin, vertical = 14.dp)) {
                Text("Version", fontSize = 17.sp, color = FbaColors.black, modifier = Modifier.weight(1f))
                Text(BuildConfig.VERSION_NAME, fontSize = 15.sp, color = FbaColors.meta)
            }
        }
    }

    if (clearHistory) {
        // Action sheet (SPEC): clear on this phone; when signed in, also from the FBA account; Cancel.
        FbaSheet({ clearHistory = false }) {
            Column {
                Text("Clear listening history?", fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 24.dp))
                Text("This can't be undone.", fontSize = 15.sp, color = FbaColors.meta, modifier = Modifier.padding(horizontal = 24.dp, vertical = 6.dp))
                SheetAction("Clear on this ${thisDevice()}", FbaColors.destructive) { viewModel.clearHistory(alsoAccount = false); onHistoryCleared(); clearHistory = false }
                if (auth.loggedIn) {
                    SheetAction("Also clear from my FBA account", FbaColors.destructive) { viewModel.clearHistory(alsoAccount = true); onHistoryCleared(); clearHistory = false }
                }
                SheetAction("Cancel", FbaColors.black) { clearHistory = false }
            }
        }
    }

    if (removeDownloads) {
        AlertDialog(
            onDismissRequest = { removeDownloads = false },
            title = { Text("Remove all downloads?") },
            text = { Text("${MyFbaRules.downloadsSummary(state.downloadCount, state.downloadBytes)} will be removed from this ${thisDevice()}. You can download them again at any time.") },
            confirmButton = {
                TextButton(onClick = { viewModel.removeAllDownloads(); removeDownloads = false }) {
                    Text("Remove", color = FbaColors.destructive)
                }
            },
            dismissButton = { TextButton(onClick = { removeDownloads = false }) { Text("Cancel") } },
            containerColor = Color.White,
        )
    }
}

/**
 * Settings, Talk languages: the site's languages with ticks; several can be ticked, and none
 * ticked means every language. The app itself stays in English.
 */
@Composable
private fun TalkLanguagesPage(
    languages: List<V2Catalogue.LanguageEntry>,
    selected: Set<String>,
    onToggle: (String) -> Unit,
    onBack: () -> Unit,
) {
    Scaffold(
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        containerColor = FbaColors.circle,
        topBar = {
            Row(Modifier.fillMaxWidth().height(54.dp).padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack, modifier = Modifier.size(40.dp)) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = FbaColors.black)
                }
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()).padding(horizontal = PageMargin).padding(bottom = 24.dp)) {
            Text("Talk languages", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = FbaColors.black)
            Text(
                "Talks in these languages appear in New on FBA, Popular and your search results. You can still browse any language from Explore.",
                fontSize = 13.sp, lineHeight = 19.sp, color = FbaColors.meta, modifier = Modifier.padding(top = 6.dp, bottom = 10.dp),
            )
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color.White)) {
                languages.forEachIndexed { index, language ->
                    val ticked = language.code in selected
                    if (index > 0) HorizontalDivider(color = FbaColors.divider, modifier = Modifier.padding(horizontal = 16.dp))
                    Row(
                        Modifier.fillMaxWidth()
                            .toggleable(value = ticked, role = Role.Checkbox, onValueChange = { onToggle(language.code) })
                            .heightIn(min = 48.dp).padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(TalkLanguages.label(language.code, language.name, language.nativeName), fontSize = 16.sp,
                            color = FbaColors.black, modifier = Modifier.weight(1f))
                        if (ticked) Icon(Icons.Default.Check, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                    }
                }
            }
            Text(
                if (selected.isEmpty()) "Nothing ticked, so talks in every language appear. The app itself stays in English."
                else "Tick as many as you like. The app itself stays in English.",
                fontSize = 13.sp, lineHeight = 18.sp, color = FbaColors.meta, modifier = Modifier.padding(top = 10.dp),
            )
        }
    }
}

@Composable
private fun SwitchRow(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Column {
        Row(
            Modifier.fillMaxWidth().toggleable(value = checked, role = Role.Switch, onValueChange = onChange).padding(horizontal = PageMargin, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, fontSize = 17.sp, color = FbaColors.black, modifier = Modifier.weight(1f))
            Switch(checked = checked, onCheckedChange = null)
        }
        HorizontalDivider(color = FbaColors.divider, modifier = Modifier.padding(start = PageMargin))
    }
}

@Composable
private fun Footnote(text: String) {
    Text(text, fontSize = 13.sp, lineHeight = 18.sp, color = FbaColors.meta,
        modifier = Modifier.padding(horizontal = PageMargin).padding(top = 6.dp))
}

@Composable
private fun SheetAction(label: String, color: Color, onClick: () -> Unit) {
    Text(label, fontSize = 17.sp, color = color, modifier = Modifier.fillMaxWidth()
        .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 24.dp, vertical = 14.dp))
}
