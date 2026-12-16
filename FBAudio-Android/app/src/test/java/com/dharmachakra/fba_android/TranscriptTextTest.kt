package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.domain.TranscriptText
import com.dharmachakra.fba_android.domain.TranscriptText.Span
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TranscriptTextTest {

    @Test
    fun `paragraphs, matches and headings come out of the transcript html`() {
        val html = "<b>ASPECTS OF THE HIGHER EVOLUTION</b></p>\n<p><b>Lecture 87: Meditation Versus <mark>Psychotherapy</mark></b> Friends, the nature of " +
            "<mark>psychotherapy</mark>, and more.</p>\n<p>Second   paragraph\n here.</p>"
        val p = TranscriptText.parse(html)
        assertEquals(3, p.size)
        assertEquals("ASPECTS OF THE HIGHER EVOLUTION", p[0].text)
        assertTrue(p[0].isHeading)
        assertEquals("Lecture 87: Meditation Versus Psychotherapy Friends, the nature of psychotherapy, and more.", p[1].text)
        assertFalse(p[1].isHeading)
        assertEquals(listOf("Psychotherapy", "psychotherapy"), p[1].marks.map { p[1].text.substring(it.start, it.end) })
        assertEquals("Lecture 87: Meditation Versus Psychotherapy", p[1].bold.single().let { p[1].text.substring(it.start, it.end) })
        assertEquals("Second paragraph here.", p[2].text)
        assertEquals(2, TranscriptText.matchCount(p))
    }

    @Test
    fun `entities are decoded, unknown tags dropped and empty paragraphs skipped`() {
        val p = TranscriptText.parse("<p>Tom &amp; Jerry&#8217;s <i>caf&eacute;</i> &lt;here&gt; &#x41; &unknown;</p><p> </p><div><span>Last</span><br>line</div>")
        assertEquals(listOf("Tom & Jerry’s café <here> A &unknown;", "Last\nline"), p.map { it.text })
    }

    @Test
    fun `a match that runs across a paragraph break is kept in both`() {
        val p = TranscriptText.parse("<p>one <mark>two</p><p>three</mark> four</p>")
        assertEquals(listOf("one two", "three four"), p.map { it.text })
        assertEquals(listOf(Span(4, 7)), p[0].marks)
        assertEquals(listOf(Span(0, 5)), p[1].marks)
    }

    @Test
    fun `a paragraph made only of bold pieces is a heading`() {
        val p = TranscriptText.parse("<p><b>Paper for the Conference,</b> <strong>March 1999</strong></p><p><b>Note:</b> not a heading</p><p>plain</p>")
        assertEquals(listOf(true, false, false), p.map { it.isHeading })
    }

    @Test
    fun `plain text transcripts split on blank lines`() {
        assertEquals(listOf("First line continues.", "Second."), TranscriptText.parsePlain("First line\ncontinues.\n\n\nSecond.\n").map { it.text })
    }

    @Test
    fun `search excerpts keep their matches`() {
        val e = TranscriptText.excerpt("…our subject is Zen and <mark>psychotherapy</mark>. And here&#39;s more…")
        assertEquals("…our subject is Zen and psychotherapy. And here's more…", e.text)
        assertEquals("psychotherapy", e.marks.single().let { e.text.substring(it.start, it.end) })
        assertEquals("", TranscriptText.excerpt(null).text)
    }

    @Test
    fun `the find bar steps through matches and wraps`() {
        val p = TranscriptText.parse("<p><mark>a</mark> x <mark>a</mark></p><p>none</p><p>y <mark>a</mark></p>")
        assertEquals(0 to 0, TranscriptText.locate(p, 0))
        assertEquals(0 to 1, TranscriptText.locate(p, 1))
        assertEquals(2 to 0, TranscriptText.locate(p, 2))
        assertNull(TranscriptText.locate(p, 3))
        assertNull(TranscriptText.locate(p, -1))
        assertEquals("2 of 6", TranscriptText.matchLabel(1, 6))
        assertEquals("", TranscriptText.matchLabel(0, 0))
        assertEquals(0, TranscriptText.step(2, 3, forward = true))
        assertEquals(2, TranscriptText.step(0, 3, forward = false))
        assertEquals(1, TranscriptText.step(0, 3, forward = true))
        assertEquals(0, TranscriptText.step(0, 0, forward = true))
    }

    @Test
    fun `sentences for Read aloud cover the paragraph`() {
        val text = "The FWBO is large. To be more precise, it is one of three! \"Is it?\" Yes. It is, e.g. this stays together"
        val s = TranscriptText.sentences(text).map { text.substring(it.start, it.end).trim() }
        assertEquals(listOf("The FWBO is large.", "To be more precise, it is one of three!", "\"Is it?\"", "Yes.", "It is, e.g. this stays together"), s)
        assertEquals(emptyList<Span>(), TranscriptText.sentences("  "))
        assertEquals(listOf(Span(0, 9)), TranscriptText.sentences("No ending"))
    }

    @Test
    fun `what a text is called`() {
        assertEquals("Talk transcript", TranscriptText.kindLabelForId("087"))
        assertEquals("Seminar transcript", TranscriptText.kindLabelForId("SEM087"))
        assertEquals("Text", TranscriptText.kindLabelForId("FBA102"))
        assertEquals("Text", TranscriptText.kindLabelForId(""))
        assertEquals("Talk transcript", TranscriptText.kindLabel("talk"))
        assertEquals("Seminar transcript", TranscriptText.kindLabel("seminar"))
        assertEquals("Text", TranscriptText.kindLabel("other"))
    }

    @Test
    fun `the reading queue runs through the paragraphs in order`() {
        val p = TranscriptText.parse("<p><b>Heading</b></p><p>One. Two.</p><p>Three.</p>")
        val q = TranscriptText.speechQueue(p)
        assertEquals(listOf(0, 1, 1, 2), q.map { it.paragraph })
        assertEquals(listOf("Heading", "One. ", "Two.", "Three."), q.map { p[it.paragraph].text.substring(it.span.start, it.span.end) })
        assertEquals(listOf(2), TranscriptText.speechQueue(p, from = 2).map { it.paragraph })
        assertEquals(emptyList<TranscriptText.Utterance>(), TranscriptText.speechQueue(p, from = 3))
    }

    @Test
    fun `a sentence too long for the voice is cut at spaces`() {
        val text = (1..40).joinToString(" ") { "word$it" }
        val q = TranscriptText.speechQueue(listOf(TranscriptText.Paragraph(text)), maxLength = 50)
        assertTrue(q.size > 1)
        assertTrue(q.all { it.span.end - it.span.start <= 50 })
        assertEquals(text, q.joinToString("") { text.substring(it.span.start, it.span.end) })
    }

    /** A text converted from a printed page: no paragraph tags, a `<br>` after every printed line. */
    private fun printedPage(): String {
        val full = "Friends of the Western Buddhist Order and the English Sangha, we English Buddhists"
        val lines = ArrayList<String>()
        lines.add("<b>The</b> <b>FWBO</b> <b>and</b> <b>Buddhism</b>")
        repeat(4) { paragraph ->
            repeat(8) { lines.add("$full ${paragraph + 1}") }
            lines.add("are so deeply enmeshed in the attitudes and ideas of the long journey of self-")
            lines.add("discovery, and that is something which, on the evidence provided here, <mark>matters")
            lines.add("greatly</mark> to all of us here.")
        }
        return lines.joinToString(" <br/>\n")
    }

    @Test
    fun `a text with a break after every printed line is joined back into paragraphs`() {
        val paragraphs = TranscriptText.parse(printedPage())
        assertEquals(5, paragraphs.size)
        assertEquals("The FWBO and Buddhism", paragraphs[0].text)
        assertTrue(paragraphs[0].isHeading)
        assertTrue(paragraphs.none { it.text.contains('\n') })
        val first = paragraphs[1]
        assertTrue(first.text.startsWith("Friends of the Western Buddhist Order"))
        assertTrue(first.text.endsWith("journey of self-discovery, and that is something which, on the evidence provided here, matters greatly to all of us here."))
        // A match that ran over a line end is still one match.
        assertEquals(4, TranscriptText.matchCount(paragraphs))
        assertEquals("matters greatly", first.text.substring(first.marks[0].start, first.marks[0].end))
    }

    @Test
    fun `a few lines with breaks stay as lines`() {
        val verse = TranscriptText.parse("<p>All things are led by mind,<br/>mind is their chief,<br/>mind-made are they.</p>")
        assertEquals(1, verse.size)
        assertEquals("All things are led by mind,\nmind is their chief,\nmind-made are they.", verse[0].text)
    }

    @Test
    fun `a very long paragraph is cut at sentence ends and keeps its matches`() {
        val sentence = "This is one sentence of a talk with a <mark>word</mark> in it. "
        val long = TranscriptText.parse("<p>" + sentence.repeat(200) + "</p>")
        assertTrue(long.size > 1)
        assertTrue(long.all { it.text.length <= TranscriptText.MAX_PARAGRAPH })
        assertTrue(long.all { it.text.startsWith("This is one sentence") && it.text.endsWith("in it.") })
        assertEquals(200, TranscriptText.matchCount(long))
        assertTrue(long.all { p -> p.marks.all { p.text.substring(it.start, it.end) == "word" } })
        assertEquals(sentence.repeat(200).replace("<mark>", "").replace("</mark>", "").trim(), long.joinToString(" ") { it.text })

        // No full stops at all: cut at spaces.
        val list = TranscriptText.parsePlain("word ".repeat(2000))
        assertTrue(list.size > 1)
        assertTrue(list.all { it.text.length <= TranscriptText.MAX_PARAGRAPH && !it.text.startsWith(" ") && !it.text.endsWith(" ") })
        assertEquals(2000, list.sumOf { it.text.split(" ").size })
    }
}
