import CryptoKit
import Foundation
import SwiftData

/// Owns Watchlist's private on-device database and protects library data during startup and migration.
enum WatchlistPersistence {
    static let storeDirectoryName = "Watchlist"
    static let storeFileName = "Watchlist.store"
    static let legacyDefaultStoreFileName = "default.store"
    static let migrationMarkerFileName = ".watchlist-migration-complete"
    static let installationMarkerFileName = ".watchlist-installation"
    static let migrationAttemptMarkerFileName = ".watchlist-migration-in-progress"

    private struct MigrationManifest: Codable {
        let manifestVersion: Int
        let sourceFileName: String
        let sourceSHA256: String
        let completedAt: Date
        static let currentVersion = 1
    }

    private struct MigrationAttemptManifest: Codable {
        let manifestVersion: Int
        let sourceFileName: String
        let sourceSHA256: String
        let startedAt: Date
        static let currentVersion = 1
    }

    private struct InstallationManifest: Codable {
        let manifestVersion: Int
        let storeIdentity: UUID
        let schemaMajorVersion: Int
        let createdAt: Date
        static let currentVersion = 1
    }

    static func requiresLegacyMigration(for error: Error) -> Bool {
        guard let startupError = error as? PersistenceStartupError else { return false }
        if case .legacyStoreRequiresMigration = startupError {
            return true
        }
        return false
    }

    enum PersistenceStartupError: LocalizedError {
        case legacyStoreRequiresMigration(URL)
        case migrationManifestInvalid(URL)
        case installationEvidenceMissing(URL)
        case installationEvidenceInvalid(URL)
        case databaseMissing(URL)
        case existingDestinationRequiresRecovery(URL)

        var errorDescription: String? {
            switch self {
            case .legacyStoreRequiresMigration(let url):
                return "An existing Watchlist database was found at \(url.path). It has not been changed. Watchlist will not open a new empty database until the existing library has been migrated and verified."
            case .migrationManifestInvalid(let url):
                return "The previous migration record does not match the existing Watchlist database at \(url.path). The original database has not been changed. Recovery is required before Watchlist can open its private database."
            case .installationEvidenceMissing(let url):
                return "Watchlist has evidence of a previous installation, but its database or installation receipt is missing at \(url.path). Startup is blocked to protect your library."
            case .installationEvidenceInvalid(let url):
                return "The installation marker and database receipt do not agree at \(url.path). Startup is blocked to protect your library."
            case .databaseMissing(let url):
                return "The installation marker exists, but the Watchlist database is missing at \(url.path). Startup is blocked; a new empty library will not be created."
            case .existingDestinationRequiresRecovery(let url):
                return "An existing private Watchlist database was found at \(url.path), but no verified in-progress migration record proves it is a disposable partial destination. It has been preserved. Recovery is required before migration can continue."
            }
        }
    }

    static func applicationSupportDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    static func storeURL(applicationSupportDirectory: URL) -> URL {
        applicationSupportDirectory.appendingPathComponent(storeDirectoryName, isDirectory: true).appendingPathComponent(storeFileName)
    }

    static func legacyStoreURL(applicationSupportDirectory: URL) -> URL {
        applicationSupportDirectory.appendingPathComponent(legacyDefaultStoreFileName)
    }

    private static func storeArtifactsExist(at storeURL: URL) -> Bool {
        ["", "-wal", "-shm", "-journal"].contains { suffix in
            FileManager.default.fileExists(atPath: storeURL.path + suffix)
        }
    }

