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
    private static let fileQueue = DispatchQueue(label: "se.niklas.watchlist.performance-log")
    private static let maximumLogBytes = 1_000_000

    private static var logURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("watchlist-performance.log")
    }

    static func mark(_ event: String) {
        let line = "\(event) uptime=\(String(format: "%.3f", ProcessInfo.processInfo.systemUptime))"
        logger.notice("\(event, privacy: .public) uptime=\(ProcessInfo.processInfo.systemUptime)")
        append(line)
    }

    static func measure(_ event: String, since start: TimeInterval) {
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        let duration = String(format: "%.3f", elapsed)
        logger.notice("\(event, privacy: .public) duration=\(duration, privacy: .public)s")
        append("\(event) duration=\(duration)s")
    }

    private static func append(_ line: String) {
        fileQueue.async {
            guard let url = logURL else { return }
            let data = Data((line + "\n").utf8)
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if !FileManager.default.fileExists(atPath: url.path) {
                    FileManager.default.createFile(atPath: url.path, contents: data)
                    return
                }
                let existingSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if existingSize + data.count > maximumLogBytes {
                    let existingData = (try? Data(contentsOf: url)) ?? Data()
                    let combinedData = existingData + data
                    let tail = Data(combinedData.suffix(maximumLogBytes))
                    let completeLines: Data
                    if let firstNewline = tail.firstIndex(of: 0x0A) {
                        completeLines = Data(tail[tail.index(after: firstNewline)...])
                    } else {
                        completeLines = tail
                    }
                    try completeLines.write(to: url, options: .atomic)
                } else {
                    let handle = try FileHandle(forWritingTo: url)
                    defer { try? handle.close() }
                    try handle.seekToEnd()
                    try handle.write(contentsOf: data)
                }
            } catch {
                logger.error("Could not persist performance log: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func exportData() -> Data {
        fileQueue.sync {
            guard let url = logURL else { return Data() }
            return (try? Data(contentsOf: url)) ?? Data()
        }
    }
}

@main
struct WatchlistApp: App {
    private let watchlistContainer: ModelContainer?
    private let persistenceError: String?

    init() {
        PremiereNotificationService.installForegroundPresentation()
        let startupStart = ProcessInfo.processInfo.systemUptime
        WatchlistPerformanceLog.mark("startup.app_init.begin")
        var imageConfiguration = ImagePipeline.Configuration.withDataCache(
            name: "watchlist-artwork",
            sizeLimit: 250 * 1024 * 1024
        )
        // Bound decoded artwork memory independently of the on-disk image cache.
        let artworkMemoryCache = ImageCache(
            costLimit: 64 * 1024 * 1024,
            countLimit: 180
        )
        artworkMemoryCache.ttl = 5 * 60
        imageConfiguration.imageCache = artworkMemoryCache
        WatchlistPerformanceLog.mark("startup.image_memory_cache.configured costLimitMB=64 countLimit=180 ttlSeconds=300")
        imageConfiguration.dataLoadingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageDecodingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageProcessingQueue.maxConcurrentOperationCount = 2
        let imagePipelineStart = ProcessInfo.processInfo.systemUptime
        ImagePipeline.shared = ImagePipeline(configuration: imageConfiguration)
        WatchlistPerformanceLog.measure("startup.image_pipeline.ready", since: imagePipelineStart)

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
                    message: persistenceError ?? "Unknown storage error.",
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

                    Text("Watchlist Couldn’t Open")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)

                    Text("Watchlist couldn’t open its database, so startup has stopped to protect your library. Review the error details below before attempting to restore your data.")
                        .font(.system(size: 15))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.78))

                    VStack(spacing: 10) {
                        Button(action: exportLegacyBackup) {
                            Label("Export Backup", systemImage: "square.and.arrow.up")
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
                                Text(isMigrating ? "Migrating library…" : "Restore Library")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(isMigrating)
                    }

                    Text("Migration reads the previous database in read-only mode, copies its data into Watchlist’s private storage and verifies the result before the app opens. The original database is not deleted.")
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
                    statusMessage = "Export failed: \(error.localizedDescription)"
                }
            }
        )
    }

    private func exportLegacyBackup() {
        guard let directory = applicationSupportDirectory else {
            statusMessage = "The app’s storage directory could not be opened."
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
            statusMessage = "Backup is ready to save."
            isExporting = true
        } catch {
            statusMessage = "Couldn’t create backup: \(error.localizedDescription)"
        }
    }

    private func migrateLegacyStore() {
        guard let directory = applicationSupportDirectory else {
            statusMessage = "The app’s storage directory could not be opened."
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
                statusMessage = "Migration stopped. The original database is intact and the app has not marked migration as complete. \(error.localizedDescription)"
            }
        }
    }
}
