import SwiftUI

/// Shows the app, or the update screen in its place when FBA no longer serves this version.
/// `AudioPlayer` lives outside the screens, so a talk that is playing carries on, with its controls
/// on the lock screen. The screen waits while a text is being read aloud, which has no controls
/// outside the app. Mirrors Android `UpdateGate`.
struct UpdateGate<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var readAloud = ReadAloud.shared

    var body: some View {
        if updates.required && readAloud.state?.speaking != true {
            UpdateScreen()
        } else {
            content()
        }
    }
}

private struct UpdateScreen: View {
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 12) {
                    Text("Please update the app")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("This version is too old to work with Free Buddhist Audio. Your downloads and listening history will still be here after the update.")
                        .font(.callout)
                        .lineSpacing(4)
                    FbaPrimaryButton(title: "Update", action: openStore).padding(.top, 12)
                }
                .foregroundStyle(FbaColors.black)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(FbaColors.white.ignoresSafeArea())
    }

    private func openStore() {
        UIApplication.shared.open(AppStoreLink.url(appId: AppStoreLink.appId)) { opened in
            if !opened { UIApplication.shared.open(AppStoreLink.website) }
        }
    }
}
