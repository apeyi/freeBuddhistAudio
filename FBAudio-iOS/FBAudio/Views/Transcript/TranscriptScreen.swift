import SwiftUI
import UIKit

/// Transcript reader (v1.0 design): title, speaker link and what the text is, the tools row
/// (Listen, Read aloud, PDF, Text size, Share), then the text. Opened from transcript search it
/// colours every match of the search term, underlines the current one, and shows the find bar
/// ("2 of 6", previous, next, Done). While Read aloud is reading, the sentence being read shows
/// in the page colour and the reader keeps it in view.
///
/// Opened from a talk page or the player it shows that talk's transcript with no find bar; a
/// downloaded transcript shows straight away and offline, and the API's copy replaces it when it
/// arrives. Mirrors Android `TranscriptScreen` and `TranscriptViewModel`.
struct TranscriptScreen: View {
    /// What to read: a talk's transcript (its catalogue number, or its transcript link) or a
    /// text by id with the search term it was opened from.
    let reader: ReadAloud.Reader
    var onSpeakerClick: (String) -> Void = { _ in }

    @Environment(\.pageColors) private var page
    @ObservedObject private var readAloud = ReadAloud.shared
    @ObservedObject private var settings = AppSettings.shared

    @State private var doc: TranscriptDoc?
    @State private var isLoading = true
    @State private var error: String?
    /// The find bar is showing (until Done).
    @State private var finding = false
    @State private var matchCount = 0
    /// The match the find bar is on, from 0.
    @State private var currentMatch = 0
    @State private var scrolledToFirstMatch = false
    @State private var visible = TranscriptVisibleRows()

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if let doc {
                content(doc)
            } else {
                failure
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { if doc == nil { await load() } }
        .onAppear { readAloud.readerOnScreen = reader }
        .onDisappear { if readAloud.readerOnScreen == reader { readAloud.readerOnScreen = nil } }
    }

    // MARK: - Loading

