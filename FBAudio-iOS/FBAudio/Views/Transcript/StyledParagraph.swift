import SwiftUI

/// A transcript paragraph as one `Text`: search matches and the sentence being read in the page
/// colour at medium weight, the current match underlined, bold passages semibold. Built by
/// joining the paragraph's styled runs (`TranscriptText.runs`).
enum StyledParagraph {
    static func text(_ paragraph: TranscriptText.Paragraph,
                     accent: Color,
                     showMarks: Bool = true,
                     currentMark: Int? = nil,
                     reading: TranscriptText.Span? = nil,
                     uppercase: Bool = false) -> Text {
        var out = Text(verbatim: "")
        for run in TranscriptText.runs(paragraph, showMarks: showMarks, reading: reading) {
            out = out + piece(run, accent: accent, currentMark: currentMark, uppercase: uppercase)
        }
        return out
    }

    private static func piece(_ run: TranscriptText.Run, accent: Color, currentMark: Int?, uppercase: Bool) -> Text {
        let plain = Text(verbatim: uppercase ? run.text.uppercased() : run.text)
        if run.mark != nil || run.reading {
            let coloured: Text = plain.foregroundColor(accent).fontWeight(.medium)
            if let mark = run.mark, mark == currentMark { return coloured.underline() }
            return coloured
        }
        // A heading (shown in capitals) is bold from end to end, so its bold is not drawn again.
        if run.bold && !uppercase { return plain.fontWeight(.semibold) }
        return plain
    }
}