    static func makeContainer(applicationSupportDirectory: URL? = nil) throws -> ModelContainer {
        let support = try applicationSupportDirectory ?? self.applicationSupportDirectory()
        let privateStoreURL = storeURL(applicationSupportDirectory: support)
        let legacyURL = legacyStoreURL(applicationSupportDirectory: support)
        let installationURL = support.appendingPathComponent(installationMarkerFileName)
        let migrationURL = support.appendingPathComponent(migrationMarkerFileName)
        let fileManager = FileManager.default
        let hasPrivateStore = fileManager.fileExists(atPath: privateStoreURL.path)
        let hasPrivateStoreArtifacts = storeArtifactsExist(at: privateStoreURL)
        let hasInstallationMarker = fileManager.fileExists(atPath: installationURL.path)
        let hasLegacyStore = storeArtifactsExist(at: legacyURL)

        // Older Watchlist releases wrote a plain-text completion marker after
        // verifying the private-store copy. Upgrade that established evidence to
        // the fingerprinted manifest without re-importing or replacing user data.
        if hasLegacyStore,
           hasPrivateStore,
           fileManager.fileExists(atPath: migrationURL.path),
           let oldMarkerData = try? Data(contentsOf: migrationURL),
           String(data: oldMarkerData, encoding: .utf8) == "Watchlist legacy migration verified" {
            try markMigrationComplete(
                applicationSupportDirectory: support,
                sourceSHA256: try sha256(ofStoreAt: legacyURL)
            )
        }

        if hasLegacyStore {
            guard fileManager.fileExists(atPath: migrationURL.path), hasPrivateStore else {
                throw PersistenceStartupError.legacyStoreRequiresMigration(legacyURL)
            }
            do {
                let data = try Data(contentsOf: migrationURL)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let manifest = try decoder.decode(MigrationManifest.self, from: data)
                guard manifest.manifestVersion == MigrationManifest.currentVersion,
                      manifest.sourceFileName == legacyURL.lastPathComponent,
                      manifest.sourceSHA256 == (try sha256(ofStoreAt: legacyURL)) else {
                    throw PersistenceStartupError.migrationManifestInvalid(legacyURL)
                }
            } catch let error as PersistenceStartupError {
                throw error
            } catch {
                throw PersistenceStartupError.migrationManifestInvalid(legacyURL)
            }
        }

        if hasInstallationMarker && !hasPrivateStore {
            throw PersistenceStartupError.databaseMissing(privateStoreURL)
        }

        if hasPrivateStoreArtifacts && !hasPrivateStore {
            throw PersistenceStartupError.existingDestinationRequiresRecovery(privateStoreURL)
        }

        if hasPrivateStore {
            let container = try makePrivateContainer(applicationSupportDirectory: support)
            if hasInstallationMarker {
                try validateInstallationEvidence(in: container, markerURL: installationURL, storeURL: privateStoreURL)
            } else {
                let context = ModelContext(container)
                let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
                if receipts.isEmpty {
                    // Upgrade a pre-receipt private store already used by Watchlist.
                    // Opening the complete versioned schema and successfully fetching
                    // its records is required before writing any installation evidence.
                    _ = try context.fetch(FetchDescriptor<LibraryEntry>())
                    _ = try context.fetch(FetchDescriptor<EpisodeProgress>())
                    _ = try context.fetch(FetchDescriptor<CachedNextEpisode>())
                    _ = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
                    _ = try context.fetch(FetchDescriptor<MovieWatchEvent>())
                    _ = try context.fetch(FetchDescriptor<ImportedWorkRating>())
                    _ = try context.fetch(FetchDescriptor<PremiereReminder>())
                    _ = try context.fetch(FetchDescriptor<CustomList>())
                    _ = try context.fetch(FetchDescriptor<CustomListItem>())
                    let identity = UUID()
                    try writeReceipt(identity: identity, into: container)
                    try writeInstallationMarker(identity: identity, to: installationURL)
                } else {
                    // A crash can occur after the durable in-store receipt is saved
                    // but before its matching filesystem marker is written.
                    try recoverInstallationMarkerIfPossible(
                        in: container,
                        markerURL: installationURL,
                        storeURL: privateStoreURL
                    )
                }
            }
            return container
        }

        guard !hasInstallationMarker, !hasLegacyStore else {
            throw PersistenceStartupError.installationEvidenceMissing(privateStoreURL)
        }

        // A truly fresh install is the only path allowed to create an empty store.
        let container = try makePrivateContainer(applicationSupportDirectory: support)
        let identity = UUID()
        try writeReceipt(identity: identity, into: container)
        try writeInstallationMarker(identity: identity, to: installationURL)
        return container
    }