    private var textId: String { reader.textId.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var catNum: String {
        let given = reader.catNum.trimmingCharacters(in: .whitespacesAndNewlines)
        if !given.isEmpty { return given }
        return V2TalkMapper.catNumFromTranscriptUrl(reader.transcriptUrl) ?? ""
    }

    /// The search term the reader was opened with; "" from a talk page (no find bar).
    private var query: String { reader.query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func load() async {
        let textId = self.textId
        let catNum = self.catNum
        let query = self.query
        if textId.isEmpty && catNum.isEmpty {
            error = "This talk has no transcript."
            isLoading = false
            return
        }
        isLoading = true
        error = nil
        let saved: TranscriptDoc? = textId.isEmpty ? downloaded(catNum) : nil
        if let saved { show(saved) }
        do {
            let fresh = try await TalkRepository.shared.getTranscriptDoc(
                textId: textId, catNum: catNum, query: query.isEmpty ? nil : query)
            show(fresh)
        } catch {
            // Left the page while it loaded: it loads again when it is next shown.
            if Task.isCancelled { return }
            if saved == nil {
                if error is OrderOnlyError {
                    self.error = "Seminar transcripts are for Order members. Sign in with your Order account to read this one."
                } else {
                    self.error = friendlyError(error)
                }
                isLoading = false
            }
        }
    }

    private func show(_ new: TranscriptDoc) {
        let count = TranscriptText.matchCount(new.paragraphs)
        let first = doc == nil
        finding = first ? count > 0 : (finding && count > 0)
        matchCount = count
        currentMatch = min(max(currentMatch, 0), max(count - 1, 0))
        doc = new
        error = nil
        isLoading = false
    }

    /// The talk's downloaded transcript (plain text), if there is one.
    private func downloaded(_ catNum: String) -> TranscriptDoc? {
        let path = DownloadManager.shared.transcriptFilePath(catNum: catNum)
        guard let text = try? String(contentsOf: path, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return TranscriptDoc(id: catNum, title: "Transcript", speaker: "", speakerImageUrl: "",
                             kindLabel: "Talk transcript", paragraphs: TranscriptText.parsePlain(text),
                             pdfUrl: "", webUrl: "", talkCatNum: catNum, language: "")
    }

    private var failure: some View {
        VStack(spacing: 16) {
            Text(error ?? "This transcript could not be opened.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Retry") { Task { await load() } }
        }
        .padding(.horizontal, FbaDimens.margin)
    }

    // MARK: - Content

    private var textSize: Int {
        let sizes = TranscriptText.textSizes
        return sizes[min(max(settings.transcriptTextSize, 0), sizes.count - 1)]
    }

    /// Read aloud's state when it is this text that is being read.
    private func readingHere(_ doc: TranscriptDoc) -> ReadAloud.State? {
        guard let state = readAloud.state, state.key == doc.id else { return nil }
        return state
    }

    private func content(_ doc: TranscriptDoc) -> some View {
        let reading = readingHere(doc)
        let current = finding ? TranscriptText.locate(doc.paragraphs, currentMatch) : nil
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header(doc, isReading: reading?.speaking == true)
                    ForEach(doc.paragraphs.indices, id: \.self) { index in
                        row(index, doc, current: current, reading: reading)
                            .onAppear { _ = visible.rows.insert(index) }
                            .onDisappear { _ = visible.rows.remove(index) }
                    }
                }
                .padding(.bottom, 32)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if finding { findBar }
            }
            .miniPlayerClearance()
            .task {
                // Opened from search: start at the first match.
                guard finding, !scrolledToFirstMatch else { return }
                try? await Task.sleep(nanoseconds: 150_000_000)
                if Task.isCancelled { return }
                scrolledToFirstMatch = true
                scrollToMatch(currentMatch, in: doc, proxy, animated: false)
            }
            // Find bar: bring the current match into view.
            .onChange(of: currentMatch) { match in
                scrollToMatch(match, in: doc, proxy, animated: true)
            }
            // Read aloud: follow the sentence being read.
            .onChange(of: reading) { now in
                follow(now, in: doc, proxy)
            }
        }
    }

    /// Paragraph `index`, with the find bar's current match and the sentence being read when they are in it.
    private func row(_ index: Int, _ doc: TranscriptDoc, current: (paragraph: Int, mark: Int)?,
                     reading: ReadAloud.State?) -> ParagraphRow {
        var currentMark: Int?
        if let current, current.paragraph == index { currentMark = current.mark }
        var readingSpan: TranscriptText.Span?
        if let reading, reading.paragraph == index { readingSpan = reading.span }
        return ParagraphRow(paragraph: doc.paragraphs[index], size: textSize, accent: page.deep,
                            showMarks: finding, currentMark: currentMark, reading: readingSpan)
    }

