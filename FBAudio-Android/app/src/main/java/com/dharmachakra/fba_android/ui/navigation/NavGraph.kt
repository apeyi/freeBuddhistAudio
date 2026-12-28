package com.dharmachakra.fba_android.ui.navigation

import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.navArgument
import com.dharmachakra.fba_android.FeatureFlags
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.MenuNode
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.ui.auth.LoginScreen
import com.dharmachakra.fba_android.ui.browse.BrowseScreen
import com.dharmachakra.fba_android.ui.collections.CollectionsScreen
import com.dharmachakra.fba_android.ui.detail.DetailScreen
import com.dharmachakra.fba_android.ui.downloads.DownloadsScreen
import com.dharmachakra.fba_android.ui.home.HomeScreen
import com.dharmachakra.fba_android.ui.join.JoinScreen
import com.dharmachakra.fba_android.ui.legacy.DigitalLegacyScreen
import com.dharmachakra.fba_android.ui.list.ListScreen
import com.dharmachakra.fba_android.ui.menu.MenuListScreen
import com.dharmachakra.fba_android.ui.myfba.HelpScreen
import com.dharmachakra.fba_android.ui.myfba.HistoryScreen
import com.dharmachakra.fba_android.ui.myfba.MyFbaScreen
import com.dharmachakra.fba_android.ui.myfba.SettingsScreen
import com.dharmachakra.fba_android.ui.player.PlayerScreen
import com.dharmachakra.fba_android.ui.player.PlayerViewModel
import com.dharmachakra.fba_android.ui.search.SearchScreen
import com.dharmachakra.fba_android.ui.transcript.TranscriptScreen

/** FBA's privacy policy for the app (Settings, About). */
const val PRIVACY_URL = "https://www.freebuddhistaudio.com/app-privacy"
const val DONATE_URL = "https://www.freebuddhistaudio.com/donate?source=app"
// Triratna accounts are managed on thebuddhistcentre.com (the SSO's own
// "forgot password" link points here); the app can't change an SSO password itself.
/** Manage account (name, photo, password) lives on the Triratna sign-in site. */
const val MANAGE_ACCOUNT_URL = "https://thebuddhistcentre.com/user/password"

