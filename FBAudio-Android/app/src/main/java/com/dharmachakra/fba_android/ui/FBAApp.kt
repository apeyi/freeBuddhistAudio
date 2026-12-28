package com.dharmachakra.fba_android.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.dharmachakra.fba_android.ui.theme.FbaColors
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.dharmachakra.fba_android.FeatureFlags
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.ui.navigation.DONATE_URL
import com.dharmachakra.fba_android.ui.navigation.NavGraph
import com.dharmachakra.fba_android.ui.navigation.Routes
import com.dharmachakra.fba_android.ui.player.MiniPlayer
import com.dharmachakra.fba_android.ui.player.PlayerViewModel
import com.dharmachakra.fba_android.ui.theme.FBATheme

sealed class DeepLink {
    data class Talk(val catNum: String) : DeepLink()
    data class Series(val seriesId: String) : DeepLink()
    data class Speaker(val name: String) : DeepLink()
    /** The browser coming back from signing in, with the one-time code. */
    data class AuthReturn(val uri: android.net.Uri) : DeepLink()
}

@Composable
fun FBAApp(
    deepLink: DeepLink? = null,
    onDeepLinkConsumed: () -> Unit = {},
) {
    FBATheme {
        val context = LocalContext.current
        val navController = rememberNavController()
        val playerViewModel: PlayerViewModel = hiltViewModel()
        val appViewModel: AppViewModel = hiltViewModel()
        val navBackStackEntry by navController.currentBackStackEntryAsState()
        val currentRoute = navBackStackEntry?.destination?.route
        // The active tab is the section the screen belongs to: the nearest tab in the back
        // stack (a talk opened from Search keeps Search active; deep links fall back to Home).
        val backStack by navController.currentBackStack.collectAsStateWithLifecycle()
        val currentTab = backStack.lastOrNull { it.destination.route in TAB_ROUTES }?.destination?.route
        // "Playing from" in the player: the section playback is started in.
        LaunchedEffect(currentTab) {
            playerViewModel.setSection(TAB_LABELS[currentTab] ?: "", currentTab)
        }
        val isMember by appViewModel.isMember.collectAsStateWithLifecycle()
        val canDownload = !FeatureFlags.MEMBERSHIP_GATING || isMember

        // Handle deep link navigation — consumed exactly once, then cleared by
        // the activity so rotation/recreation doesn't re-navigate.
        LaunchedEffect(deepLink) {
            if (deepLink == null) return@LaunchedEffect
            // The activity is singleTask, so a link can arrive while a talk or speaker page is
            // already on top. Open the new one unless it is the very page being shown
            // (launchSingleTop would keep showing the old talk, since the route pattern matches).
            val top = navController.currentBackStackEntry
            fun showing(route: String, arg: String, value: String) =
                top?.destination?.route == route && top.arguments?.getString(arg) == value
            when (deepLink) {
                is DeepLink.Talk ->
                    if (!showing(Routes.DETAIL, "catNum", deepLink.catNum)) navController.navigate(Routes.detail(deepLink.catNum))
                is DeepLink.Series -> navController.navigate(
                    Routes.list(ContentSource.seriesByCatNum(deepLink.seriesId))
                )
                is DeepLink.Speaker ->
                    if (!showing(Routes.LIST, "source", ContentSource.speaker(deepLink.name).encode())) navController.navigate(Routes.browseForSpeaker(deepLink.name))
                is DeepLink.AuthReturn -> appViewModel.completeSignIn(deepLink.uri)
            }
            onDeepLinkConsumed()
        }

        val hideBottomBar = currentRoute == Routes.PLAYER || currentRoute == Routes.LOGIN
        val playerState by playerViewModel.uiState.collectAsStateWithLifecycle()

        playerState.message?.let { message ->
            LaunchedEffect(message) {
                android.widget.Toast.makeText(context, message, android.widget.Toast.LENGTH_LONG).show()
                playerViewModel.messageShown()
            }
        }

        // Post-playback delete prompt for downloaded talks
        if (playerState.deletePromptCatNum != null) {
            AlertDialog(
                onDismissRequest = { playerViewModel.dismissDeletePrompt() },
                title = { Text("Delete download?") },
                text = { Text("You've finished listening. Remove the offline files to free up space?") },
                confirmButton = {
                    TextButton(onClick = { playerViewModel.confirmDeleteAfterPlayback() }) {
                        Text("Delete")
                    }
                },
                dismissButton = {
                    TextButton(onClick = { playerViewModel.dismissDeletePrompt() }) {
                        Text("Keep")
                    }
                },
            )
        }

        // Up next: offered when a talk finishes, wherever it was played from.
        val upNext by playerViewModel.upNext.collectAsStateWithLifecycle()
        // One question at a time: the offer waits for "Delete download?".
        upNext?.takeIf { playerState.deletePromptCatNum == null }?.let { offer ->
            com.dharmachakra.fba_android.ui.player.UpNextSheet(
                state = offer,
                onPlayNow = { playerViewModel.playUpNext() },
                onNotNow = { playerViewModel.dismissUpNext() },
                onTalkClick = { catNum ->
                    playerViewModel.dismissUpNext()
                    navController.navigate(Routes.detail(catNum))
                },
                onSupport = {
                    playerViewModel.upNextSupportTapped()
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(DONATE_URL)))
                },
            )
        }

        Scaffold(
            // The full-screen player draws its colour under the status bar itself.
            contentWindowInsets = if (currentRoute == Routes.PLAYER) androidx.compose.foundation.layout.WindowInsets(0, 0, 0, 0)
                else androidx.compose.material3.ScaffoldDefaults.contentWindowInsets,
            bottomBar = {
                if (!hideBottomBar) {
                    Column {
                        val reading by appViewModel.readAloud.state.collectAsStateWithLifecycle()
                        com.dharmachakra.fba_android.ui.transcript.ReadAloudBar(
                            state = reading,
                            onOpen = { reading?.route?.let { navController.navigate(it) { launchSingleTop = true } } },
                            onToggle = { appViewModel.readAloud.toggle() },
                            onStop = { appViewModel.readAloud.stop() },
                        )
                        MiniPlayer(
                            viewModel = playerViewModel,
                            onExpand = {
                                navController.navigate(Routes.PLAYER) { launchSingleTop = true }
                            },
                        )
                        // The reader is a full page of text: no tab bar under it (as in the design).
                        if (currentRoute != Routes.TRANSCRIPT) FbaNavigationBar(
                            currentTab = currentTab,
                            navController = navController,
                            onDonate = { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(DONATE_URL))) },
                        )
                        // Without the tab bar, the bars above still keep clear of the system's gesture area.
                        else Spacer(Modifier.navigationBarsPadding())
                    }
                }
            }
        ) { paddingValues ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(paddingValues)
                    // The pages' own top bars must not leave room for the status bar a second time.
                    .consumeWindowInsets(paddingValues)
            ) {
                NavGraph(
                    navController = navController,
                    onPlayTalk = { catNum ->
                        playerViewModel.playTalk(catNum)
                        navController.navigate(Routes.PLAYER) { launchSingleTop = true }
                    },
                    onPlayChapter = { catNum, trackIndex ->
                        playerViewModel.playTalk(catNum, trackIndex)
                        navController.navigate(Routes.PLAYER) { launchSingleTop = true }
                    },
                    playerViewModel = playerViewModel,
                    canDownload = canDownload,
                )
            }
        }
    }
}