    private func header(_ doc: TranscriptDoc, isReading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(doc.title)
                .font(.system(.title2, weight: .bold))
                .foregroundStyle(FbaColors.black)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
            byline(doc)
                .padding(.top, 10)
            tools(doc, isReading: isReading)
                .padding(.top, 18)
            FbaColors.divider.frame(height: 1)
                .padding(.top, 16)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, FbaDimens.margin)
    }

    /// "Speaker · Talk transcript": the speaker in the page colour opens the speaker's talks.
    private func byline(_ doc: TranscriptDoc) -> some View {
        HStack(spacing: 0) {
            if !doc.speaker.trimmingCharacters(in: .whitespaces).isEmpty {
                Button { onSpeakerClick(doc.speaker) } label: {
                    Text(doc.speaker).font(.subheadline.weight(.medium)).foregroundStyle(page.deep)
                }
                .buttonStyle(.plain)
                .accessibilityHint("All talks by \(doc.speaker)")
                Text(" · ").font(.subheadline).foregroundStyle(FbaColors.meta)
            }
            Text(doc.kindLabel).font(.subheadline).foregroundStyle(FbaColors.meta)
        }
    }

    private func tools(_ doc: TranscriptDoc, isReading: Bool) -> some View {
        let canListen = !doc.talkCatNum.isEmpty
        return HStack(alignment: .top, spacing: 0) {
            // The play option comes first, filled: Listen when there is audio, else Read aloud.
            if canListen {
                ListenTool(catNum: doc.talkCatNum)
                toolGap
            }
            Button { toggleReadAloud(doc) } label: {
                ReaderToolLabel(label: isReading ? "Pause" : "Read aloud",
                                systemImage: isReading ? "pause.fill" : (canListen ? "doc.text" : "play.fill"),
                                filled: !canListen)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isReading ? "Pause reading aloud" : "Read aloud")
            if let pdf = URL(string: doc.pdfUrl), !doc.pdfUrl.isEmpty {
                toolGap
                Button { UIApplication.shared.open(pdf) } label: {
                    ReaderToolLabel(label: "PDF", systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open the PDF")
            }
            toolGap
            TextSizeTool()
            if let web = URL(string: doc.webUrl), !doc.webUrl.isEmpty {
                toolGap
                ShareLink(item: web, subject: Text(doc.title)) {
                    ReaderToolLabel(label: "Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    /// The space between tools: 22 as designed, less on a narrow screen.
    private var toolGap: some View {
        Spacer(minLength: 8).frame(maxWidth: 22)
    }

    /// The find bar: the term and "2 of 6" in a grey pill, previous, next, Done.
    private var findBar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(FbaColors.grey700)
                Text(query).font(.subheadline).foregroundStyle(FbaColors.black).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(TranscriptText.matchLabel(currentMatch, matchCount))
                    .font(.footnote).foregroundStyle(FbaColors.meta).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(FbaColors.circle, in: Capsule())
            findButton("chevron.up", label: "Previous match") { step(forward: false) }
            findButton("chevron.down", label: "Next match") { step(forward: true) }
            // Done: the bar goes and the matches are no longer coloured.
            Button { finding = false } label: {
                Text("Done").font(.subheadline.weight(.bold)).foregroundStyle(page.deep)
                    .padding(.horizontal, 10)
                    .frame(height: FbaDimens.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(FbaColors.white, in: Capsule())
        .shadow(color: Color.black.opacity(0.18), radius: 6, x: 0, y: 2)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func findButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(page.deep)
                .frame(width: FbaDimens.minTouch, height: FbaDimens.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Actions

    private func step(forward: Bool) {
        currentMatch = TranscriptText.step(currentMatch, matchCount, forward: forward)
    }

    /// Read aloud / Pause: starts at the first paragraph on screen, or pauses and resumes.
    private func toggleReadAloud(_ doc: TranscriptDoc) {
        if let state = readAloud.state, state.key == doc.id {
            readAloud.toggle()
            return
        }
        readAloud.start(key: doc.id, title: doc.title, imageUrl: doc.speakerImageUrl, reader: reader,
                        paragraphs: doc.paragraphs, from: visible.rows.min() ?? 0, languageCode: doc.language)
    }

    private func scrollToMatch(_ match: Int, in doc: TranscriptDoc, _ proxy: ScrollViewProxy, animated: Bool) {
        guard finding, let place = TranscriptText.locate(doc.paragraphs, match) else { return }
        let paragraph = doc.paragraphs[place.paragraph]
        scroll(proxy, to: place.paragraph, offset: paragraph.marks[place.mark].start, in: paragraph, animated: animated)
    }

    private func follow(_ state: ReadAloud.State?, in doc: TranscriptDoc, _ proxy: ScrollViewProxy) {
        guard let state, state.speaking, state.key == doc.id,
              doc.paragraphs.indices.contains(state.paragraph) else { return }
        scroll(proxy, to: state.paragraph, offset: state.span.start, in: doc.paragraphs[state.paragraph], animated: true)
    }

    /// Scrolls to a paragraph (rows are identified by their index), holding it so that the
    /// character at `offset` is in view.
    private func scroll(_ proxy: ScrollViewProxy, to index: Int, offset: Int,
                        in paragraph: TranscriptText.Paragraph, animated: Bool) {
        let y = TranscriptText.scrollFraction(offset: offset, length: paragraph.text.utf16.count)
        let anchor = UnitPoint(x: 0.5, y: CGFloat(y))
        // Glide to a paragraph that is on screen; jump to one further away.
        if animated && visible.rows.contains(index) {
            withAnimation { proxy.scrollTo(index, anchor: anchor) }
        } else {
            proxy.scrollTo(index, anchor: anchor)
        }
    }
}

/// The paragraphs on screen just now, so Read aloud can start from the first of them.
/// A plain object: noting a row must not redraw the page.
final class TranscriptVisibleRows {
    var rows = Set<Int>()
}

/// One paragraph of the text. Heading paragraphs (series name, lecture number) are small grey
/// capitals; the rest is body text at the chosen size.
private struct ParagraphRow: View {
    let paragraph: TranscriptText.Paragraph
    let size: Int
    let accent: Color
    let showMarks: Bool
    let currentMark: Int?
    let reading: TranscriptText.Span?

    var body: some View {
        if paragraph.isHeading {
            styled(uppercase: true)
                .kerning(0.6)
                .font(.caption.weight(.medium))
                .foregroundStyle(FbaColors.meta)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, FbaDimens.margin)
                .padding(.top, 4)
                .padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
        } else {
            styled(uppercase: false)
                .font(.system(size: CGFloat(size)))
                .foregroundStyle(FbaColors.black)
                .lineSpacing(CGFloat(size) * 0.4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, FbaDimens.margin)
                .padding(.bottom, 14)
        }
    }

    private func styled(uppercase: Bool) -> Text {
        StyledParagraph.text(paragraph, accent: accent, showMarks: showMarks,
                             currentMark: currentMark, reading: reading, uppercase: uppercase)
    }
}

/// A reader tool: a 44 circle in the page tint with the symbol in the page colour (filled for
/// the play option), and its label underneath.
private struct ReaderToolLabel: View {
    let label: String
    var systemImage: String? = nil
    var glyph: String? = nil
    var filled = false
    @Environment(\.pageColors) private var page

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 18, weight: .medium))
                } else if let glyph {
                    Text(glyph).font(.system(size: 16, weight: .medium))
                }
            }
            .foregroundStyle(filled ? FbaColors.white : page.deep)
            .frame(width: FbaDimens.minTouch, height: FbaDimens.minTouch)
            .background(filled ? page.deep : page.tint, in: Circle())
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(FbaColors.grey700)
        }
        .contentShape(Rectangle())
    }
}

/// Listen: plays or pauses the talk the transcript was made from, in the Now Playing bar.
private struct ListenTool: View {
    let catNum: String
    @ObservedObject private var player = AudioPlayer.shared

    private var isPlaying: Bool { player.activeCatNum == catNum && player.isPlaying }

    var body: some View {
        Button(action: listen) {
            ReaderToolLabel(label: isPlaying ? "Pause" : "Listen",
                            systemImage: isPlaying ? "pause.fill" : "play.fill",
                            filled: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause the talk" : "Listen to the talk")
    }

    private func listen() {
        if player.currentTalk?.catNum == catNum {
            player.togglePlayPause()
            return
        }
        Task {
            if let talk = await TalkRepository.shared.getTalkDetailForPlayback(catNum) { player.playTalk(talk) }
        }
    }
}

/// Text size: a menu of the four sizes, remembered in Settings' storage.
private struct TextSizeTool: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Menu {
            Picker("Text size", selection: $settings.transcriptTextSize) {
                ForEach(TranscriptText.textSizeLabels.indices, id: \.self) { index in
                    Text(TranscriptText.textSizeLabels[index]).tag(index)
                }
            }
        } label: {
            ReaderToolLabel(label: "Text size", glyph: "Aa")
        }
        .accessibilityLabel("Text size")
    }
}
