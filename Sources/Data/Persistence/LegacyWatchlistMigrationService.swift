import Foundation
import SwiftData

/// Performs the one-time legacy migration without ever writing to the source store.
/// The destination can be reused after an interrupted attempt because matching records are reconciled from the source snapshot.
@MainActor
enum LegacyWatchlistMigrationService {
    enum MigrationError: LocalizedError {
        case verificationFailed(String)

        var errorDescription: String? {
            switch self {
            case .verificationFailed(let collection):
                return "Verifieringen misslyckades för \(collection). Originaldatabasen har lämnats orörd och migreringen är inte markerad som klar."
            }
        }
    }

    static func migrate(applicationSupportDirectory: URL) async throws -> ModelContainer {
        let legacyURL = applicationSupportDirectory
            .appendingPathComponent(WatchlistPersistence.legacyDefaultStoreFileName)
        let backup = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)
        try backup.validate()

        let destination = try WatchlistPersistence.makeMigrationDestinationContainer(
            applicationSupportDirectory: applicationSupportDirectory
        )
        let importContext = ModelContext(destination)

        // Recovery mode reconciles every matching record from the verified snapshot,
        // so a retry also repairs rows left incomplete by an interrupted migration.
        _ = try await WatchlistImportService.merge(
            backup,
            into: importContext,
            replacingExistingLibraryRecords: true
        )

        // Verify through a fresh context after the import actor has committed.
        // Compare complete serialized records, not only IDs: an interrupted or
        // previously corrupted row with a matching ID must never pass verification.
        let verificationContext = ModelContext(destination)
        try verify(backup, in: verificationContext)

        // Deliberately the final operation: startup remains blocked until every
        // imported record has been confirmed in the destination.
        try WatchlistPersistence.markMigrationComplete(
            applicationSupportDirectory: applicationSupportDirectory
        )
        return destination
    }

    private static func verify(_ backup: WatchlistBackup, in context: ModelContext) throws {
        let library = try context.fetch(FetchDescriptor<LibraryEntry>())
            .map(LibraryRecord.init).sorted { $0.stableID < $1.stableID }
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
            .map(EpisodeProgressRecord.init).sorted { $0.stableID < $1.stableID }
        let episodeHistory = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
            .map(EpisodeHistoryRecord.init).sorted { $0.id.uuidString < $1.id.uuidString }
        let movieHistory = try context.fetch(FetchDescriptor<MovieWatchEvent>())
            .map(MovieHistoryRecord.init).sorted { $0.id.uuidString < $1.id.uuidString }
        let ratings = try context.fetch(FetchDescriptor<ImportedWorkRating>())
            .map(ImportedWorkRatingRecord.init).sorted { $0.stableID < $1.stableID }
        let lists = try context.fetch(FetchDescriptor<CustomList>())
            .map(CustomListRecord.init).sorted { $0.id < $1.id }
        let listItems = try context.fetch(FetchDescriptor<CustomListItem>())
            .map(CustomListItemRecord.init).sorted { $0.stableID < $1.stableID }
        let reminders = try context.fetch(FetchDescriptor<PremiereReminder>())
            .map(PremiereReminderRecord.init).sorted { $0.stableID < $1.stableID }

        guard try recordsMatch(
            backup.library, library, key: \.stableID
        ) else {
            throw MigrationError.verificationFailed("biblioteket")
        }
        guard try recordsMatch(
            backup.episodeProgress, progress, key: \.stableID
        ) else {
            throw MigrationError.verificationFailed("avsnittsprogress")
        }
        guard try recordsMatch(
            backup.episodeHistory, episodeHistory, key: \.id
        ) else {
            throw MigrationError.verificationFailed("avsnittshistoriken")
        }
        guard try recordsMatch(
            (backup.movieHistory ?? []), movieHistory, key: \.id
        ) else {
            throw MigrationError.verificationFailed("filmhistoriken")
        }
        guard try recordsMatch(
            (backup.importedWorkRatings ?? []), ratings, key: \.stableID
        ) else {
            throw MigrationError.verificationFailed("importerade betyg")
        }
        guard try recordsMatch(
            backup.customLists, lists, key: \.id
        ) else {
            throw MigrationError.verificationFailed("egna listor")
        }
        guard try recordsMatch(
            backup.customListItems, listItems, key: \.stableID
        ) else {
            throw MigrationError.verificationFailed("listinnehåll")
        }
        guard try recordsMatch(
            backup.premiereReminders, reminders, key: \.stableID
        ) else {
            throw MigrationError.verificationFailed("premiärpåminnelser")
        }
    }

    private static func recordsMatch<Record: Codable, Key: Hashable>(
        _ expected: [Record],
        _ actual: [Record],
        key: (Record) -> Key
    ) throws -> Bool {
        // A subset match is not enough for a migration gate: extra or duplicate
        // destination rows must be detected rather than silently accepted.
        guard expected.count == actual.count else { return false }

        let actualByKey = Dictionary(actual.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        guard actualByKey.count == actual.count else { return false }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSince1970)
        }
        encoder.outputFormatting = [.sortedKeys]

        for expectedRecord in expected {
            guard let actualRecord = actualByKey[key(expectedRecord)],
                  try encoder.encode(expectedRecord) == encoder.encode(actualRecord) else {
                return false
            }
        }
        return true
    }
}