@Composable
fun NavGraph(
    navController: NavHostController,
    onPlayTalk: (String) -> Unit,
    onPlayChapter: (String, Int) -> Unit = { catNum, _ -> onPlayTalk(catNum) },
    playerViewModel: PlayerViewModel,
    /** Downloads are member-only when gating is on; non-members land on Join. */
    canDownload: Boolean = true,
) {
    val context = LocalContext.current
    val openUrl: (String) -> Unit = { url ->
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }
    val onDonate = { openUrl(DONATE_URL) }

    /** Talks → detail; series → series list; speaker/place/year tiles → their listing. */
    val onItemClick: (SearchResult) -> Unit = { item ->
        when {
            item.isSeries -> navController.navigate(Routes.seriesFromHref(item.path))
            item.isCollection -> Regex("/collection/([^/?#]+)").find(item.path)?.groupValues?.get(1)?.let { slug ->
                navController.navigate(Routes.list(ContentSource.NamedCollection(slug), item.title))
            }
            item.isBrowseLink -> navController.navigate(
                Routes.list(ContentSource.Browse(item.path.removePrefix("https://www.freebuddhistaudio.com")), item.title)
            )
            else -> navController.navigate(Routes.detail(item.catNum))
        }
    }

    /** Menu entries → the right screen for their link type. */
    val onMenuNodeClick: (List<String>, MenuNode) -> Unit = { parentPath, node ->
        when {
            node.hasChildren -> navController.navigate(Routes.menu(parentPath + node.label, node.label))
            node.isExternal -> openUrl(node.link)
            node.talkCatNum != null -> navController.navigate(Routes.detail(node.talkCatNum!!))
            // A navigable list, else fall back to opening the web page (genuine
            // site pages: about, contact, podcasts, transcript lists).
            else -> node.toSource()?.let { navController.navigate(Routes.list(it, node.label)) }
                ?: node.link.takeIf { it.startsWith("http") }?.let { openUrl(it) }
        }
    }

    NavHost(navController = navController, startDestination = Routes.HOME) {
        composable(Routes.HOME) {
            HomeScreen(
                onSangharakshitaByYearClick = { navController.navigate(Routes.SANGHARAKSHITA_BY_YEAR) },
                onSangharakshitaSeriesClick = {
                    navController.navigate(Routes.list(ContentSource.ApiCollection("series_sangharakshita", "Series by Sangharakshita")))
                },
                onDigitalLegacyClick = { navController.navigate(Routes.DIGITAL_LEGACY) },
                onCollectionsClick = { navController.navigate(Routes.COLLECTIONS) },
                onSourceClick = { source, title -> navController.navigate(Routes.list(source, title)) },
                onMenuClick = { path, title -> navController.navigate(Routes.menu(path, title)) },
                onDonateClick = onDonate,
                onLoginClick = { navController.navigate(Routes.LOGIN) },
                onAccountClick = {
                    // Switch to the My FBA tab (same navigation the tab bar uses)
                    navController.navigate(Routes.MY_FBA) {
                        popUpTo(Routes.HOME) { saveState = true }
                        launchSingleTop = true
                        restoreState = true
                    }
                },
                onOpenUrl = openUrl,
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onSeriesClick = { navController.navigate(Routes.list(ContentSource.seriesByCatNum(it))) },
            )
        }
        composable(Routes.SEARCH) {
            SearchScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onItemClick = onItemClick,
                onBack = { navController.popBackStack() },
                onOpenUrl = openUrl,
                onTranscriptClick = { id, query -> navController.navigate(Routes.text(id, query)) },
                onSignIn = { navController.navigate(Routes.LOGIN) },
                playerViewModel = playerViewModel,
            )
        }
        composable(
            route = Routes.DETAIL,
            arguments = listOf(navArgument("catNum") { type = NavType.StringType })
        ) { backStackEntry ->
            val catNum = backStackEntry.arguments?.getString("catNum") ?: return@composable
            DetailScreen(
                catNum = catNum,
                onPlay = onPlayTalk,
                onPlayChapter = onPlayChapter,
                onPlayFromStart = { cat ->
                    playerViewModel.playTalk(cat, fromStart = true)
                    navController.navigate(Routes.PLAYER) { launchSingleTop = true }
                },
                onPlaceClick = { slug, name ->
                    navController.navigate(Routes.list(ContentSource.Browse("/browse?p=${Uri.encode(slug)}"), name))
                },
                onYearClick = { year ->
                    navController.navigate(Routes.list(ContentSource.Browse("/browse?y=$year"), "Talks from $year"))
                },
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onDigitalLegacyClick = { navController.navigate(Routes.DIGITAL_LEGACY) },
                onBack = { navController.popBackStack() },
                onSpeakerClick = { speakerName ->
                    navController.navigate(Routes.browseForSpeaker(speakerName))
                },
                onSeriesClick = { seriesHref -> navController.navigate(Routes.seriesFromHref(seriesHref)) },
                onTranscriptClick = { url ->
                    navController.navigate(Routes.transcript(url, catNum))
                },
                onDonateClick = onDonate,
                onJoinClick = { navController.navigate(Routes.JOIN) },
                canDownload = canDownload,
                playerViewModel = playerViewModel,
            )
        }
        composable(Routes.DOWNLOADS) {
            DownloadsScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
            )
        }
        composable(Routes.JOIN) {
            JoinScreen(onDonateClick = onDonate, onBack = { navController.popBackStack() })
        }
        composable(Routes.MY_FBA) {
            MyFbaScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onDonateClick = onDonate,
                onLoginClick = { navController.navigate(Routes.LOGIN) },
                onJoinClick = { navController.navigate(Routes.JOIN) },
                onSettingsClick = { navController.navigate(Routes.SETTINGS) },
                onDownloadsClick = { navController.navigate(if (canDownload) Routes.DOWNLOADS else Routes.JOIN) },
                onContinueSeeAll = { navController.navigate(Routes.CONTINUE_LISTENING) },
                onHistoryClick = { navController.navigate(Routes.HISTORY) },
                onHelpClick = { navController.navigate(Routes.HELP) },
                onPodcastClick = { navController.navigate(Routes.podcast(it)) },
                onExploreClick = {
                    navController.navigate(Routes.EXPLORE) {
                        popUpTo(Routes.HOME) { saveState = true }
                        launchSingleTop = true
                        restoreState = true
                    }
                },
                onManageAccount = { openUrl(MANAGE_ACCOUNT_URL) },
                playerViewModel = playerViewModel,
            )
        }
        composable(Routes.CONTINUE_LISTENING) {
            HistoryScreen(
                continueOnly = true,
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
                onFullHistory = { navController.navigate(Routes.HISTORY) },
                playerViewModel = playerViewModel,
            )
        }
        composable(Routes.HISTORY) {
            HistoryScreen(
                continueOnly = false,
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
                playerViewModel = playerViewModel,
            )
        }
        composable(Routes.HELP) {
            HelpScreen(onBack = { navController.popBackStack() }, onOpenUrl = openUrl, playerViewModel = playerViewModel)
        }
        composable(Routes.SETTINGS) {
            SettingsScreen(
                onBack = { navController.popBackStack() },
                onDownloadsClick = { navController.navigate(if (canDownload) Routes.DOWNLOADS else Routes.JOIN) },
                onContactSupport = { navController.navigate(Routes.HELP) },
                onPrivacyPolicy = { openUrl(PRIVACY_URL) },
            )
        }
        if (FeatureFlags.AUTH) {
            composable(Routes.LOGIN) {
                LoginScreen(onDone = { navController.popBackStack() })
            }
        }
        composable(Routes.EXPLORE) {
            com.dharmachakra.fba_android.ui.explore.ExploreScreen(
                onItemClick = onItemClick,
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onSourceClick = { source, title -> navController.navigate(Routes.list(source, title)) },
                onMenuClick = { path, title -> navController.navigate(Routes.menu(path, title)) },
                onContinueSeeAll = { navController.navigate(Routes.CONTINUE_LISTENING) },
                onLanguagesSettings = { navController.navigate(Routes.SETTINGS) },
                onDigitalLegacyClick = { navController.navigate(Routes.DIGITAL_LEGACY) },
                onDonateClick = onDonate,
                onPodcastClick = { navController.navigate(Routes.podcast(it)) },
                onPlayEpisode = { playerViewModel.playTalk(it) },
            )
        }
        composable(
            route = Routes.PODCAST,
            arguments = listOf(navArgument("slug") { type = NavType.StringType }),
        ) {
            com.dharmachakra.fba_android.ui.podcast.PodcastScreen(
                onBack = { navController.popBackStack() },
                onOpenUrl = openUrl,
                playerViewModel = playerViewModel,
            )
        }
        composable(Routes.COLLECTIONS) {
            CollectionsScreen(
                onCollectionClick = { node -> onMenuNodeClick(listOf("collections"), node) },
                onSourceClick = { source, title -> navController.navigate(Routes.list(source, title)) },
                onMenuClick = { path, title -> navController.navigate(Routes.menu(path, title)) },
                onBack = { navController.popBackStack() },
            )
        }
        composable(Routes.DIGITAL_LEGACY) {
            DigitalLegacyScreen(
                onSeriesClick = { path -> navController.navigate(Routes.list(ContentSource.Series(path))) },
                onDonateClick = onDonate,
                onBack = { navController.popBackStack() },
                playerViewModel = playerViewModel,
            )
        }
        composable(
            route = Routes.LIST,
            arguments = listOf(
                navArgument("source") { type = NavType.StringType },
                navArgument("title") { type = NavType.StringType; defaultValue = "" },
            )
        ) {
            ListScreen(
                onItemClick = onItemClick,
                onDonateClick = onDonate,
                onBack = { navController.popBackStack() },
                playerViewModel = playerViewModel,
                onSpeakerClick = { navController.navigate(Routes.browseForSpeaker(it)) },
                onYearClick = { year ->
                    navController.navigate(Routes.list(ContentSource.Browse("/browse?y=$year"), "Talks from $year"))
                },
            )
        }
        composable(
            route = Routes.MENU,
            arguments = listOf(
                navArgument("path") { type = NavType.StringType },
                navArgument("title") { type = NavType.StringType; defaultValue = "" },
            )
        ) { backStackEntry ->
            val path = (backStackEntry.arguments?.getString("path") ?: "").split('|').filter { it.isNotBlank() }
            MenuListScreen(
                onNodeClick = { node -> onMenuNodeClick(path, node) },
                onBack = { navController.popBackStack() },
            )
        }
        composable(Routes.PLAYER) {
            PlayerScreen(
                onBack = { navController.popBackStack() },
                onTranscriptClick = { url, cat -> navController.navigate(Routes.transcript(url, cat)) },
                onDonateClick = onDonate,
                onPlayingFromClick = { route ->
                    // Back to where playback started (the tab), closing the player.
                    if (!navController.popBackStack(route, inclusive = false)) navController.navigate(route)
                },
                onNavigateToDetail = { catNum ->
                    navController.navigate(Routes.detail(catNum))
                },
                onSpeakerClick = { speakerName ->
                    navController.navigate(Routes.browseForSpeaker(speakerName))
                },
                onSeriesClick = { seriesHref -> navController.navigate(Routes.seriesFromHref(seriesHref)) },
                playerViewModel = playerViewModel,
            )
        }
        composable(
            route = Routes.BROWSE_SPEAKER,
            arguments = listOf(navArgument("speakerName") { type = NavType.StringType })
        ) {
            BrowseScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
                alwaysPopOnBack = true,
            )
        }
        composable(
            route = Routes.BROWSE_SERIES,
            arguments = listOf(navArgument("seriesName") { type = NavType.StringType })
        ) {
            BrowseScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
                alwaysPopOnBack = true,
            )
        }
        composable(
            route = Routes.TRANSCRIPT,
            arguments = listOf(
                navArgument("transcriptUrl") { type = NavType.StringType },
                navArgument("catNum") { type = NavType.StringType; defaultValue = "" },
                navArgument("textId") { type = NavType.StringType; defaultValue = "" },
                navArgument("q") { type = NavType.StringType; defaultValue = "" },
            )
        ) {
            TranscriptScreen(
                onBack = { navController.popBackStack() },
                onSpeakerClick = { navController.navigate(Routes.browseForSpeaker(it)) },
                onOpenUrl = openUrl,
                playerViewModel = playerViewModel,
            )
        }
        // Sangharakshita by year — reuses BrowseScreen with pre-selected category
        composable(Routes.SANGHARAKSHITA_BY_YEAR) {
            BrowseScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
                initialSangharakshitaByYear = true,
            )
        }
        // Sangharakshita series list (legacy hardcoded list; Home now uses the website list with images)
        composable(Routes.SANGHARAKSHITA_SERIES) {
            BrowseScreen(
                onTalkClick = { navController.navigate(Routes.detail(it)) },
                onBack = { navController.popBackStack() },
                initialSangharakshitaSeries = true,
            )
        }
    }
}
