import SwiftUI

/// Sign in with the Triratna account. The sign-in itself happens in the system
/// browser sheet, so the app never sees the password. Mirrors Android `LoginScreen`.
struct LoginScreen: View {
    let onDone: () -> Void

    @ObservedObject private var auth = AuthRepository.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Your Triratna account").font(.title2).bold()
                    Text("Use your Triratna username and password: the ones you use for The Buddhist Centre Online or Order online spaces.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("Once you're signed in, your listening history and your place in each talk follow you between devices, and Order members can hear Order talks.")
                        .font(.subheadline).foregroundStyle(.secondary)

                    if case .failed(let message) = auth.signInStatus {
                        Text(message).font(.subheadline).foregroundStyle(.red).padding(.top, 4)
                    }

                    Button(action: { Task { await auth.signIn() } }) {
                        Group {
                            if auth.signInStatus == .inProgress { ProgressView().tint(.white) } else { Text("Sign in") }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(auth.signInStatus == .inProgress)
                    .accessibilityIdentifier("signIn.start")   // for the UI tests
                    .padding(.top, 12)

                    #if DEBUG
                    // Debug builds say why a sign-in stopped (the simulator cannot finish one).
                    if let detail = auth.signInDetail {
                        Text(detail).font(.caption2).foregroundStyle(.secondary)
                            .accessibilityIdentifier("signIn.detail")
                    }
                    #endif

                    Link("Forgot your details?", destination: AuthRepository.forgotDetailsURL)
                        .font(.footnote)
                        .padding(.top, 8)
                }
                .padding(24)
            }
            .navigationTitle("Sign in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) }
            }
            .onChange(of: auth.state.loggedIn) { signedIn in if signedIn { onDone() } }
        }
    }
}