    private static func recoverInstallationMarkerIfPossible(
        in container: ModelContainer,
        markerURL: URL,
        storeURL: URL
    ) throws {
        do {
            let context = ModelContext(container)
            let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
            guard receipts.count == 1,
                  receipts[0].key == "watchlist-private-store",
                  receipts[0].schemaMajorVersion == 2 else {
                throw PersistenceStartupError.installationEvidenceMissing(storeURL)
            }
            try writeInstallationMarker(identity: receipts[0].storeIdentity, to: markerURL)
        } catch let error as PersistenceStartupError {
            throw error
        } catch {
            throw PersistenceStartupError.installationEvidenceInvalid(storeURL)
        }
    }

    private static func validateInstallationEvidence(in container: ModelContainer, markerURL: URL, storeURL: URL) throws {
        guard FileManager.default.fileExists(atPath: markerURL.path) else {
            throw PersistenceStartupError.installationEvidenceMissing(storeURL)
        }
        do {
            let data = try Data(contentsOf: markerURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let manifest = try decoder.decode(InstallationManifest.self, from: data)
            let context = ModelContext(container)
            let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
            guard manifest.manifestVersion == InstallationManifest.currentVersion,
                  manifest.schemaMajorVersion == 2,
                  receipts.count == 1,
                  receipts[0].key == "watchlist-private-store",
                  receipts[0].storeIdentity == manifest.storeIdentity,
                  receipts[0].schemaMajorVersion == manifest.schemaMajorVersion else {
                throw PersistenceStartupError.installationEvidenceInvalid(storeURL)
            }
        } catch let error as PersistenceStartupError {
            throw error
        } catch {
            throw PersistenceStartupError.installationEvidenceInvalid(storeURL)
        }
    }

    private static func writeReceipt(identity: UUID, into container: ModelContainer, sourceFingerprint: String? = nil) throws {
        let context = ModelContext(container)
        let existing = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        guard existing.isEmpty else {
            throw PersistenceStartupError.installationEvidenceInvalid(storeURL(applicationSupportDirectory: try applicationSupportDirectory()))
        }
        context.insert(WatchlistInstallationReceipt(
            storeIdentity: identity,
            schemaMajorVersion: 2,
            migrationSourceFingerprint: sourceFingerprint
        ))
        try context.save()
    }

    private static func writeInstallationMarker(identity: UUID, to markerURL: URL) throws {
        let manifest = InstallationManifest(
            manifestVersion: InstallationManifest.currentVersion,
            storeIdentity: identity,
            schemaMajorVersion: 2,
            createdAt: .now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: markerURL, options: .atomic)
    }

    /// Records explicit ownership of a destination before creating or replacing it.
    /// An existing private store without this attempt record is never treated as disposable.
    static func prepareMigrationAttempt(applicationSupportDirectory: URL, sourceSHA256: String) throws {
        let privateURL = storeURL(applicationSupportDirectory: applicationSupportDirectory)
        let attemptURL = applicationSupportDirectory.appendingPathComponent(migrationAttemptMarkerFileName)
        let hasPrivateStore = storeArtifactsExist(at: privateURL)

        if hasPrivateStore {
            guard FileManager.default.fileExists(atPath: attemptURL.path) else {
                throw PersistenceStartupError.existingDestinationRequiresRecovery(privateURL)
            }
            do {
                let data = try Data(contentsOf: attemptURL)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let attempt = try decoder.decode(MigrationAttemptManifest.self, from: data)
                guard attempt.manifestVersion == MigrationAttemptManifest.currentVersion,
                      attempt.sourceFileName == legacyDefaultStoreFileName,
                      attempt.sourceSHA256 == sourceSHA256 else {
                    throw PersistenceStartupError.existingDestinationRequiresRecovery(privateURL)
                }
            } catch let error as PersistenceStartupError {
                throw error
            } catch {
                throw PersistenceStartupError.existingDestinationRequiresRecovery(privateURL)
            }
            return
        }

        let attempt = MigrationAttemptManifest(
            manifestVersion: MigrationAttemptManifest.currentVersion,
            sourceFileName: legacyDefaultStoreFileName,
            sourceSHA256: sourceSHA256,
            startedAt: .now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(attempt).write(to: attemptURL, options: .atomic)
    }

    /// Rebuilds only a destination explicitly claimed by a matching migration attempt.
    static func makeMigrationDestinationContainer(applicationSupportDirectory: URL, sourceSHA256: String) throws -> ModelContainer {
        try prepareMigrationAttempt(applicationSupportDirectory: applicationSupportDirectory, sourceSHA256: sourceSHA256)
        let directory = applicationSupportDirectory.appendingPathComponent(storeDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for fileName in [storeFileName, storeFileName + "-wal", storeFileName + "-shm", storeFileName + "-journal"] {
            let fileURL = directory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        }
        return try makePrivateContainer(applicationSupportDirectory: applicationSupportDirectory)
    }

    static func markMigrationComplete(applicationSupportDirectory: URL, sourceSHA256: String) throws {
        let legacyURL = legacyStoreURL(applicationSupportDirectory: applicationSupportDirectory)
        let privateURL = storeURL(applicationSupportDirectory: applicationSupportDirectory)
        let container = try makePrivateContainer(applicationSupportDirectory: applicationSupportDirectory)
        let context = ModelContext(container)
        let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        let identity: UUID
        if let receipt = receipts.first {
            guard receipts.count == 1,
                  receipt.key == "watchlist-private-store",
                  receipt.schemaMajorVersion == 2 else {
                throw PersistenceStartupError.installationEvidenceInvalid(privateURL)
            }
            identity = receipt.storeIdentity
        } else {
            identity = UUID()
            try writeReceipt(identity: identity, into: container, sourceFingerprint: sourceSHA256)
        }

        let manifest = MigrationManifest(
            manifestVersion: MigrationManifest.currentVersion,
            sourceFileName: legacyURL.lastPathComponent,
            sourceSHA256: sourceSHA256,
            completedAt: .now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Write installation evidence first. The migration-complete marker is the
        // commit point: if the app stops before it is written, startup must offer
        // migration recovery rather than treating the private store as complete.
        try writeInstallationMarker(
            identity: identity,
            to: applicationSupportDirectory.appendingPathComponent(installationMarkerFileName)
        )
        try encoder.encode(manifest).write(
            to: applicationSupportDirectory.appendingPathComponent(migrationMarkerFileName),
            options: .atomic
        )
        let attemptURL = applicationSupportDirectory.appendingPathComponent(migrationAttemptMarkerFileName)
        if FileManager.default.fileExists(atPath: attemptURL.path) {
            try FileManager.default.removeItem(at: attemptURL)
        }
    }

    static func sha256(ofStoreAt storeURL: URL) throws -> String {
        let fileManager = FileManager.default
        let persistentFiles = [storeURL, URL(fileURLWithPath: storeURL.path + "-wal"), URL(fileURLWithPath: storeURL.path + "-journal")]
        var hasher = SHA256()
        for fileURL in persistentFiles {
            hasher.update(data: Data((fileURL.lastPathComponent + "\0").utf8))
            guard fileManager.fileExists(atPath: fileURL.path) else {
                hasher.update(data: Data([0]))
                continue
            }
            hasher.update(data: Data([1]))
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            while true {
                guard let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty else { break }
                hasher.update(data: chunk)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func makePrivateContainer(applicationSupportDirectory: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: WatchlistSchemaV2.self)

        let directory = applicationSupportDirectory.appendingPathComponent(storeDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(
            "WatchlistStore",
            schema: schema,
            url: storeURL(applicationSupportDirectory: applicationSupportDirectory),
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [configuration]
        )
        return container
    }
}
