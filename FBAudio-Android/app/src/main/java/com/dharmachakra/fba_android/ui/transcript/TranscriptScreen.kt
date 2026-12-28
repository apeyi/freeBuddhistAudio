package com.dharmachakra.fba_android.ui.transcript

import androidx.compose.foundation.layout.FlowRow
import com.dharmachakra.fba_android.ui.components.CapTextSize
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dharmachakra.fba_android.domain.TranscriptText
import com.dharmachakra.fba_android.domain.model.TranscriptDoc
import com.dharmachakra.fba_android.ui.components.ErrorMessage
import com.dharmachakra.fba_android.ui.components.LoadingIndicator
import com.dharmachakra.fba_android.ui.player.PlayerViewModel
import com.dharmachakra.fba_android.ui.theme.FbaColors

private val PageMargin = 20.dp

/** Items above the first paragraph in the reader's list (back row, header). */
private const val HEADER_ITEMS = 2

/**
 * Transcript reader (v1.0 design): back, title, speaker link and what the text is, the tools row
 * (Listen, Read aloud, PDF, Text size, Share), then the text. Opened from transcript search it
 * colours every match of the search term, underlines the current one, and shows the find bar
 * ("2 of 6", previous, next, Done). While Read aloud is reading, the sentence being read shows
 * in the page colour.
 */
@Composable
fun TranscriptScreen(
    onBack: () -> Unit,
    onSpeakerClick: (String) -> Unit = {},
    onOpenUrl: (String) -> Unit = {},
    playerViewModel: PlayerViewModel? = null,
    viewModel: TranscriptViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val textSize by viewModel.textSize.collectAsStateWithLifecycle()
    val reading by viewModel.readAloud.state.collectAsStateWithLifecycle()
    val player = playerViewModel?.uiState?.collectAsStateWithLifecycle()?.value
    val context = LocalContext.current
    val listState = rememberLazyListState()
    val layouts = remember { mutableStateMapOf<Int, TextLayoutResult>() }

    val doc = state.doc
    val readingHere = reading?.takeIf { doc != null && it.key == doc.id }

    // Find bar: bring the current match into view, a third of the way down the screen.
    LaunchedEffect(doc?.id, state.currentMatch, state.finding) {
        if (doc == null || !state.finding) return@LaunchedEffect
        val (paragraph, mark) = TranscriptText.locate(doc.paragraphs, state.currentMatch) ?: return@LaunchedEffect
        scrollTo(listState, layouts, paragraph, doc.paragraphs[paragraph].marks[mark].start)
    }
    // Read aloud: follow the sentence being read.
    LaunchedEffect(readingHere?.paragraph, readingHere?.span) {
        val r = readingHere ?: return@LaunchedEffect
        if (r.speaking) scrollTo(listState, layouts, r.paragraph, r.span.start)
    }

    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        when {
            state.isLoading -> Column {
                BackRow(onBack)
                LoadingIndicator()
            }
            doc == null -> Column {
                BackRow(onBack)
                ErrorMessage(message = state.error ?: "This transcript could not be opened.", onRetry = { viewModel.retry() })
            }
            else -> {
                val accent = MaterialTheme.colorScheme.primary
                val isTalkPlaying = doc.talkCatNum.isNotEmpty() && player?.activeCatNum == doc.talkCatNum && player.isPlaying
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(bottom = if (state.finding) 96.dp else 32.dp),
                ) {
                    item(key = "back") { BackRow(onBack) }
                    item(key = "header") {
                        Header(
                            doc = doc,
                            isTalkPlaying = isTalkPlaying,
                            isReading = readingHere?.speaking == true,
                            textSize = textSize,
                            onSpeakerClick = onSpeakerClick,
                            onListen = {
                                if (player?.currentTalk?.catNum == doc.talkCatNum) playerViewModel.togglePlayPause()
                                else playerViewModel?.playTalk(doc.talkCatNum)
                            },
                            canListen = playerViewModel != null && doc.talkCatNum.isNotEmpty(),
                            onReadAloud = {
                                viewModel.toggleReadAloud(from = (listState.firstVisibleItemIndex - HEADER_ITEMS).coerceAtLeast(0))
                            },
                            onPdf = { onOpenUrl(doc.pdfUrl) },
                            onTextSize = viewModel::setTextSize,
                            onShare = {
                                val send = Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_SUBJECT, doc.title)
                                    putExtra(Intent.EXTRA_TEXT, "${doc.title}\n${doc.webUrl}")
                                }
                                context.startActivity(Intent.createChooser(send, null))
                            },
                        )
                    }
                    itemsIndexed(doc.paragraphs, key = { i, _ -> i }) { index, p ->
                        val current = if (state.finding) TranscriptText.locate(doc.paragraphs, state.currentMatch) else null
                        ParagraphText(
                            paragraph = p,
                            sizeSp = TranscriptText.TEXT_SIZES[textSize],
                            accent = accent,
                            showMarks = state.finding,
                            currentMark = current?.takeIf { it.first == index }?.second,
                            reading = readingHere?.takeIf { it.paragraph == index }?.span,
                            onLayout = { layouts[index] = it },
                        )
                    }
                }
                if (state.finding) {
                    FindBar(
                        term = state.query,
                        label = state.matchLabel,
                        onPrevious = viewModel::previousMatch,
                        onNext = viewModel::nextMatch,
                        onDone = viewModel::closeFind,
                        modifier = Modifier.align(Alignment.BottomCenter),
                    )
                }
            }
        }
    }
}

