import SwiftUI

/// Transcript search: what came back for `query` ("" = nothing searched yet).
struct TranscriptResults {
    var query = ""
    var items: [TranscriptHit] = []
    var isLoading = false
    var error: String?
}

/// The card above transcript results (Dharmachakra's wording, 20 Oct): seminar transcripts are
/// for Order members, so everyone else is told so, with Sign in for someone who is signed out.
struct SeminarCard: View {
    let signedIn: Bool
    let onSignIn: () -> Void
    @Environment(\.pageColors) private var page

    private var message: String {
        signedIn
            ? "Seminar transcripts are for Order members."
            : "All lecture transcripts in the archive are included by default. Sangharakshita's seminar transcripts are also available to Order members. Sign in to include them in your results."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Seminar transcripts")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FbaColors.black)
            Text(message)
                .font(.footnote)
                .foregroundStyle(FbaColors.grey700)
                .fixedSize(horizontal: false, vertical: true)
            if !signedIn {
                Button(action: onSignIn) {
                    Text("Sign in")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(page.deep)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(page.tint, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, FbaDimens.margin)
        .padding(.vertical, 8)
    }
}

/// A transcript result: speaker image, title, "Speaker · Talk transcript", and the passage with
/// the term in the page colour. Tapping it opens the reader.
struct TranscriptRow: View {
    let hit: TranscriptHit
    let onClick: () -> Void
    @Environment(\.pageColors) private var page

    private var meta: String {
        [hit.speaker, hit.kindLabel]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: " · ")
    }

    private var hasExcerpt: Bool {
        !hit.excerpt.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Button(action: onClick) {
            HStack(alignment: .top, spacing: 14) {
                Artwork(url: hit.imageUrl)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: FbaDimens.radiusThumb))
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(FbaColors.black)
                        .multilineTextAlignment(.leading)
                    if !meta.isEmpty {
                        Text(meta).font(.footnote).foregroundStyle(FbaColors.meta)
                    }
                    if hasExcerpt {
                        StyledParagraph.text(hit.excerpt, accent: page.deep)
                            .font(.footnote)
                            .foregroundStyle(FbaColors.grey700)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
