import Foundation

/// Pure text handling for the transcript reader: turns the API's transcript HTML (paragraphs,
/// bold, and `<mark>` around search matches) into paragraphs with spans, finds the nth match for
/// the find bar, and splits paragraphs into sentences for Read aloud.
///
/// Every offset is a UTF-16 offset into the paragraph's text (the same numbers as Kotlin's
/// string indices, `NSRange` and the speech synthesizer's ranges). Mirrors Android `TranscriptText`.
enum TranscriptText {
    /// A range of a paragraph's text in UTF-16 units; `end` is exclusive.
    struct Span: Equatable, Hashable {
        let start: Int
        let end: Int

        init(start: Int, end: Int) {
            self.start = start
            self.end = end
        }
    }

    struct Paragraph: Equatable {
        let text: String
        /// Search matches.
        let marks: [Span]
        let bold: [Span]

        init(text: String, marks: [Span] = [], bold: [Span] = []) {
            self.text = text
            self.marks = marks
            self.bold = bold
        }

        /// A paragraph that is bold from end to end is a heading (shown as a small grey label).
        var isHeading: Bool {
            let ns = text as NSString
            guard ns.length > 0, !bold.isEmpty else { return false }
            for i in 0..<ns.length {
                if TranscriptText.isSpace(ns.character(at: i)) { continue }
                if !bold.contains(where: { i >= $0.start && i < $0.end }) { return false }
            }
            return true
        }

        /// The text of `span`, clamped to the paragraph.
        func substring(_ span: Span) -> String {
            let ns = text as NSString
            let start = min(max(span.start, 0), ns.length)
            let end = min(max(span.end, start), ns.length)
            return ns.substring(with: NSRange(location: start, length: end - start))
        }
    }

    // Java's `\s` (space, tab, new line, vertical tab, form feed, return), spelt out because
    // the `\s` of NSRegularExpression also takes the no-break space.
    private static let ws = #"[ \t\n\x0B\f\r]"#

