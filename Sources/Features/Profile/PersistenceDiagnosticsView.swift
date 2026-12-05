import SwiftUI
import SwiftData

/// Read-only inspection of the active SwiftData context and its persistent store.
/// This view deliberately performs fetchCount only; it never inserts, updates,
/// deletes, migrates, or repairs user records.
struct PersistenceDiagnosticsView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var results: [DiagnosticRow] = []
    @State private var isChecking = false
    @State private var checkedAt: Date?
    @State private var storeLocations: [String] = []

    private struct DiagnosticRow: Identifiable {
        let name: String
        let count: Int?
        let error: String?
        var id: String { name }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("READ-ONLY DIAGNOSTIK")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.6)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("Lagringskontroll")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Kontrollen läser endast antal poster i den aktiva SwiftData-lagringen. Inga poster ändras eller tas bort.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }

                    Button(action: runCheck) {
                        HStack {
                            if isChecking { ProgressView().tint(WatchlistColor.background) }
                            Label(isChecking ? "Kontrollerar…" : "Kontrollera lagringen",
                                  systemImage: "waveform.path.ecg")
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(WatchlistColor.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled(isChecking)

                    if let checkedAt {
                        Text("Senast kontrollerad: " + checkedAt.formatted(date: .abbreviated, time: .standard))
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(results) { row in
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(WatchlistColor.primaryText)
                                    if let error = row.error {
                                        Text(error)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.red)
                                            .textSelection(.enabled)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(row.count.map(String.init) ?? "FEL")
                                    .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(row.error == nil ? WatchlistColor.accent : .red)
                            }
                            .padding(.vertical, 11)
                            if row.id != results.last?.id {
                                Divider().overlay(WatchlistColor.hairline)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("AKTIV LAGRING")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(WatchlistColor.accent)
                        if storeLocations.isEmpty {
                            Text("Tryck på Kontrollera lagringen för att läsa lagringsinformationen.")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        } else {
                            ForEach(Array(storeLocations.enumerated()), id: \.offset) { index, location in
                                Text("Lagring \(index + 1): " + location)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                                    .textSelection(.enabled)
                            }
                        }
                        Text("Appversion: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "okänd") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "okänd"))")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(20)
            }
        }
        .navigationTitle("Lagringsdiagnostik")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: runCheck)
    }

    private func runCheck() {
        guard !isChecking else { return }
        isChecking = true
        let context = modelContext
        Task { @MainActor in
            var rows: [DiagnosticRow] = []
            rows.append(check("Bibliotek · LibraryEntry") { try context.fetchCount(FetchDescriptor<LibraryEntry>()) })
            rows.append(check("Avsnittsprogress · EpisodeProgress") { try context.fetchCount(FetchDescriptor<EpisodeProgress>()) })
            rows.append(check("Avsnittshistorik · EpisodeWatchEvent") { try context.fetchCount(FetchDescriptor<EpisodeWatchEvent>()) })
            rows.append(check("Filmhistorik · MovieWatchEvent") { try context.fetchCount(FetchDescriptor<MovieWatchEvent>()) })
            rows.append(check("Importerade betyg · ImportedWorkRating") { try context.fetchCount(FetchDescriptor<ImportedWorkRating>()) })
            rows.append(check("Egna listor · CustomList") { try context.fetchCount(FetchDescriptor<CustomList>()) })
            rows.append(check("Listinnehåll · CustomListItem") { try context.fetchCount(FetchDescriptor<CustomListItem>()) })
            rows.append(check("Premiärpåminnelser · PremiereReminder") { try context.fetchCount(FetchDescriptor<PremiereReminder>()) })
            results = rows
            storeLocations = context.container.configurations.map { $0.url.standardizedFileURL.path }
            checkedAt = .now
            isChecking = false
        }
    }

    private func check(_ name: String, operation: () throws -> Int) -> DiagnosticRow {
        do {
            return DiagnosticRow(name: name, count: try operation(), error: nil)
        } catch {
            let nsError = error as NSError
            return DiagnosticRow(
                name: name,
                count: nil,
                error: "\(nsError.localizedDescription) [\(nsError.domain), kod \(nsError.code)]"
            )
        }
    }
}
