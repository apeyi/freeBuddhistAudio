import SwiftUI

/// The Now Playing bar while a transcript is being read aloud: speaker image, title,
/// "Read aloud · iPhone voice" (the spec's wording; "iPad voice" on iPad), pause or play, and (when paused) a button to stop. It sits above
/// the talk's Now Playing bar; tapping it goes back to the text. Mirrors Android `ReadAloudBar`.
struct ReadAloudBar: View {
    /// Open the reader the reading was started from.
    let onOpen: (ReadAloud.Reader) -> Void

    @ObservedObject private var readAloud = ReadAloud.shared
    @ObservedObject private var player = AudioPlayer.shared

    var body: some View {
        if let state = readAloud.state {
            bar(state)
                .padding(.horizontal, FbaDimens.margin)
                .padding(.top, 8)
                // The talk's bar underneath brings its own gap.
                .padding(.bottom, talkBarShowing ? 0 : 8)
        }
    }

    private var talkBarShowing: Bool { player.isVisible && player.currentTalk != nil }

    private func bar(_ state: ReadAloud.State) -> some View {
        HStack(spacing: 12) {
            Artwork(url: state.imageUrl)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: FbaDimens.radiusThumb))

            VStack(alignment: .leading, spacing: 1) {
                Text(state.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FbaColors.black)
                    .lineLimit(1)
                Text("Read aloud · \(ThisDevice.name) voice")
                    .font(.footnote)
                    .foregroundStyle(FbaColors.meta)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: readAloud.toggle) {
                Image(systemName: state.speaking ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(FbaColors.black)
                    .frame(width: FbaDimens.minTouch, height: FbaDimens.minTouch)
            }
            .accessibilityLabel(state.speaking ? "Pause reading aloud" : "Carry on reading aloud")

            if !state.speaking {
                Button(action: readAloud.stop) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(FbaColors.black)
                        .frame(width: FbaDimens.minTouch, height: FbaDimens.minTouch)
                }
                .accessibilityLabel("Stop reading aloud")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(minHeight: 56)   // grows with the text size
        .background(FbaColors.grey50, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.06), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { onOpen(state.reader) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open the text") { onOpen(state.reader) }
    }
}