/** Scroll so that character [offset] of paragraph [paragraph] sits about a third of the way down. */
private suspend fun scrollTo(listState: LazyListState, layouts: Map<Int, TextLayoutResult>, paragraph: Int, offset: Int) {
    val item = HEADER_ITEMS + paragraph
    if (listState.layoutInfo.visibleItemsInfo.none { it.index == item }) {
        listState.scrollToItem(item)
        withFrameNanos { }
    }
    val layout = layouts[paragraph] ?: return
    val safe = offset.coerceIn(0, maxOf(layout.layoutInput.text.length - 1, 0))
    val lineTop = layout.getLineTop(layout.getLineForOffset(safe)).toInt()
    val third = listState.layoutInfo.viewportSize.height / 3
    listState.animateScrollToItem(item, lineTop - third)
}

@Composable
private fun BackRow(onBack: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(start = 8.dp, top = 4.dp)) {
        IconButton(onClick = onBack) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = FbaColors.black)
        }
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun Header(
    doc: TranscriptDoc,
    isTalkPlaying: Boolean,
    isReading: Boolean,
    textSize: Int,
    canListen: Boolean,
    onSpeakerClick: (String) -> Unit,
    onListen: () -> Unit,
    onReadAloud: () -> Unit,
    onPdf: () -> Unit,
    onTextSize: (Int) -> Unit,
    onShare: () -> Unit,
) {
    val accent = MaterialTheme.colorScheme.primary
    Column(Modifier.padding(horizontal = PageMargin)) {
        Text(
            doc.title, fontSize = 26.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
            modifier = Modifier.padding(top = 8.dp).semantics { heading() },
        )
        Row(Modifier.padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            if (doc.speaker.isNotBlank()) {
                Text(
                    doc.speaker, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = accent,
                    modifier = Modifier.clickable(role = Role.Button) { onSpeakerClick(doc.speaker) },
                )
                Text(" · ", fontSize = 15.sp, color = FbaColors.meta)
            }
            Text(doc.kindLabel, fontSize = 15.sp, color = FbaColors.meta)
        }
        CapTextSize { FlowRow(Modifier.padding(top = 18.dp), horizontalArrangement = Arrangement.spacedBy(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            // The play option comes first, filled: Listen when there is audio, else Read aloud.
            if (canListen) {
                ReaderTool(if (isTalkPlaying) "Pause" else "Listen", if (isTalkPlaying) Icons.Default.Pause else Icons.Default.PlayArrow,
                    filled = true, onClick = onListen)
            }
            ReaderTool(
                label = if (isReading) "Pause" else "Read aloud",
                icon = if (isReading) Icons.Default.Pause else if (canListen) Icons.Outlined.Description else Icons.Default.PlayArrow,
                filled = !canListen,
                contentDescription = if (isReading) "Pause reading aloud" else "Read aloud",
                onClick = onReadAloud,
            )
            if (doc.pdfUrl.isNotBlank()) ReaderTool("PDF", Icons.Outlined.FileDownload, contentDescription = "Open the PDF", onClick = onPdf)
            Box {
                var open by remember { mutableStateOf(false) }
                ReaderTool("Text size", icon = null, glyph = "Aa", onClick = { open = true })
                DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                    TranscriptText.TEXT_SIZE_LABELS.forEachIndexed { i, label ->
                        DropdownMenuItem(
                            text = { Text(label, fontWeight = if (i == textSize) FontWeight.Bold else FontWeight.Normal,
                                color = if (i == textSize) accent else FbaColors.black) },
                            onClick = { onTextSize(i); open = false },
                        )
                    }
                }
            }
            if (doc.webUrl.isNotBlank()) ReaderTool("Share", Icons.Default.Share, onClick = onShare)
        } }
        HorizontalDivider(Modifier.padding(top = 16.dp, bottom = 12.dp), color = FbaColors.divider)
    }
}

