import SwiftUI

struct TMDBSettingsView: View {
    @State private var token = ""
    @State private var isConfigured = false
    @State private var isVerified = false
    @State private var feedback: String?
    @State private var feedbackIsError = false
    @State private var isCheckingToken = false

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("CONNECT YOUR MOVIE CATALOG")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("TMDB")
                            .font(.system(size: 30, weight: .bold, design: .serif))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Connect Watchlist to The Movie Database to search movies and series, view posters and descriptions, and load seasons and episodes.")
                            .font(.system(size: 13))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(4)
                    }

                    HStack(spacing: 12) {
                        Image(systemName: isVerified ? "checkmark.seal.fill" : (isConfigured ? "exclamationmark.circle" : "link"))
                            .font(.system(size: 19))
                            .foregroundStyle(isConfigured ? WatchlistColor.accent : WatchlistColor.secondaryText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(isVerified ? "TMDB connection verified" : (isConfigured ? "Token finns sparad – ej verifierad" : "Not connected yet"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                            Text(isVerified ? "TMDB has approved the token on this device." : (isConfigured ? "A token is stored in Keychain, but the connection hasn't been tested yet." : "Add a read-access API token to enable the catalog."))
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        }
                        Spacer()
                    }
                    .padding(15)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))

                    if isConfigured {
                        Button(action: verifySavedToken) {
                            HStack(spacing: 8) {
                                if isCheckingToken { ProgressView().tint(WatchlistColor.accent) }
                                Text(isCheckingToken ? "Kontrollerar sparad token…" : "Testa sparad anslutning")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(isCheckingToken)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("API ACCESS TOKEN")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(WatchlistColor.mutedText)
                        SecureField("Paste your TMDB token", text: $token)
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13))
                            .padding(14)
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchlistColor.hairline, lineWidth: 1))
                        Text("The token is stored in the device's iOS Keychain. It isn't embedded in the app's code or sent to Watchlist's servers.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.mutedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: saveToken) {
                        HStack(spacing: 8) {
                            if isCheckingToken {
                                ProgressView().tint(WatchlistColor.background)
                            }
                            Text(isCheckingToken ? "Kontrollerar token…" : "Spara och anslut")
                        }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(WatchlistColor.background)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isCheckingToken)

                    if isConfigured {
                        Button(role: .destructive, action: removeToken) {
                            Text("Disconnect TMDB")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }

                    if let feedback {
                        Text(feedback)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(feedbackIsError ? Color.red : WatchlistColor.accent)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("How to get a token")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Create a free TMDB account and generate an API Read Access Token in the API settings. Paste the long Bearer token here—not the API key.")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Link("Open TMDB", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                            .font(.system(size: 12, weight: .semibold))
                            .tint(WatchlistColor.accent)
                    }
                    .padding(15)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(20)
            }
        }
        .navigationTitle("TMDB")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isConfigured = TMDBConfiguration.isConfigured }
    }

    private func saveToken() {
        let candidate = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !isCheckingToken else { return }
        isCheckingToken = true
        feedback = nil

        Task {
            do {
                // Verify the token against TMDB before replacing a working
                // credential in the Keychain.
                try await TMDBClient(accessToken: candidate).validateAccessToken()
                guard TMDBTokenStore.save(candidate) else {
                    feedback = "TMDB approved the token, but it couldn't be saved to Keychain."
                    feedbackIsError = true
                    isCheckingToken = false
                    return
                }
                token = ""
                isConfigured = true
                isVerified = true
                feedback = "Connection verified and token saved."
                feedbackIsError = false
            } catch {
                feedback = "Couldn't verify the connection: \\(error.localizedDescription)"
                feedbackIsError = true
            }
            isCheckingToken = false
        }
    }

    private func verifySavedToken() {
        guard isConfigured, !isCheckingToken else { return }
        isCheckingToken = true
        feedback = nil
        Task {
            do {
                try await TMDBConfiguration.makeClient().validateAccessToken()
                isVerified = true
                feedback = "TMDB is responding and the saved token is valid."
                feedbackIsError = false
            } catch {
                isVerified = false
                feedback = "TMDB-anslutningen misslyckades: " + error.localizedDescription
                feedbackIsError = true
            }
            isCheckingToken = false
        }
    }

    private func removeToken() {
        guard TMDBTokenStore.delete() else {
            feedback = "Couldn't remove the token."
            feedbackIsError = true
            return
        }
        isConfigured = false
        isVerified = false
        token = ""
        feedback = "TMDB is disconnected."
        feedbackIsError = false
    }
}
