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
                        Text("BETYG FRÅN FLERA KÄLLOR")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("MDBList")
                            .font(.system(size: 29, weight: .bold, design: .serif))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Hämta separata betyg från IMDb, TMDB, Trakt, Letterboxd, Metacritic och Rotten Tomatoes där de finns tillgängliga.")
                            .font(.system(size: 13))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(4)
                    }

                    HStack(spacing: 12) {
                        Image(systemName: isConfigured ? "checkmark.seal.fill" : "star.leadinghalf.filled")
                            .foregroundStyle(isConfigured ? WatchlistColor.accent : WatchlistColor.secondaryText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(isConfigured ? "API-nyckel sparad" : "MDBList är inte anslutet")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                            Text(isConfigured ? "Nyckeln lagras säkert på den här enheten." : "Anslut ditt konto för att prova externa betyg.")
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
                        Text("Nyckeln sparas i iOS-nyckelringen och skickas endast till MDBList när betyg hämtas.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.mutedText)
                    }

                    Button(action: saveKey) {
                        Text("Spara API-nyckel")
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
                                Text(isTestingConnection ? "Testar anslutning…" : "Testa MDBList-anslutning")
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
                            Text("Koppla från MDBList")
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
                        Text("Så hittar du nyckeln")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Skapa ett kostnadsfritt konto på MDBList. Öppna Preferences och välj API för att skapa eller kopiera din nyckel.")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                        Link("Öppna MDBList API-inställningar", destination: URL(string: "https://mdblist.com/preferences/#api")!)
                            .font(.system(size: 12, weight: .semibold))
                            .tint(WatchlistColor.accent)
                    }
                    .padding(15)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))

                    Text("Testversion: den personliga API-nyckeln är avsedd för ditt eget test. En publik appintegration bör senare använda MDBLists OAuth-flöde.")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.mutedText)
                }
                .padding(20)
            }
        }
        .navigationTitle("MDBList")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isConfigured = MDBListConfiguration.isConfigured }
    }

    private func saveKey() {
        guard MDBListKeyStore.save(apiKey) else {
            feedback = "Nyckeln kunde inte sparas i iOS-nyckelringen."
            return
        }
        apiKey = ""
        isConfigured = true
        feedback = "API-nyckeln är sparad. Öppna en film eller serie för att hämta betyg."
    }

    private func testConnection() {
        guard MDBListConfiguration.isConfigured, !isTestingConnection else { return }
        isTestingConnection = true
        connectionResult = nil

        Task {
            defer { isTestingConnection = false }
            let sample = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")
            do {
                let ratings = try await MDBListConfiguration.makeClient().ratings(for: sample)
                connectionResult = "Anslutningen fungerar. API:t returnerade \(ratings.count) betygskällor för Fight Club."
            } catch {
                connectionResult = "Anslutningstestet misslyckades: \(error.localizedDescription)"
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
        feedback = "MDBList är frånkopplat."
    }
}