/** A reader tool: a 44 circle in the page tint with the symbol in the page colour (filled for the play option). */
@Composable
private fun ReaderTool(
    label: String,
    icon: ImageVector?,
    glyph: String? = null,
    filled: Boolean = false,
    contentDescription: String = label,
    onClick: () -> Unit,
) {
    val accent = MaterialTheme.colorScheme.primary
    Column(
        Modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick)
            .semantics(mergeDescendants = true) { this.contentDescription = contentDescription },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(if (filled) accent else MaterialTheme.colorScheme.secondaryContainer),
            contentAlignment = Alignment.Center,
        ) {
            if (icon != null) Icon(icon, contentDescription = null, tint = if (filled) FbaColors.white else accent, modifier = Modifier.size(24.dp))
            else if (glyph != null) Text(glyph, fontSize = 16.sp, fontWeight = FontWeight.Medium, color = accent)
        }
        Spacer(Modifier.height(6.dp))
        Text(label, fontSize = 12.sp, color = Color(0xFF3D3D3D), maxLines = 1, softWrap = false)
    }
}

@Composable
private fun ParagraphText(
    paragraph: TranscriptText.Paragraph,
    sizeSp: Int,
    accent: Color,
    showMarks: Boolean,
    currentMark: Int?,
    reading: TranscriptText.Span?,
    onLayout: (TextLayoutResult) -> Unit,
) {
    val text: AnnotatedString = remember(paragraph, accent, showMarks, currentMark, reading) {
        buildAnnotatedString {
            append(paragraph.text)
            val length = paragraph.text.length
            fun style(span: TranscriptText.Span, style: SpanStyle) {
                val start = span.start.coerceIn(0, length)
                val end = span.end.coerceIn(start, length)
                if (end > start) addStyle(style, start, end)
            }
            if (!paragraph.isHeading) paragraph.bold.forEach { style(it, SpanStyle(fontWeight = FontWeight.SemiBold)) }
            if (reading != null) style(reading, SpanStyle(color = accent, fontWeight = FontWeight.Medium))
            if (showMarks) paragraph.marks.forEachIndexed { i, m ->
                style(m, SpanStyle(color = accent, fontWeight = FontWeight.Medium,
                    textDecoration = if (i == currentMark) TextDecoration.Underline else null))
            }
        }
    }
    if (paragraph.isHeading) {
        // Headings in the text (series name, lecture number) are small grey capitals.
        Text(
            AnnotatedString(text.text.uppercase(), text.spanStyles),
            fontSize = 12.sp, lineHeight = 16.sp, letterSpacing = 0.6.sp, fontWeight = FontWeight.Medium, color = FbaColors.meta,
            onTextLayout = onLayout,
            modifier = Modifier.padding(horizontal = PageMargin).padding(top = 4.dp, bottom = 10.dp).semantics { heading() },
        )
    } else {
        Text(
            text, fontSize = sizeSp.sp, lineHeight = (sizeSp * 1.6f).sp, color = FbaColors.black,
            onTextLayout = onLayout,
            modifier = Modifier.padding(horizontal = PageMargin).padding(bottom = 14.dp),
        )
    }
}

/** The find bar: the term and "2 of 6" in a grey pill, previous, next, Done. */
@Composable
private fun FindBar(
    term: String,
    label: String,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
    onDone: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val accent = MaterialTheme.colorScheme.primary
    Surface(
        modifier = modifier.padding(horizontal = 16.dp, vertical = 14.dp).fillMaxWidth(),
        shape = RoundedCornerShape(28.dp), color = FbaColors.white, shadowElevation = 6.dp,
    ) {
        Row(Modifier.padding(start = 12.dp, end = 6.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier.weight(1f).height(36.dp).clip(RoundedCornerShape(18.dp)).background(FbaColors.circle).padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Default.Search, contentDescription = null, tint = FbaColors.grey700, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(term, fontSize = 15.sp, color = FbaColors.black, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Text(label, fontSize = 13.sp, color = FbaColors.meta, maxLines = 1, modifier = Modifier.padding(start = 8.dp))
            }
            IconButton(onClick = onPrevious) { Icon(Icons.Default.KeyboardArrowUp, contentDescription = "Previous match", tint = accent) }
            IconButton(onClick = onNext) { Icon(Icons.Default.KeyboardArrowDown, contentDescription = "Next match", tint = accent) }
            Text(
                "Done", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = accent,
                modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = onDone).padding(horizontal = 10.dp, vertical = 10.dp),
            )
        }
    }
}
