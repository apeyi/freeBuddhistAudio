import XCTest
@testable import FBAudio

/// The transcript reader's text handling: paragraphs and matches from the API's HTML, the find
/// bar's stepping, and sentences for Read aloud. Parity with Android TranscriptTextTest.
final class TranscriptTextTests: XCTestCase {
    private typealias Span = TranscriptText.Span

    func testParagraphsMatchesAndHeadingsComeOutOfTheTranscriptHtml() {
        let html = "<b>ASPECTS OF THE HIGHER EVOLUTION</b></p>\n<p><b>Lecture 87: Meditation Versus <mark>Psychotherapy</mark></b> Friends, the nature of " +
            "<mark>psychotherapy</mark>, and more.</p>\n<p>Second   paragraph\n here.</p>"
        let p = TranscriptText.parse(html)
        XCTAssertEqual(p.count, 3)
        guard p.count == 3 else { return }
        XCTAssertEqual(p[0].text, "ASPECTS OF THE HIGHER EVOLUTION")
        XCTAssertTrue(p[0].isHeading)
        XCTAssertEqual(p[1].text, "Lecture 87: Meditation Versus Psychotherapy Friends, the nature of psychotherapy, and more.")
        XCTAssertFalse(p[1].isHeading)
        XCTAssertEqual(p[1].marks.map { p[1].substring($0) }, ["Psychotherapy", "psychotherapy"])
        XCTAssertEqual(p[1].bold.map { p[1].substring($0) }, ["Lecture 87: Meditation Versus Psychotherapy"])
        XCTAssertEqual(p[2].text, "Second paragraph here.")
        XCTAssertEqual(TranscriptText.matchCount(p), 2)
    }

    func testEntitiesAreDecodedUnknownTagsDroppedAndEmptyParagraphsSkipped() {
        let p = TranscriptText.parse("<p>Tom &amp; Jerry&#8217;s <i>caf&eacute;</i> &lt;here&gt; &#x41; &unknown;</p><p> </p><div><span>Last</span><br>line</div>")
        XCTAssertEqual(p.map(\.text), ["Tom & Jerry’s café <here> A &unknown;", "Last\nline"])
    }

    func testAMatchThatRunsAcrossAParagraphBreakIsKeptInBoth() {
        let p = TranscriptText.parse("<p>one <mark>two</p><p>three</mark> four</p>")
        XCTAssertEqual(p.map(\.text), ["one two", "three four"])
        guard p.count == 2 else { return }
        XCTAssertEqual(p[0].marks, [Span(start: 4, end: 7)])
        XCTAssertEqual(p[1].marks, [Span(start: 0, end: 5)])
    }

    func testAParagraphMadeOnlyOfBoldPiecesIsAHeading() {
        let p = TranscriptText.parse("<p><b>Paper for the Conference,</b> <strong>March 1999</strong></p><p><b>Note:</b> not a heading</p><p>plain</p>")
        XCTAssertEqual(p.map(\.isHeading), [true, false, false])
    }

    func testPlainTextTranscriptsSplitOnBlankLines() {
        XCTAssertEqual(TranscriptText.parsePlain("First line\ncontinues.\n\n\nSecond.\n").map(\.text),
                       ["First line continues.", "Second."])
    }

    func testSearchExcerptsKeepTheirMatches() {
        let e = TranscriptText.excerpt("…our subject is Zen and <mark>psychotherapy</mark>. And here&#39;s more…")
        XCTAssertEqual(e.text, "…our subject is Zen and psychotherapy. And here's more…")
        XCTAssertEqual(e.marks.map { e.substring($0) }, ["psychotherapy"])
        XCTAssertEqual(TranscriptText.excerpt(nil).text, "")
    }

    func testAnExcerptWithABreakIsJoinedAndItsMatchesShifted() {
        let e = TranscriptText.excerpt("<p>one <mark>two</mark></p><p><mark>three</mark> four</p>")
        XCTAssertEqual(e.text, "one two three four")
        XCTAssertEqual(e.marks.map { e.substring($0) }, ["two", "three"])
    }

    func testTheFindBarStepsThroughMatchesAndWraps() {
        let p = TranscriptText.parse("<p><mark>a</mark> x <mark>a</mark></p><p>none</p><p>y <mark>a</mark></p>")
        XCTAssertEqual(TranscriptText.locate(p, 0)?.paragraph, 0)
        XCTAssertEqual(TranscriptText.locate(p, 0)?.mark, 0)
        XCTAssertEqual(TranscriptText.locate(p, 1)?.paragraph, 0)
        XCTAssertEqual(TranscriptText.locate(p, 1)?.mark, 1)
        XCTAssertEqual(TranscriptText.locate(p, 2)?.paragraph, 2)
        XCTAssertEqual(TranscriptText.locate(p, 2)?.mark, 0)
        XCTAssertNil(TranscriptText.locate(p, 3))
        XCTAssertNil(TranscriptText.locate(p, -1))
        XCTAssertEqual(TranscriptText.matchLabel(1, 6), "2 of 6")
        XCTAssertEqual(TranscriptText.matchLabel(0, 0), "")
        XCTAssertEqual(TranscriptText.step(2, 3, forward: true), 0)
        XCTAssertEqual(TranscriptText.step(0, 3, forward: false), 2)
        XCTAssertEqual(TranscriptText.step(0, 3, forward: true), 1)
        XCTAssertEqual(TranscriptText.step(0, 0, forward: true), 0)
    }

