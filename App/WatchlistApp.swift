import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import Nuke
import os

/// Lightweight startup timing visible in the device console and Instruments.
enum WatchlistPerformanceLog {
    static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Watchlist",
        category: "Performance"
    )

    static func mark(_ event: String) {
        logger.notice("\(event, privacy: .public) uptime=\(ProcessInfo.processInfo.systemUptime)")
    }

    static func measure(_ event: String, since start: TimeInterval) {
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        logger.notice("\(event, privacy: .public) duration=\(String(format: "%.3f", elapsed), privacy: .public)s")
    }
}

@main
struct WatchlistApp: App {
    private let watchlistContainer: ModelContainer?
    private let persistenceError: String?

    init() {
        let startupStart = ProcessInfo.processInfo.systemUptime
        WatchlistPerformanceLog.mark("startup.app_init.begin")
        let imageConfiguration = ImagePipeline.Configuration.withDataCache(
            name: "watchlist-artwork",
            sizeLimit: 250 * 1024 * 1024
        )
        imageConfiguration.dataLoadingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageDecodingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageProcessingQueue.maxConcurrentOperationCount = 2
        ImagePipeline.shared = ImagePipeline(configuration: imageConfiguration)
        WatchlistPerformanceLog.mark("startup.image_pipeline.ready")

        do {
            let databaseStart = ProcessInfo.processInfo.systemUptime
            WatchlistPerformanceLog.mark("startup.model_container.begin")
            watchlistContainer = try WatchlistPersistence.makeContainer()
            WatchlistPerformanceLog.measure("startup.model_container.complete", since: databaseStart)
            WatchlistPerformanceLog.measure("startup.app_init.complete", since: startupStart)
            persistenceError = nil
        } catch {
            WatchlistPerformanceLog.mark("startup.model_container.failed")
            WatchlistPerformanceLog.measure("startup.app_init.failed", since: startupStart)
            // Never create a replacement store when an older store may contain data.
            watchlistContainer = nil
            persistenceError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            PersistenceBootstrapView(
                initialContainer: watchlistContainer,
                initialError: persistenceError
            )
            .preferredColorScheme(.dark)
        }
    }
}

@MainActor
private struct PersistenceBootstrapView: View {
    @State private var activeContainer: ModelContainer?
    @State private var persistenceError: String?

    init(initialContainer: ModelContainer?, initialError: String?) {
        _activeContainer = State(initialValue: initialContainer)
        _persistenceError = State(initialValue: initialError)
    }

    var body: some View {
        Group {
            if let activeContainer {
                AppRootView()
                    .modelContainer(activeContainer)
            } else {
                PersistenceRecoveryView(
                    message: persistenceError ?? "Okänt lagringsfel.",
                    onMigrationComplete: { container in
                        activeContainer = container
                        persistenceError = nil
                    }
                )
            }
        }
    }
}

@MainActor
private struct PersistenceRecoveryView: View {
    let message: String
    let onMigrationComplete: (ModelContainer) -> Void

    @State private var backupDocument = WatchlistBackupDocument(data: Data())
    @State private var isExporting = false
    @State private var isMigrating = false
    @State private var statusMessage: String?

    private var applicationSupportDirectory: URL? {
        try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
    }

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.045, blue: 0.065)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.orange)

                    Text("Watchlist kunde inte öppnas")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)

                    Text("Watchlist kunde inte öppna sin databas och har därför stoppat starten för att undvika att visa ett tomt bibliotek eller riskera dina uppgifter. Kontrollera felinformationen nedan innan du försöker återställa biblioteket.")
                        .font(.system(size: 15))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.78))

                    VStack(spacing: 10) {
                        Button(action: exportLegacyBackup) {
                            Label("Exportera säkerhetskopia", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .disabled(isMigrating)

                        Button(action: migrateLegacyStore) {
                            HStack {
                                if isMigrating {
                                    ProgressView()
                                        .tint(.black)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                                Text(isMigrating ? "Migrerar biblioteket…" : "Återställ biblioteket")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(isMigrating)
                    }

                    Text("Migreringen läser den gamla databasen skrivskyddat, kopierar uppgifterna till Watchlists privata lagring och verifierar resultatet innan appen öppnas. Originaldatabasen raderas inte.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.62))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }

                    Text(message)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.42))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
                .padding(24)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
            }
        }
        .fileExporter(
            isPresented: $isExporting,
            document: backupDocument,
            contentType: .json,
            defaultFilename: "Watchlist-backup",
            onCompletion: { result in
                if case .failure(let error) = result {
                    statusMessage = "Exporten kunde inte slutföras: \(error.localizedDescription)"
                }
            }
        )
    }

    private func exportLegacyBackup() {
        guard let directory = applicationSupportDirectory else {
            statusMessage = "Appens lagringskatalog kunde inte öppnas."
            return
        }

        do {
            let legacyURL = directory.appendingPathComponent(
                WatchlistPersistence.legacyDefaultStoreFileName
            )
            let backup = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)
            backupDocument = WatchlistBackupDocument(
                data: try WatchlistBackupService.encode(backup)
            )
            statusMessage = "Säkerhetskopian är klar att spara."
            isExporting = true
        } catch {
            statusMessage = "Säkerhetskopian kunde inte skapas: \(error.localizedDescription)"
        }
    }

    private func migrateLegacyStore() {
        guard let directory = applicationSupportDirectory else {
            statusMessage = "Appens lagringskatalog kunde inte öppnas."
            return
        }

        isMigrating = true
        statusMessage = nil

        Task {
            do {
                let container = try await LegacyWatchlistMigrationService.migrate(
                    applicationSupportDirectory: directory
                )
                isMigrating = false
                onMigrationComplete(container)
            } catch {
                isMigrating = false
                statusMessage = "Migreringen stoppades. Originaldatabasen är kvar och appen har inte markerat migreringen som klar. \(error.localizedDescription)"
            }
        }
    }
}
