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
                        Text("ANSLUT DIN FILMKATALOG")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("TMDB")
                            .font(.system(size: 30, weight: .bold, design: .serif))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Anslut Watchlist till The Movie Database för att söka bland filmer och serier, visa affischer, läsa beskrivningar och hämta säsonger och avsnitt.")
                            .font(.system(size: 13))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(4)
                    }

                    HStack(spacing: 12) {
                        Image(systemName: isVerified ? "checkmark.seal.fill" : (isConfigured ? "exclamationmark.circle" : "link"))
                            .font(.system(size: 19))
                            .foregroundStyle(isConfigured ? WatchlistColor.accent : WatchlistColor.secondaryText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(isVerified ? "TMDB-anslutningen är verifierad" : (isConfigured ? "Token finns sparad – ej verifierad" : "Ingen anslutning ännu"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                            Text(isVerified ? "TMDB har godkänt token på den här enheten." : (isConfigured ? "En token finns i nyckelringen, men anslutningen har ännu inte testats." : "Lägg till en läsbehörig API-token för att aktivera katalogen."))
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
                        Text("API-ÅTKOMSTTOKEN")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(WatchlistColor.mutedText)
                        SecureField("Klistra in din TMDB-token", text: $token)
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13))
                            .padding(14)
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchlistColor.hairline, lineWidth: 1))
                        Text("Token lagras i iOS-nyckelringen på enheten. Den bäddas inte in i appens kod eller skickas till Watchlists servrar.")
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
                            Text("Koppla från TMDB")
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
                        Text("Så skaffar du en token")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Skapa ett kostnadsfritt konto hos TMDB och skapa en API Read Access Token under inställningarna för API. Det är den långa Bearer-tokenen som ska klistras in här – inte API-nyckeln.")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Link("Öppna TMDB", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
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
        .toolbar(.visible, for: .navigationBar)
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
                    feedback = "TMDB godkände token, men den kunde inte sparas i nyckelringen."
                    feedbackIsError = true
                    isCheckingToken = false
                    return
                }
                token = ""
                isConfigured = true
                isVerified = true
                feedback = "Anslutningen är verifierad och token är sparad."
                feedbackIsError = false
            } catch {
                feedback = "Anslutningen kunde inte verifieras: \\(error.localizedDescription)"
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
                feedback = "TMDB svarar och den sparade token är giltig."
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
            feedback = "Token kunde inte tas bort."
            feedbackIsError = true
            return
        }
        isConfigured = false
        isVerified = false
        token = ""
        feedback = "TMDB är frånkopplat."
        feedbackIsError = false
    }
}