private val TAB_ROUTES = setOf(Routes.HOME, Routes.EXPLORE, Routes.SEARCH, Routes.MY_FBA)
private val TAB_LABELS = mapOf(Routes.HOME to "Home", Routes.EXPLORE to "Explore", Routes.SEARCH to "Search", Routes.MY_FBA to "My FBA")

/** One tab: route, label, filled (selected) and outlined icons. */
private data class FbaTab(val route: String?, val label: String, val selectedIcon: ImageVector, val icon: ImageVector)

/**
 * M3 navigation bar from the Android Candidate Release: Home, Explore, Donate, Search, My FBA.
 * Active indicator = accent tint, active icon filled in accent deep, others outlined, labels
 * always shown (active label bold). Donate opens the donation page and is never "selected".
 */
@Composable
private fun FbaNavigationBar(
    currentTab: String?,
    navController: androidx.navigation.NavHostController,
    onDonate: () -> Unit,
) {
    // Single-top + save/restore state so re-tapping a tab doesn't recreate its ViewModel,
    // tapping the current tab goes back to its first page.
    fun navigateToTab(route: String) {
        if (route == currentTab && navController.popBackStack(route, inclusive = false)) return
        // Home is where every tab starts from: leave the tab we're on as it is, for next time.
        // (navigate() with restoreState would bring that tab straight back.)
        if (route == Routes.HOME && navController.popBackStack(route, inclusive = false, saveState = true)) return
        navController.navigate(route) {
            popUpTo(Routes.HOME) { saveState = true }
            launchSingleTop = true
            restoreState = true
        }
    }
    val tabs = listOf(
        FbaTab(Routes.HOME, "Home", Icons.Filled.Home, Icons.Outlined.Home),
        FbaTab(Routes.EXPLORE, "Explore", Icons.Filled.GridView, Icons.Outlined.GridView),
        FbaTab(null, "Donate", Icons.Filled.Favorite, Icons.Outlined.FavoriteBorder),
        FbaTab(Routes.SEARCH, "Search", Icons.Filled.Search, Icons.Outlined.Search),
        FbaTab(Routes.MY_FBA, "My FBA", Icons.Filled.AccountCircle, Icons.Outlined.AccountCircle),
    )
    val unselected = Color(0xFF4A4A4A)
    NavigationBar(containerColor = FbaColors.circle) {
        tabs.forEach { tab ->
            val selected = tab.route != null && currentTab == tab.route
            NavigationBarItem(
                selected = selected,
                onClick = { if (tab.route == null) onDonate() else navigateToTab(tab.route) },
                icon = { Icon(if (selected) tab.selectedIcon else tab.icon, contentDescription = null) },
                label = { com.dharmachakra.fba_android.ui.components.CapTextSize {
                    Text(
                        tab.label,
                        maxLines = 1,
                        softWrap = false,
                        fontSize = 12.sp,
                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                    )
                } },
                colors = NavigationBarItemDefaults.colors(
                    selectedIconColor = MaterialTheme.colorScheme.onSecondaryContainer,
                    selectedTextColor = FbaColors.black,
                    indicatorColor = MaterialTheme.colorScheme.secondaryContainer,
                    unselectedIconColor = unselected,
                    unselectedTextColor = unselected,
                ),
            )
        }
    }
}
