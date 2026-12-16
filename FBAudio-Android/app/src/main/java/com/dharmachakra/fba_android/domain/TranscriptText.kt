package com.dharmachakra.fba_android.domain

/**
 * Pure text handling for the transcript reader: turns the API's transcript HTML (paragraphs,
 * bold, and `<mark>` around search matches) into paragraphs with spans, finds the nth match for
 * the find bar, and splits paragraphs into sentences for Read aloud.
 */
object TranscriptText {
    /** A range of a paragraph's text; [end] is exclusive. */
    data class Span(val start: Int, val end: Int)

    data class Paragraph(
        val text: String,
        /** Search matches. */
        val marks: List<Span> = emptyList(),
        val bold: List<Span> = emptyList(),
    ) {
        /** A paragraph that is bold from end to end is a heading (shown as a small grey label). */
        val isHeading: Boolean
            get() = text.isNotEmpty() && bold.isNotEmpty() &&
                text.indices.all { i -> text[i].isWhitespace() || bold.any { i >= it.start && i < it.end } }
    }

    private val TAG = Regex("<(/?)([a-zA-Z][a-zA-Z0-9]*)[^>]*>")
    private val BLOCKS = setOf("p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "blockquote", "tr", "table", "hr")
    private val BOLD = setOf("b", "strong", "h1", "h2", "h3", "h4", "h5", "h6")
    private val SPACE = Regex("\\s+")

    /** Transcript HTML → paragraphs. Unknown tags are dropped and their text kept. */
    fun parse(html: String): List<Paragraph> {
        val out = ArrayList<Paragraph>()
        val text = StringBuilder()
        val marks = ArrayList<Span>()
        val bold = ArrayList<Span>()
        var markAt = -1
        var boldAt = -1
        var boldDepth = 0

        fun flush() {
            // A span still open at the break ends here and carries on in the next paragraph.
            var end = text.length
            while (end > 0 && text[end - 1].isWhitespace()) end--
            fun close(spans: MutableList<Span>, openAt: Int) { if (openAt in 0 until end) spans.add(Span(openAt, end)) }
            close(marks, markAt)
            close(bold, boldAt)
            if (end > 0) {
                fun clamp(spans: List<Span>) = spans.mapNotNull { s -> Span(s.start, minOf(s.end, end)).takeIf { it.end > it.start } }
                out.add(Paragraph(text.substring(0, end), clamp(marks), clamp(bold)))
            }
            text.setLength(0)
            marks.clear()
            bold.clear()
            if (markAt >= 0) markAt = 0
            if (boldAt >= 0) boldAt = 0
        }

        fun append(raw: String) {
            if (raw.isEmpty()) return
            var chunk = SPACE.replace(decodeEntities(raw), " ")
            if (text.isEmpty() || text.last().isWhitespace()) chunk = chunk.trimStart()
            text.append(chunk)
        }

        var pos = 0
        for (m in TAG.findAll(html)) {
            append(html.substring(pos, m.range.first))
            pos = m.range.last + 1
            val closing = m.groupValues[1] == "/"
            val name = m.groupValues[2].lowercase()
            if (name == "br") {
                if (text.isNotEmpty() && text.last() != '\n') text.append('\n')
                continue
            }
            if (name in BLOCKS) flush()
            if (name == "mark") {
                if (!closing) markAt = text.length
                else if (markAt >= 0) { if (text.length > markAt) marks.add(Span(markAt, text.length)); markAt = -1 }
            }
            if (name in BOLD) {
                if (!closing) { if (boldDepth == 0) boldAt = text.length; boldDepth++ }
                else if (boldDepth > 0) {
                    boldDepth--
                    if (boldDepth == 0) { if (boldAt >= 0 && text.length > boldAt) bold.add(Span(boldAt, text.length)); boldAt = -1 }
                }
            }
        }
        append(html.substring(pos))
        flush()
        return out
    }

    /** A plain-text transcript (a downloaded copy): blank lines separate paragraphs. */
    fun parsePlain(text: String): List<Paragraph> =
        text.split(Regex("\\n\\s*\\n")).map { SPACE.replace(it, " ").trim() }.filter { it.isNotEmpty() }.map { Paragraph(it) }

    /** A search result's excerpt (`excerptHtml`): one line of text with its matches. */
    fun excerpt(html: String?): Paragraph {
        if (html.isNullOrBlank()) return Paragraph("")
        val paragraphs = parse(html)
        if (paragraphs.size <= 1) return paragraphs.firstOrNull() ?: Paragraph("")
        // Rare: an excerpt with a break in it. Join, shifting the later spans along.
        val text = StringBuilder()
        val marks = ArrayList<Span>()
        for (p in paragraphs) {
            if (text.isNotEmpty()) text.append(' ')
            val shift = text.length
            marks += p.marks.map { Span(it.start + shift, it.end + shift) }
            text.append(p.text)
        }
        return Paragraph(text.toString(), marks)
    }

    fun matchCount(paragraphs: List<Paragraph>): Int = paragraphs.sumOf { it.marks.size }

    /** Where the [n]th match (from 0) is: paragraph index and the match's index within it. */
    fun locate(paragraphs: List<Paragraph>, n: Int): Pair<Int, Int>? {
        if (n < 0) return null
        var left = n
        paragraphs.forEachIndexed { index, p ->
            if (left < p.marks.size) return index to left
            left -= p.marks.size
        }
        return null
    }

    /** The find bar's "2 of 6"; "" when there are no matches. */
    fun matchLabel(current: Int, total: Int): String = if (total <= 0) "" else "${current.coerceIn(0, total - 1) + 1} of $total"

    /** Step to the next or previous match, wrapping round at either end. */
    fun step(current: Int, total: Int, forward: Boolean): Int =
        if (total <= 0) 0 else Math.floorMod(current + (if (forward) 1 else -1), total)

    private val SENTENCE_END = Regex("[.!?…][\"'”’)\\]]*\\s+(?=[\"'“‘(\\[]?[A-Z0-9])")

    /** Sentences of a paragraph, for Read aloud, covering the whole text in order. */
    fun sentences(text: String): List<Span> {
        if (text.isBlank()) return emptyList()
        val out = ArrayList<Span>()
        var start = 0
        for (m in SENTENCE_END.findAll(text)) {
            val end = m.range.last + 1
            if (text.substring(start, end).isNotBlank()) out.add(Span(start, end))
            start = end
        }
        if (start < text.length && text.substring(start).isNotBlank()) out.add(Span(start, text.length))
        return out
    }

    /** One thing for the voice to say: a sentence (or part of a very long one) of a paragraph. */
    data class Utterance(val paragraph: Int, val span: Span)

    /**
     * The whole text as utterances in reading order, starting at paragraph [from]. Sentences
     * longer than [maxLength] (speech engines have a limit) are cut at a space.
     */
    fun speechQueue(paragraphs: List<Paragraph>, from: Int = 0, maxLength: Int = 3000): List<Utterance> {
        val out = ArrayList<Utterance>()
        paragraphs.forEachIndexed { index, p ->
            if (index < from) return@forEachIndexed
            for (s in sentences(p.text)) {
                var start = s.start
                while (s.end - start > maxLength) {
                    val cut = p.text.lastIndexOf(' ', start + maxLength).takeIf { it > start } ?: (start + maxLength)
                    out.add(Utterance(index, Span(start, cut)))
                    start = cut
                }
                if (start < s.end) out.add(Utterance(index, Span(start, s.end)))
            }
        }
        return out
    }

    /** Reader text sizes (sp), smallest first; [DEFAULT_SIZE] is the design's size. */
    val TEXT_SIZES = listOf(15, 17, 20, 23)
    val TEXT_SIZE_LABELS = listOf("Small", "Medium", "Large", "Extra large")
    const val DEFAULT_SIZE = 1

    /**
     * What a text is, from its id as transcript search returns it: "087" is a talk's transcript,
     * "SEM087" a seminar's, anything else ("FBA102") another text.
     */
    fun kindLabelForId(id: String): String = when {
        id.isNotEmpty() && id.all { it.isDigit() } -> "Talk transcript"
        id.startsWith("SEM", ignoreCase = true) -> "Seminar transcript"
        else -> "Text"
    }

    /** The same labels from the API's `Transcript.kind`. */
    fun kindLabel(kind: String): String = when (kind.lowercase()) {
        "talk" -> "Talk transcript"
        "seminar" -> "Seminar transcript"
        else -> "Text"
    }

    private val ENTITY = Regex("&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,10});")
    private val NAMED = mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to " ",
        "rsquo" to "’", "lsquo" to "‘", "rdquo" to "”", "ldquo" to "“", "mdash" to "—", "ndash" to "–",
        "hellip" to "…", "eacute" to "é", "egrave" to "è", "agrave" to "à", "aacute" to "á", "uuml" to "ü",
        "ouml" to "ö", "auml" to "ä", "ntilde" to "ñ", "ccedil" to "ç", "pound" to "£", "copy" to "©", "deg" to "°",
    )

    fun decodeEntities(text: String): String {
        if (!text.contains('&')) return text
        return ENTITY.replace(text) { m ->
            val body = m.groupValues[1]
            when {
                body.startsWith("#x") || body.startsWith("#X") -> body.substring(2).toIntOrNull(16)?.let(::codePoint)
                body.startsWith("#") -> body.substring(1).toIntOrNull()?.let(::codePoint)
                else -> NAMED[body]
            } ?: m.value
        }
    }

    private fun codePoint(cp: Int): String? =
        if (cp in 1..0x10FFFF && cp !in 0xD800..0xDFFF) String(Character.toChars(cp)) else null
}
