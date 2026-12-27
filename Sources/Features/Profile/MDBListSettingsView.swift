import SwiftUI

struct MDBListSettingsView: View {
    @State private var apiKey = ""
    @State private var isConfigured = false
    @State private var feedback: String?
    @State private var isTestingConnection = false
    @State private var connectionResult: String?

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("RATINGS FROM MULTIPLE SOURCES")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("MDBList")
                            .font(.system(size: 29, weight: .bold, design: .serif))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Fetch separate ratings from IMDb, TMDB, Trakt, Letterboxd, Metacritic, and Rotten Tomatoes where available.")
                            .font(.system(size: 13))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(4)
                    }

                    HStack(spacing: 12) {
                        Image(systemName: isConfigured ? "checkmark.seal.fill" : "star.leadinghalf.filled")
                            .foregroundStyle(isConfigured ? WatchlistColor.accent : WatchlistColor.secondaryText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(isConfigured ? "API key saved" : "MDBList is not connected")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                            Text(isConfigured ? "The key is stored securely on this device." : "Connect your account to try external ratings.")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        }
                        Spacer()
                    }
                    .padding(15)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 9) {
                        Text("MDBLIST API-NYCKEL")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(WatchlistColor.mutedText)
                        SecureField("Klistra in din API-nyckel", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13))
                            .padding(14)
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchlistColor.hairline, lineWidth: 1))
                        Text("The key is stored in the iOS Keychain and sent only to MDBList when ratings are fetched.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.mutedText)
                    }

                    Button(action: saveKey) {
                        Text("Save API Key")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(WatchlistColor.background)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if isConfigured {
                        Button(action: testConnection) {
                            HStack(spacing: 8) {
                                if isTestingConnection {
                                    ProgressView().tint(WatchlistColor.accent)
                                } else {
                                    Image(systemName: "network")
                                }
                                Text(isTestingConnection ? "Kontrollerar API-nyckel…" : "Kontrollera API-nyckel")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(isTestingConnection)

                        if let connectionResult {
                            Text(connectionResult)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(WatchlistColor.accent)
                        }
                    }

                    if isConfigured {
                        Button(role: .destructive, action: removeKey) {
                            Text("Disconnect MDBList")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }

                    if let feedback {
                        Text(feedback)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(WatchlistColor.accent)
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        Text("How to find your key")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Create a free MDBList account. Open Preferences and select API to create or copy your key.")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                        Link("Öppna MDBList API-inställningar", destination: URL(string: "https://mdblist.com/preferences/#api")!)
                            .font(.system(size: 12, weight: .semibold))
                            .tint(WatchlistColor.accent)
                    }
                    .padding(15)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))

                    Text("Test version: this personal API key is intended for your own testing. A public app integration should use MDBList's OAuth flow.")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.mutedText)
                }
                .padding(20)
            }
        }
        .navigationTitle("MDBList")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { isConfigured = MDBListConfiguration.isConfigured }
    }

    private func saveKey() {
        guard MDBListKeyStore.save(apiKey) else {
            feedback = "Nyckeln kunde inte sparas i iOS-nyckelringen."
            return
        }
        apiKey = ""
        isConfigured = true
        feedback = "API key saved. Open a movie or TV show to fetch ratings."
    }

    private func testConnection() {
        guard MDBListConfiguration.isConfigured, !isTestingConnection else { return }
        isTestingConnection = true
        connectionResult = nil

        Task {
            defer { isTestingConnection = false }
            do {
                try await MDBListConfiguration.makeClient().validateAPIKey()
                connectionResult = "API key accepted. The MDBList account is reachable. Rating lookups are tested separately on the title page."
            } catch {
                connectionResult = "API-kontrollen misslyckades: \(error.localizedDescription)"
            }
        }
    }

    private func removeKey() {
        guard MDBListKeyStore.delete() else {
            feedback = "Nyckeln kunde inte tas bort."
            return
        }
        isConfigured = false
        apiKey = ""
        feedback = "MDBList is disconnected."
    }
}
