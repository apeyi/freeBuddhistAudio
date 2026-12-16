package com.dharmachakra.fba_android.domain.model

import com.dharmachakra.fba_android.domain.TranscriptText

/** A transcript search result: the text, who it is by, and the passage around the first match. */
data class TranscriptHit(
    /** The text's id for the reader ("087", "SEM087", "FBA102"). */
    val id: String,
    val title: String,
    val speaker: String,
    val imageUrl: String,
    /** "Talk transcript", "Seminar transcript" or "Text". */
    val kindLabel: String,
    val excerpt: TranscriptText.Paragraph,
)

/** A transcript or other text, ready for the reader. */
data class TranscriptDoc(
    val id: String,
    val title: String,
    val speaker: String,
    val speakerImageUrl: String,
    val kindLabel: String,
    val paragraphs: List<TranscriptText.Paragraph>,
    val pdfUrl: String,
    val webUrl: String,
    /** The talk this was made from; "" when there is no audio (seminars, papers). */
    val talkCatNum: String,
    /** ISO code of the text's language when FBA says, else "". */
    val language: String,
)
