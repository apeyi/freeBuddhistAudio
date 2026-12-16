import Foundation

/// A transcript search result: the text, who it is by, and the passage around the first match.
struct TranscriptHit: Identifiable, Equatable {
    /// The text's id for the reader ("087", "SEM087", "FBA102").
    let id: String
    let title: String
    let speaker: String
    let imageUrl: String
    /// "Talk transcript", "Seminar transcript" or "Text".
    let kindLabel: String
    let excerpt: TranscriptText.Paragraph
}

/// A transcript or other text, ready for the reader.
struct TranscriptDoc: Equatable {
    let id: String
    let title: String
    let speaker: String
    let speakerImageUrl: String
    let kindLabel: String
    let paragraphs: [TranscriptText.Paragraph]
    let pdfUrl: String
    let webUrl: String
    /// The talk this was made from; "" when there is no audio (seminars, papers).
    let talkCatNum: String
    /// ISO code of the text's language when FBA says, else "".
    let language: String
}
