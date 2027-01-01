import Foundation
import SwiftData

/// V1 freezes the nine-model private-store schema used by the current Watchlist baseline.
/// The legacy implicit store is read separately with its original eight-model schema.
enum WatchlistSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            LibraryEntry.self,
            EpisodeProgress.self,
            CachedNextEpisode.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ]
    }
}

/// V2 adds a durable identity receipt without changing any existing model fields.
enum WatchlistSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        WatchlistSchemaV1.models + [WatchlistInstallationReceipt.self]
    }
}

/// A single record proving which private store instance was initialized and verified.
/// Normal writes to the other models do not invalidate this receipt.
@Model
final class WatchlistInstallationReceipt {
    @Attribute(.unique) var key: String
    var storeIdentity: UUID
    var schemaMajorVersion: Int
    var migrationSourceFingerprint: String?
    var verifiedAt: Date

    init(
        key: String = "watchlist-private-store",
        storeIdentity: UUID = UUID(),
        schemaMajorVersion: Int = 2,
        migrationSourceFingerprint: String? = nil,
        verifiedAt: Date = .now
    ) {
        self.key = key
        self.storeIdentity = storeIdentity
        self.schemaMajorVersion = schemaMajorVersion
        self.migrationSourceFingerprint = migrationSourceFingerprint
        self.verifiedAt = verifiedAt
    }
}

enum WatchlistSchemaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [WatchlistSchemaV1.self, WatchlistSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(
                fromVersion: WatchlistSchemaV1.self,
                toVersion: WatchlistSchemaV2.self
            )
        ]
    }
}