    func testSentencesForReadAloudCoverTheParagraph() {
        let text = "The FWBO is large. To be more precise, it is one of three! \"Is it?\" Yes. It is, e.g. this stays together"
        let paragraph = TranscriptText.Paragraph(text: text)
        let s = TranscriptText.sentences(text).map { paragraph.substring($0).trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(s, ["The FWBO is large.", "To be more precise, it is one of three!", "\"Is it?\"", "Yes.", "It is, e.g. this stays together"])
        XCTAssertEqual(TranscriptText.sentences("  "), [])
        XCTAssertEqual(TranscriptText.sentences("No ending"), [Span(start: 0, end: 9)])
    }

    func testWhatATextIsCalled() {
        XCTAssertEqual(TranscriptText.kindLabelForId("087"), "Talk transcript")
        XCTAssertEqual(TranscriptText.kindLabelForId("SEM087"), "Seminar transcript")
        XCTAssertEqual(TranscriptText.kindLabelForId("FBA102"), "Text")
        XCTAssertEqual(TranscriptText.kindLabelForId(""), "Text")
        XCTAssertEqual(TranscriptText.kindLabel("talk"), "Talk transcript")
        XCTAssertEqual(TranscriptText.kindLabel("seminar"), "Seminar transcript")
        XCTAssertEqual(TranscriptText.kindLabel("other"), "Text")
    }

    func testTheReadingQueueRunsThroughTheParagraphsInOrder() {
        let p = TranscriptText.parse("<p><b>Heading</b></p><p>One. Two.</p><p>Three.</p>")
        let q = TranscriptText.speechQueue(p)
        XCTAssertEqual(q.map(\.paragraph), [0, 1, 1, 2])
        XCTAssertEqual(q.map { p[$0.paragraph].substring($0.span) }, ["Heading", "One. ", "Two.", "Three."])
        XCTAssertEqual(TranscriptText.speechQueue(p, from: 2).map(\.paragraph), [2])
        XCTAssertEqual(TranscriptText.speechQueue(p, from: 3), [])
    }

    func testASentenceTooLongForTheVoiceIsCutAtSpaces() {
        let text = (1...40).map { "word\($0)" }.joined(separator: " ")
        let paragraph = TranscriptText.Paragraph(text: text)
        let q = TranscriptText.speechQueue([paragraph], maxLength: 50)
        XCTAssertTrue(q.count > 1)
        XCTAssertTrue(q.allSatisfy { $0.span.end - $0.span.start <= 50 })
        XCTAssertEqual(q.map { paragraph.substring($0.span) }.joined(), text)
    }

    func testTheTextSizesHaveALabelEachAndTheDefaultIsMedium() {
        XCTAssertEqual(TranscriptText.textSizes, [15, 17, 20, 23])
        XCTAssertEqual(TranscriptText.textSizeLabels, ["Small", "Medium", "Large", "Extra large"])
        XCTAssertEqual(TranscriptText.textSizeLabels[TranscriptText.defaultSize], "Medium")
    }

    /// Offsets count UTF-16 units, as on Android, so a span after an emoji still cuts the right text.
    func testSpansCountUtf16Units() {
        let p = TranscriptText.parse("<p>🙏 thanks <mark>friends</mark></p>")
        XCTAssertEqual(p.first?.marks, [Span(start: 10, end: 17)])
        XCTAssertEqual(p.first?.substring(Span(start: 10, end: 17)), "friends")
    }

    // MARK: - Styled runs (iOS only)

    func testAParagraphIsCutWhereItsStylingChanges() {
        let p = TranscriptText.parse("<p><b>Note:</b> the <mark>first</mark> and the <mark>second</mark> one.</p>")[0]
        let runs = TranscriptText.runs(p, showMarks: true, reading: nil)
        XCTAssertEqual(runs.map(\.text), ["Note:", " the ", "first", " and the ", "second", " one."])
        XCTAssertEqual(runs.map(\.bold), [true, false, false, false, false, false])
        XCTAssertEqual(runs.map(\.mark), [nil, nil, 0, nil, 1, nil])
        XCTAssertEqual(runs.map(\.text).joined(), p.text)
    }

    func testWithTheFindBarClosedTheMatchesAreNotStyled() {
        let p = TranscriptText.parse("<p>the <mark>first</mark> one.</p>")[0]
        XCTAssertEqual(TranscriptText.runs(p, showMarks: false, reading: nil), [TranscriptText.Run(text: "the first one.")])
    }

    func testTheSentenceBeingReadIsItsOwnRunAndOutOfRangeSpansAreClamped() {
        let p = TranscriptText.Paragraph(text: "One. Two.", marks: [Span(start: 5, end: 40)])
        let runs = TranscriptText.runs(p, showMarks: true, reading: Span(start: 0, end: 5))
        XCTAssertEqual(runs, [TranscriptText.Run(text: "One. ", reading: true), TranscriptText.Run(text: "Two.", mark: 0)])
        XCTAssertEqual(TranscriptText.runs(TranscriptText.Paragraph(text: ""), showMarks: true, reading: nil), [])
    }

    func testScrollingHoldsAShortParagraphAThirdDownAndALongOneAtTheMatch() {
        XCTAssertEqual(TranscriptText.scrollFraction(offset: 90, length: 100), 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(TranscriptText.scrollFraction(offset: 750, length: 1000), 0.75, accuracy: 0.001)
        XCTAssertEqual(TranscriptText.scrollFraction(offset: 5000, length: 1000), 1, accuracy: 0.001)
        XCTAssertEqual(TranscriptText.scrollFraction(offset: -5, length: 1000), 0, accuracy: 0.001)
        XCTAssertEqual(TranscriptText.scrollFraction(offset: 0, length: 0), 1.0 / 3.0, accuracy: 0.001)
    }

    /// A text converted from a printed page: no paragraph tags, a `<br>` after every printed line.
    private func printedPage() -> String {
        let full = "Friends of the Western Buddhist Order and the English Sangha, we English Buddhists"
        var lines = ["<b>The</b> <b>FWBO</b> <b>and</b> <b>Buddhism</b>"]
        for paragraph in 1...4 {
            for _ in 0..<8 { lines.append("\(full) \(paragraph)") }
            lines.append("are so deeply enmeshed in the attitudes and ideas of the long journey of self-")
            lines.append("discovery, and that is something which, on the evidence provided here, <mark>matters")
            lines.append("greatly</mark> to all of us here.")
        }
        return lines.joined(separator: " <br/>\n")
    }

    func testATextWithABreakAfterEveryPrintedLineIsJoinedBackIntoParagraphs() {
        let paragraphs = TranscriptText.parse(printedPage())
        XCTAssertEqual(paragraphs.count, 5)
        guard paragraphs.count == 5 else { return }
        XCTAssertEqual(paragraphs[0].text, "The FWBO and Buddhism")
        XCTAssertTrue(paragraphs[0].isHeading)
        XCTAssertFalse(paragraphs.contains { $0.text.contains("\n") })
        let first = paragraphs[1]
        XCTAssertTrue(first.text.hasPrefix("Friends of the Western Buddhist Order"))
        XCTAssertTrue(first.text.hasSuffix("journey of self-discovery, and that is something which, on the evidence provided here, matters greatly to all of us here."))
        // A match that ran over a line end is still one match.
        XCTAssertEqual(TranscriptText.matchCount(paragraphs), 4)
        XCTAssertEqual(first.marks.map { first.substring($0) }, ["matters greatly"])
    }

    func testAFewLinesWithBreaksStayAsLines() {
        let verse = TranscriptText.parse("<p>All things are led by mind,<br/>mind is their chief,<br/>mind-made are they.</p>")
        XCTAssertEqual(verse.map(\.text), ["All things are led by mind,\nmind is their chief,\nmind-made are they."])
    }

    func testAVeryLongParagraphIsCutAtSentenceEndsAndKeepsItsMatches() {
        let sentence = "This is one sentence of a talk with a <mark>word</mark> in it. "
        let whole = String(repeating: sentence, count: 200)
        let long = TranscriptText.parse("<p>" + whole + "</p>")
        XCTAssertGreaterThan(long.count, 1)
        XCTAssertTrue(long.allSatisfy { ($0.text as NSString).length <= TranscriptText.maxParagraph })
        XCTAssertTrue(long.allSatisfy { $0.text.hasPrefix("This is one sentence") && $0.text.hasSuffix("in it.") })
        XCTAssertEqual(TranscriptText.matchCount(long), 200)
        XCTAssertTrue(long.allSatisfy { p in p.marks.allSatisfy { p.substring($0) == "word" } })
        let plain = whole.replacingOccurrences(of: "<mark>", with: "").replacingOccurrences(of: "</mark>", with: "")
            .trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(long.map(\.text).joined(separator: " "), plain)

        // No full stops at all: cut at spaces.
        let list = TranscriptText.parsePlain(String(repeating: "word ", count: 2000))
        XCTAssertGreaterThan(list.count, 1)
        XCTAssertTrue(list.allSatisfy {
            ($0.text as NSString).length <= TranscriptText.maxParagraph && !$0.text.hasPrefix(" ") && !$0.text.hasSuffix(" ")
        })
        XCTAssertEqual(list.reduce(0) { $0 + $1.text.components(separatedBy: " ").count }, 2000)
    }
}
