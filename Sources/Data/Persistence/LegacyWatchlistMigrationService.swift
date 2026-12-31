import Foundation
import SwiftData

@MainActor
enum LegacyWatchlistMigrationService {
    enum MigrationError: LocalizedError {
        case verificationFailed(String)

        var errorDescription: String? {
            switch self {
            case .verificationFailed(let collection):
                return "The migrated \(collection) records did not match the original database. The original database remains untouched and migration has not been marked complete."
            }
        }
    }

    static func migrate(applicationSupportDirectory: URL) async throws -> ModelContainer {
        // Migration is idempotent after its verified completion manifest has been
        // committed. Re-entering recovery must validate and reopen the completed
        // private store, not demand the now-removed in-progress attempt marker.
        let completedMigrationURL = applicationSupportDirectory.appendingPathComponent(
            WatchlistPersistence.migrationMarkerFileName
        )
        if FileManager.default.fileExists(atPath: completedMigrationURL.path) {
            return try WatchlistPersistence.makeContainer(
                applicationSupportDirectory: applicationSupportDirectory
            )
        }

        let legacyURL = WatchlistPersistence.legacyStoreURL(
            applicationSupportDirectory: applicationSupportDirectory
        )
        // Bind the exported snapshot to one stable source state. If the read-only
        // SwiftData open/read causes a WAL checkpoint, or another writer changes the
        // legacy database while the snapshot is being created, fail closed rather than
        // attaching a post-read fingerprint to potentially older backup contents.
        let sourceFingerprintBeforeRead = try WatchlistPersistence.sha256(ofStoreAt: legacyURL)

        // Reject an unclaimed existing destination before opening the legacy store.
        // A read-only SwiftData open can still alter SQLite sidecar state, so the
        // destination ownership check must happen before attempting the snapshot.
        try WatchlistPersistence.prepareMigrationAttempt(
            applicationSupportDirectory: applicationSupportDirectory,
            sourceSHA256: sourceFingerprintBeforeRead
        )

        let backup = try await LegacyWatchlistStoreReader.makeBackupOffMainActor(from: legacyURL)
        try backup.validate()
        let sourceFingerprint = try WatchlistPersistence.sha256(ofStoreAt: legacyURL)
        guard sourceFingerprint == sourceFingerprintBeforeRead else {
            throw MigrationError.verificationFailed("legacy source changed while creating the backup snapshot")
        }

        // A retry may rebuild only a destination created by this matching migration attempt.
        let destination = try WatchlistPersistence.makeMigrationDestinationContainer(
            applicationSupportDirectory: applicationSupportDirectory,
            sourceSHA256: sourceFingerprint
        )
        let importContext = ModelContext(destination)
        _ = try await WatchlistImportService.merge(backup, into: importContext)

        let verificationContext = ModelContext(destination)
        let migrated = try WatchlistBackupService.makeBackup(from: verificationContext)
        try verify(backup, against: migrated)

        // Ensure the source did not change between snapshot creation and verification.
        // The manifest is written only after both record-level and source-fingerprint checks pass.
        guard try WatchlistPersistence.sha256(ofStoreAt: legacyURL) == sourceFingerprint else {
            throw MigrationError.verificationFailed("legacy source changed during migration")
        }

        // This manifest is the final operation. Startup remains blocked until full verification succeeds.
        try WatchlistPersistence.markMigrationComplete(
            applicationSupportDirectory: applicationSupportDirectory,
            sourceSHA256: sourceFingerprint
        )
        return destination
    }

    private static func verify(_ expected: WatchlistBackup, against actual: WatchlistBackup) throws {
        guard try recordsMatch(expected.library, actual.library, key: \.stableID) else {
            throw MigrationError.verificationFailed("library")
        }
        guard try recordsMatch(expected.episodeProgress, actual.episodeProgress, key: \.stableID) else {
            throw MigrationError.verificationFailed("episode progress")
        }
        guard try recordsMatch(expected.episodeHistory, actual.episodeHistory, key: \.id) else {
            throw MigrationError.verificationFailed("episode history")
        }
        guard try recordsMatch(expected.movieHistory ?? [], actual.movieHistory ?? [], key: \.id) else {
            throw MigrationError.verificationFailed("movie history")
        }
        guard try recordsMatch(expected.importedWorkRatings ?? [], actual.importedWorkRatings ?? [], key: \.stableID) else {
            throw MigrationError.verificationFailed("imported ratings")
        }
        guard try recordsMatch(expected.customLists, actual.customLists, key: \.id) else {
            throw MigrationError.verificationFailed("custom lists")
        }
        guard try recordsMatch(expected.customListItems, actual.customListItems, key: \.stableID) else {
            throw MigrationError.verificationFailed("custom list items")
        }
        guard try recordsMatch(expected.premiereReminders, actual.premiereReminders, key: \.stableID) else {
            throw MigrationError.verificationFailed("premiere reminders")
        }
    }

    static func recordsMatch<Record: Codable, Key: Hashable>(
        _ expected: [Record],
        _ actual: [Record],
        key: (Record) -> Key
    ) throws -> Bool {
        guard expected.count == actual.count else { return false }

        let actualByKey = Dictionary(
            actual.map { (key($0), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard actualByKey.count == actual.count else { return false }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSince1970)
        }
        encoder.outputFormatting = [.sortedKeys]

        for record in expected {
            guard let migrated = actualByKey[key(record)],
                  try encoder.encode(record) == encoder.encode(migrated) else {
                return false
            }
        }
        return true
    }
}
