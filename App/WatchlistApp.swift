import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import Nuke

@main
struct WatchlistApp: App {
    private let initialContainer: ModelContainer?
    private let initialError: String?
    private let migrationRequired: Bool

    init() {
        let imageConfiguration = ImagePipeline.Configuration.withDataCache(
            name: "watchlist-artwork",
            sizeLimit: 250 * 1024 * 1024
        )
        imageConfiguration.dataLoadingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageDecodingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageProcessingQueue.maxConcurrentOperationCount = 2
        ImagePipeline.shared = ImagePipeline(configuration: imageConfiguration)

        do {
            initialContainer = try WatchlistPersistence.makeContainer()
            initialError = nil
            migrationRequired = false
        } catch {
            initialContainer = nil
            initialError = error.localizedDescription
            migrationRequired = WatchlistPersistence.requiresLegacyMigration(for: error)
        }
    }

    var body: some Scene {
        WindowGroup {
            PersistenceBootstrapView(
                initialContainer: initialContainer,
                initialError: initialError,
                migrationRequired: migrationRequired
            )
            .preferredColorScheme(.dark)
        }
    }
}

@MainActor
private struct PersistenceBootstrapView: View {
    @State private var activeContainer: ModelContainer?
    @State private var persistenceError: String?
    let migrationRequired: Bool

    init(initialContainer: ModelContainer?, initialError: String?, migrationRequired: Bool) {
        _activeContainer = State(initialValue: initialContainer)
        _persistenceError = State(initialValue: initialError)
        self.migrationRequired = migrationRequired
    }

    var body: some View {
        Group {
            if let activeContainer {
                AppRootView()
                    .modelContainer(activeContainer)
            } else {
                PersistenceRecoveryView(
                    message: persistenceError ?? "The database could not be opened.",
                    migrationRequired: migrationRequired,
                    onMigrationComplete: { container in
                        activeContainer = container
                        persistenceError = nil
                    },
                    onError: { error in
                        persistenceError = error.localizedDescription
                    }
                )
            }
        }
    }
}

@MainActor
private struct PersistenceRecoveryView: View {
    let message: String
    let migrationRequired: Bool
    let onMigrationComplete: (ModelContainer) -> Void
    let onError: (Error) -> Void

    @State private var backupDocument = WatchlistBackupDocument(data: Data())
    @State private var isExporting = false
    @State private var isMigrating = false
    @State private var isCreatingBackup = false
    @State private var statusMessage: String?

    private var applicationSupportDirectory: URL? {
        try? WatchlistPersistence.applicationSupportDirectory()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.orange)

                    Text(migrationRequired ? "Protecting your Watchlist library" : "Watchlist could not open its database")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)

                    Text(message)
                        .font(.system(size: 14))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.78))
                        .textSelection(.enabled)

                    if migrationRequired {
                        Text("The existing database is kept untouched. Watchlist will open only after the library has been copied to its private storage and every record has been verified.")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.68))
                            .multilineTextAlignment(.center)

                        Button(action: exportLegacyBackup) {
                            HStack {
                                if isCreatingBackup {
                                    ProgressView().tint(.orange)
                                } else {
                                    Image(systemName: "square.and.arrow.up")
                                }
                                Text(isCreatingBackup ? "Preparing backup…" : "Export a backup first")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .disabled(isMigrating || isCreatingBackup)

                        Button(action: migrateLegacyStore) {
                            HStack {
                                if isMigrating {
                                    ProgressView().tint(.black)
                                }
                                Text(isMigrating ? "Migrating and verifying…" : "Migrate existing library")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(isMigrating || isCreatingBackup)
                    } else {
                        Button("Try opening the database again", action: retryOpening)
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding(24)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.065).ignoresSafeArea())
            .navigationTitle("Database recovery")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: backupDocument,
            contentType: .json,
            defaultFilename: "Watchlist-backup"
        ) { result in
            if case .failure(let error) = result {
                statusMessage = "Backup export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportLegacyBackup() {
        guard let directory = applicationSupportDirectory else {
            statusMessage = "The app storage directory could not be accessed."
            return
        }

        isCreatingBackup = true
        statusMessage = nil
        Task {
            do {
                let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: directory)
                let backup = try await LegacyWatchlistStoreReader.makeBackupOffMainActor(from: legacyURL)
                let data = try WatchlistBackupService.encode(backup)
                backupDocument = WatchlistBackupDocument(data: data)
                isCreatingBackup = false
                isExporting = true
            } catch {
                isCreatingBackup = false
                statusMessage = "The backup could not be created: \(error.localizedDescription)"
            }
        }
    }

    private func migrateLegacyStore() {
        guard let directory = applicationSupportDirectory else {
            statusMessage = "The app storage directory could not be accessed."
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
                statusMessage = "Migration stopped. The original database has not been deleted and migration is not marked complete. \(error.localizedDescription)"
            }
        }
    }

    private func retryOpening() {
        do {
            onMigrationComplete(try WatchlistPersistence.makeContainer())
        } catch {
            onError(error)
        }
    }
}