    private static let tagRegex = regex(#"<(/?)([a-zA-Z][a-zA-Z0-9]*)[^>]*>"#)
    private static let spaceRegex = regex(ws + "+")
    private static let blankLineRegex = regex(#"\n"# + ws + #"*\n"#)
    private static let sentenceEndRegex = regex(#"[.!?…]["'”’)\]]*"# + ws + #"+(?=["'“‘(\[]?[A-Z0-9])"#)
    private static let entityRegex = regex(#"&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,10});"#)

    private static let blocks: Set<String> = ["p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol",
                                              "blockquote", "tr", "table", "hr"]
    private static let boldTags: Set<String> = ["b", "strong", "h1", "h2", "h3", "h4", "h5", "h6"]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are constants, exercised by the unit tests.
        try! NSRegularExpression(pattern: pattern)
    }

    private static func matches(_ regex: NSRegularExpression, in text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length))
    }

    /// Whitespace as Kotlin's `Char.isWhitespace` sees it.
    fileprivate static func isSpace(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Runs of white space become one space.
    private static func collapseSpaces(_ text: String) -> String {
        spaceRegex.stringByReplacingMatches(in: text, options: [],
                                            range: NSRange(location: 0, length: (text as NSString).length),
                                            withTemplate: " ")
    }

    private static func trimStart(_ text: String) -> String {
        let ns = text as NSString
        var i = 0
        while i < ns.length && isSpace(ns.character(at: i)) { i += 1 }
        return i == 0 ? text : ns.substring(from: i)
    }

    /// Transcript HTML → paragraphs. Unknown tags are dropped and their text kept.
    static func parse(_ html: String) -> [Paragraph] {
        var out: [Paragraph] = []
        let text = NSMutableString()
        var marks: [Span] = []
        var bold: [Span] = []
        var markAt = -1
        var boldAt = -1
        var boldDepth = 0

        func clamp(_ spans: [Span], _ end: Int) -> [Span] {
            spans.compactMap { s in
                let e = min(s.end, end)
                return e > s.start ? Span(start: s.start, end: e) : nil
            }
        }

        func flush() {
            // A span still open at the break ends here and carries on in the next paragraph.
            var end = text.length
            while end > 0 && isSpace(text.character(at: end - 1)) { end -= 1 }
            if markAt >= 0 && markAt < end { marks.append(Span(start: markAt, end: end)) }
            if boldAt >= 0 && boldAt < end { bold.append(Span(start: boldAt, end: end)) }
            if end > 0 {
                out.append(Paragraph(text: text.substring(to: end), marks: clamp(marks, end), bold: clamp(bold, end)))
            }
            text.setString("")
            marks.removeAll()
            bold.removeAll()
            if markAt >= 0 { markAt = 0 }
            if boldAt >= 0 { boldAt = 0 }
        }

        func append(_ raw: String) {
            if raw.isEmpty { return }
            var chunk = collapseSpaces(decodeEntities(raw))
            if text.length == 0 || isSpace(text.character(at: text.length - 1)) { chunk = trimStart(chunk) }
            text.append(chunk)
        }

        let source = html as NSString
        var pos = 0
        for m in matches(tagRegex, in: html) {
            append(source.substring(with: NSRange(location: pos, length: m.range.location - pos)))
            pos = m.range.location + m.range.length
            let closing = m.range(at: 1).length > 0
            let name = source.substring(with: m.range(at: 2)).lowercased()
            if name == "br" {
                if text.length > 0 && text.character(at: text.length - 1) != 10 { text.append("\n") }
                continue
            }
            if blocks.contains(name) { flush() }
            if name == "mark" {
                if !closing {
                    markAt = text.length
                } else if markAt >= 0 {
                    if text.length > markAt { marks.append(Span(start: markAt, end: text.length)) }
                    markAt = -1
                }
            }
            if boldTags.contains(name) {
                if !closing {
                    if boldDepth == 0 { boldAt = text.length }
                    boldDepth += 1
                } else if boldDepth > 0 {
                    boldDepth -= 1
                    if boldDepth == 0 {
                        if boldAt >= 0 && text.length > boldAt { bold.append(Span(start: boldAt, end: text.length)) }
                        boldAt = -1
                    }
                }
            }
        }
        append(source.substring(from: pos))
        flush()
        return out.flatMap { reflow($0) }.flatMap { cap($0) }
    }

    // Some texts are conversions of a printed page: no paragraph tags, and a `<br>` at the end
    // of every printed line. Shown as they come they would be one enormous paragraph of short
    // lines, so their lines are joined back into paragraphs. Mirrors Android.

    /// A block with at least this many lines, most of them of prose length, is a hard-wrapped text.
    private static let hardWrapLines = 30
    private static let proseLine = 50

    /// No paragraph is longer than this; a longer one is cut at sentence ends into parts of about half of it.
    static let maxParagraph = 3000

    private static let lineEndRegex = regex(#"[.!?…:]["'”’)\]]*$"#)

    /// The lines of `text` (it has a new line where the HTML had `<br>`), trimmed; blank ones are left out.
    private static func lines(_ ns: NSString) -> [Span] {
        var out: [Span] = []
        var start = 0
        while start <= ns.length {
            var end = start
            while end < ns.length && ns.character(at: end) != 10 { end += 1 }
            var a = start
            var b = end
            while a < b && isSpace(ns.character(at: a)) { a += 1 }
            while b > a && isSpace(ns.character(at: b - 1)) { b -= 1 }
            if b > a { out.append(Span(start: a, end: b)) }
            start = end + 1
        }
        return out
    }

    /// `parts` of `p`'s text joined into one paragraph, with a space between them (none after a
    /// hyphen at a line end). Marks and bold follow their text; one that ran over a join stays whole.
    private static func rebuild(_ p: Paragraph, _ ns: NSString, _ parts: [Span]) -> Paragraph? {
        guard let first = parts.first, let last = parts.last else { return nil }
        let text = NSMutableString()
        var at: [Int] = []
        for part in parts {
            if text.length > 0 && text.character(at: text.length - 1) != 45 { text.append(" ") }
            at.append(text.length)
            text.append(ns.substring(with: NSRange(location: part.start, length: part.end - part.start)))
        }
        if text.length == 0 { return nil }
        func move(_ spans: [Span]) -> [Span] {
            var moved: [Span] = []
            for s in spans where s.end > first.start && s.start < last.end {
                var start = -1
                var end = -1
                for (i, part) in parts.enumerated() {
                    let a = max(s.start, part.start)
                    let b = min(s.end, part.end)
                    if a < b {
                        if start < 0 { start = at[i] + a - part.start }
                        end = at[i] + b - part.start
                    }
                }
                if start >= 0 { moved.append(Span(start: start, end: end)) }
            }
            return moved
        }
        return Paragraph(text: text as String, marks: move(p.marks), bold: move(p.bold))
    }

    /// A hard-wrapped block as paragraphs. A paragraph ends at a line much shorter than the
    /// others (a heading, a last line), or at a shorter line that ends a sentence.
    private static func reflow(_ p: Paragraph) -> [Paragraph] {
        let ns = p.text as NSString
        if ns.range(of: "\n").location == NSNotFound { return [p] }
        let all = lines(ns)
        if all.count < hardWrapLines { return [p] }
        let typical = all.map { $0.end - $0.start }.sorted()[all.count / 2]
        if typical < proseLine { return [p] }
        var out: [Paragraph] = []
        var parts: [Span] = []
        for line in all {
            parts.append(line)
            let length = line.end - line.start
            var ends = length * 10 < typical * 6
            if !ends && length * 10 < typical * 9 {
                let range = NSRange(location: line.start, length: length)
                ends = lineEndRegex.firstMatch(in: ns.substring(with: range), options: [],
                                               range: NSRange(location: 0, length: length)) != nil
            }
            if ends {
                if let built = rebuild(p, ns, parts) { out.append(built) }
                parts.removeAll()
            }
        }
        if !parts.isEmpty, let built = rebuild(p, ns, parts) { out.append(built) }
        return out
    }

    /// `p`, or its parts when it is longer than `maxParagraph`.
    private static func cap(_ p: Paragraph) -> [Paragraph] {
        let ns = p.text as NSString
        if ns.length <= maxParagraph { return [p] }
        var out: [Paragraph] = []
        var start = -1
        var end = 0
        func cut() {
            if start < 0 { return }
            var a = start
            var b = end
            while a < b && isSpace(ns.character(at: a)) { a += 1 }
            while b > a && isSpace(ns.character(at: b - 1)) { b -= 1 }
            if b > a, let built = rebuild(p, ns, [Span(start: a, end: b)]) { out.append(built) }
            start = -1
        }
        for sentence in sentences(p.text) {
            var from = sentence.start
            // A sentence too long on its own (a list, a text with no full stops) is cut at spaces.
            while sentence.end - from > maxParagraph {
                cut()
                // The last space at or before `from + maxParagraph`, as Kotlin's `lastIndexOf`.
                let found = ns.range(of: " ", options: .backwards,
                                     range: NSRange(location: 0, length: min(from + maxParagraph + 1, ns.length)))
                var to = found.location == NSNotFound ? -1 : found.location
                if to <= from { to = from + maxParagraph }
                start = from
                end = to
                cut()
                from = to
            }
            if start >= 0 && sentence.end - start > maxParagraph / 2 { cut() }
            if start < 0 { start = from }
            end = sentence.end
        }
        cut()
        return out
    }

    /// A plain-text transcript (a downloaded copy): blank lines separate paragraphs.
    static func parsePlain(_ text: String) -> [Paragraph] {
        let ns = text as NSString
        var pieces: [String] = []
        var pos = 0
        for m in matches(blankLineRegex, in: text) {
            pieces.append(ns.substring(with: NSRange(location: pos, length: m.range.location - pos)))
            pos = m.range.location + m.range.length
        }
        pieces.append(ns.substring(from: pos))
        return pieces
            .map { collapseSpaces($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .flatMap { cap(Paragraph(text: $0)) }
    }

    /// A search result's excerpt (`excerptHtml`): one line of text with its matches.
    static func excerpt(_ html: String?) -> Paragraph {
        guard let html, !isBlank(html) else { return Paragraph(text: "") }
        let paragraphs = parse(html)
        if paragraphs.count <= 1 { return paragraphs.first ?? Paragraph(text: "") }
        // Rare: an excerpt with a break in it. Join, shifting the later spans along.
        let text = NSMutableString()
        var marks: [Span] = []
        for p in paragraphs {
            if text.length > 0 { text.append(" ") }
            let shift = text.length
            marks += p.marks.map { Span(start: $0.start + shift, end: $0.end + shift) }
            text.append(p.text)
        }
        return Paragraph(text: String(text), marks: marks)
    }

    static func matchCount(_ paragraphs: [Paragraph]) -> Int {
        paragraphs.reduce(0) { $0 + $1.marks.count }
    }

    /// Where the `n`th match (from 0) is: paragraph index and the match's index within it.
    static func locate(_ paragraphs: [Paragraph], _ n: Int) -> (paragraph: Int, mark: Int)? {
        if n < 0 { return nil }
        var left = n
        for (index, p) in paragraphs.enumerated() {
            if left < p.marks.count { return (index, left) }
            left -= p.marks.count
        }
        return nil
    }

    /// The find bar's "2 of 6"; "" when there are no matches.
    static func matchLabel(_ current: Int, _ total: Int) -> String {
        if total <= 0 { return "" }
        return "\(min(max(current, 0), total - 1) + 1) of \(total)"
    }

    /// Step to the next or previous match, wrapping round at either end.
    static func step(_ current: Int, _ total: Int, forward: Bool) -> Int {
        if total <= 0 { return 0 }
        let moved = (current + (forward ? 1 : -1)) % total
        return moved < 0 ? moved + total : moved
    }

    /// Sentences of a paragraph, for Read aloud, covering the whole text in order.
    static func sentences(_ text: String) -> [Span] {
        if isBlank(text) { return [] }
        let ns = text as NSString
        var out: [Span] = []
        var start = 0
        for m in matches(sentenceEndRegex, in: text) {
            let end = m.range.location + m.range.length
            if !isBlank(ns.substring(with: NSRange(location: start, length: end - start))) {
                out.append(Span(start: start, end: end))
            }
            start = end
        }
        if start < ns.length && !isBlank(ns.substring(from: start)) {
            out.append(Span(start: start, end: ns.length))
        }
        return out
    }

    /// One thing for the voice to say: a sentence (or part of a very long one) of a paragraph.
    struct Utterance: Equatable {
        let paragraph: Int
        let span: Span
    }

    /// The whole text as utterances in reading order, starting at paragraph `from`. Sentences
    /// longer than `maxLength` (speech engines have a limit) are cut at a space.
    static func speechQueue(_ paragraphs: [Paragraph], from: Int = 0, maxLength: Int = 3000) -> [Utterance] {
        var out: [Utterance] = []
        for (index, p) in paragraphs.enumerated() where index >= from {
            let ns = p.text as NSString
            for s in sentences(p.text) {
                var start = s.start
                while s.end - start > maxLength {
                    // The last space at or before the limit, when there is one after `start`.
                    var cut = min(start + maxLength, ns.length - 1)
                    while cut > start && ns.character(at: cut) != 32 { cut -= 1 }
                    if cut <= start { cut = start + maxLength }
                    out.append(Utterance(paragraph: index, span: Span(start: start, end: cut)))
                    start = cut
                }
                if start < s.end { out.append(Utterance(paragraph: index, span: Span(start: start, end: s.end))) }
            }
        }
        return out
    }

    /// Reader text sizes (points), smallest first; `defaultSize` is the design's size.
    static let textSizes = [15, 17, 20, 23]
    static let textSizeLabels = ["Small", "Medium", "Large", "Extra large"]
    static let defaultSize = 1

    /// What a text is, from its id as transcript search returns it: "087" is a talk's transcript,
    /// "SEM087" a seminar's, anything else ("FBA102") another text.
    static func kindLabelForId(_ id: String) -> String {
        if !id.isEmpty && id.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .decimalNumber }) {
            return "Talk transcript"
        }
        if id.lowercased().hasPrefix("sem") { return "Seminar transcript" }
        return "Text"
    }

    /// The same labels from the API's `Transcript.kind`.
    static func kindLabel(_ kind: String) -> String {
        switch kind.lowercased() {
        case "talk": return "Talk transcript"
        case "seminar": return "Seminar transcript"
        default: return "Text"
        }
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "mdash": "—", "ndash": "–",
        "hellip": "…", "eacute": "é", "egrave": "è", "agrave": "à", "aacute": "á", "uuml": "ü",
        "ouml": "ö", "auml": "ä", "ntilde": "ñ", "ccedil": "ç", "pound": "£", "copy": "©", "deg": "°",
    ]

    static func decodeEntities(_ text: String) -> String {
        if !text.contains("&") { return text }
        let ns = text as NSString
        var out = ""
        var pos = 0
        for m in matches(entityRegex, in: text) {
            out += ns.substring(with: NSRange(location: pos, length: m.range.location - pos))
            pos = m.range.location + m.range.length
            let body = ns.substring(with: m.range(at: 1))
            let decoded: String?
            if body.hasPrefix("#x") || body.hasPrefix("#X") {
                decoded = Int(String(body.dropFirst(2)), radix: 16).flatMap(codePoint)
            } else if body.hasPrefix("#") {
                decoded = Int(String(body.dropFirst(1))).flatMap(codePoint)
            } else {
                decoded = named[body]
            }
            out += decoded ?? ns.substring(with: m.range)
        }
        out += ns.substring(from: pos)
        return out
    }

    private static func codePoint(_ cp: Int) -> String? {
        guard cp >= 1 && cp <= 0x10FFFF, let scalar = Unicode.Scalar(UInt32(cp)) else { return nil }
        return String(Character(scalar))
    }
}

// MARK: - Styled runs (iOS only: SwiftUI builds a paragraph by joining styled pieces)

extension TranscriptText {
    /// A stretch of a paragraph that is styled one way.
    struct Run: Equatable {
        let text: String
        /// Bold in the source (shown semibold).
        let bold: Bool
        /// Part of the sentence Read aloud is reading.
        let reading: Bool
        /// The index of the search match this is part of, when it is part of one.
        let mark: Int?

        init(text: String, bold: Bool = false, reading: Bool = false, mark: Int? = nil) {
            self.text = text
            self.bold = bold
            self.reading = reading
            self.mark = mark
        }
    }

    /// The paragraph cut wherever its styling changes, in order and covering the whole text.
    /// `showMarks` false leaves the search matches unstyled (the find bar is closed).
    static func runs(_ paragraph: Paragraph, showMarks: Bool, reading: Span?) -> [Run] {
        let ns = paragraph.text as NSString
        let length = ns.length
        if length == 0 { return [] }
        func clamped(_ s: Span) -> Span? {
            let start = min(max(s.start, 0), length)
            let end = min(max(s.end, start), length)
            return end > start ? Span(start: start, end: end) : nil
        }
        let bold = paragraph.bold.compactMap(clamped)
        // Matches keep their index even when one is dropped, so the current match stays the right one.
        var marks: [(index: Int, span: Span)] = []
        if showMarks {
            for (i, s) in paragraph.marks.enumerated() {
                if let c = clamped(s) { marks.append((index: i, span: c)) }
            }
        }
        let read = reading.flatMap(clamped)

        var cuts: Set<Int> = [0, length]
        for s in bold { cuts.insert(s.start); cuts.insert(s.end) }
        for m in marks { cuts.insert(m.span.start); cuts.insert(m.span.end) }
        if let read { cuts.insert(read.start); cuts.insert(read.end) }
        let points = cuts.sorted()

        var out: [Run] = []
        for i in 0..<(points.count - 1) {
            let start = points[i], end = points[i + 1]
            func inside(_ s: Span) -> Bool { start >= s.start && end <= s.end }
            out.append(Run(
                text: ns.substring(with: NSRange(location: start, length: end - start)),
                bold: bold.contains(where: inside),
                reading: read.map(inside) ?? false,
                mark: marks.last(where: { inside($0.span) })?.index
            ))
        }
        return out
    }

    /// Where to hold a paragraph on screen (0 = its top, 1 = its bottom) when scrolling to the
    /// character at `offset`: a third of the way down for a paragraph that fits on screen; for a
    /// long one, as far down as the character is, which keeps its line in view.
    static func scrollFraction(offset: Int, length: Int, longFrom: Int = 500) -> Double {
        if length <= 0 || length < longFrom { return 1.0 / 3.0 }
        return min(max(Double(offset) / Double(length), 0), 1)
    }
}
