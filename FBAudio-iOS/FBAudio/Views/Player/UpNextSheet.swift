import SwiftUI

/// Up next (SPEC "Up next (talk finished) with support ask"): slides up when a talk ends, with the
/// next talk, Play now / Not now, now and then the support box, and two more related talks. Gold
/// after a remastered talk, the colour of the hour otherwise. Mirrors Android `UpNextSheet`.
struct UpNextSheet: View {
    /// The offer the sheet opened with; shown while it closes, once the live offer has gone.
    let initial: UpNextController.Offer
    @ObservedObject var upNext: UpNextController
    let onTalkClick: (String) -> Void
    let onSupport: () -> Void

    private var offer: UpNextController.Offer { upNext.offer ?? initial }

    var body: some View {
        UpNextSheetContent(
            offer: offer,
            onPlayNow: { upNext.playNow() },
            onNotNow: { upNext.dismiss() },
            onTalkClick: { catNum in
                upNext.dismiss()
                onTalkClick(catNum)
            },
            onSupport: {
                upNext.supportTapped()
                onSupport()
            }
        )
        .fbaPageTheme(offer.remastered ? .remastered : .hourly)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.light)
    }
}

private struct UpNextSheetContent: View {
    let offer: UpNextController.Offer
    let onPlayNow: () -> Void
    let onNotNow: () -> Void
    let onTalkClick: (String) -> Void
    let onSupport: () -> Void
    @Environment(\.pageColors) private var page

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heading
                UpNextTalkLine(talk: offer.next, imageSize: CGSize(width: 96, height: 64), titleFont: .callout.weight(.medium)) {
                    onTalkClick(offer.next.catNum)
                }
                buttons
                if offer.showSupport { supportBox }
                if !offer.more.isEmpty { moreTalks }
            }
            .padding(.horizontal, FbaDimens.margin)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .background(FbaColors.white)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Up next").font(.fbaSectionTitle).foregroundStyle(FbaColors.black)
                .accessibilityAddTraits(.isHeader)
            if let countdown = UpNextRules.countdownLabel(offer.secondsLeft) {
                Text(countdown).font(.fbaMeta).foregroundStyle(FbaColors.meta)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            UpNextButton(label: "Play now", background: page.deep, textColor: FbaColors.white, action: onPlayNow)
            UpNextButton(label: "Not now", background: FbaColors.circle, textColor: FbaColors.black, action: onNotNow)
        }
    }

    private var supportBox: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill").font(.system(size: 20)).foregroundStyle(page.deep)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Did this talk help you?").font(.subheadline.weight(.bold)).foregroundStyle(FbaColors.black)
                Text("Free Buddhist Audio is available to everyone, thanks to people who give. Help us keep it free!")
                    .font(.caption).foregroundStyle(FbaColors.nearBlack)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onSupport) {
                Text("Support").font(.subheadline.weight(.bold)).foregroundStyle(FbaColors.white)
                    .padding(.horizontal, 14)
                    .frame(height: FbaDimens.buttonHeight)
                    .background(page.deep, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(page.tint, in: RoundedRectangle(cornerRadius: 12))
    }

    private var moreTalks: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("More related talks").font(.subheadline.weight(.bold)).foregroundStyle(FbaColors.black)
                .accessibilityAddTraits(.isHeader)
            ForEach(offer.more) { talk in
                UpNextTalkLine(talk: talk, imageSize: CGSize(width: 64, height: 44), titleFont: .subheadline.weight(.medium)) {
                    onTalkClick(talk.catNum)
                }
            }
        }
    }
}

/// A talk in the sheet: rounded image, title on up to two lines, "Speaker · year".
private struct UpNextTalkLine: View {
    let talk: SearchResult
    let imageSize: CGSize
    let titleFont: Font
    let action: () -> Void

    private var meta: String {
        var parts: [String] = []
        if !talk.speaker.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(talk.speaker) }
        if talk.year > 0 { parts.append(String(talk.year)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Artwork(url: talk.imageUrl, aspect: Double(imageSize.width / imageSize.height))
                    .frame(width: imageSize.width, height: imageSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: FbaDimens.radiusThumb))
                VStack(alignment: .leading, spacing: 2) {
                    Text(talk.title).font(titleFont).foregroundStyle(FbaColors.black)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    if !meta.isEmpty {
                        Text(meta).font(.caption).foregroundStyle(FbaColors.meta).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct UpNextButton: View {
    let label: String
    let background: Color
    let textColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(.bold)).foregroundStyle(textColor)
                .frame(maxWidth: .infinity, minHeight: FbaDimens.buttonHeight)
                .background(background, in: RoundedRectangle(cornerRadius: FbaDimens.radiusButton))
                .contentShape(RoundedRectangle(cornerRadius: FbaDimens.radiusButton))
        }
        .buttonStyle(.plain)
    }
}

/// Presents the Up next sheet over whatever it is attached to. Attach it wherever player UI can
/// be on screen: the app's root, and the full-screen player (a sheet cannot open from under it).
struct UpNextPresenter: ViewModifier {
    /// False while something else covers this view, so only one place presents the sheet.
    let enabled: Bool
    let onTalkClick: (String) -> Void
    let onSupport: () -> Void
    @ObservedObject private var upNext = AudioPlayer.shared.upNext

    private var shown: Binding<UpNextController.Offer?> {
        Binding(
            get: { enabled ? upNext.offer : nil },
            // Swiped down: the same as "Not now".
            set: { if $0 == nil { upNext.dismiss() } }
        )
    }

    func body(content: Content) -> some View {
        content.sheet(item: shown) { offer in
            UpNextSheet(initial: offer, upNext: upNext, onTalkClick: onTalkClick, onSupport: onSupport)
        }
    }
}
