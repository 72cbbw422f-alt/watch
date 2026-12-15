import Foundation
import SwiftData

struct WatchlistBackup: Codable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let exportedAt: Date
    let library: [LibraryRecord]
    let episodeProgress: [EpisodeProgressRecord]
    let episodeHistory: [EpisodeHistoryRecord]
    let movieHistory: [MovieHistoryRecord]?
    let importedWorkRatings: [ImportedWorkRatingRecord]?
    let customLists: [CustomListRecord]
    let customListItems: [CustomListItemRecord]
    let premiereReminders: [PremiereReminderRecord]

    init(
        exportedAt: Date = .now,
        library: [LibraryRecord],
        episodeProgress: [EpisodeProgressRecord],
        episodeHistory: [EpisodeHistoryRecord],
        movieHistory: [MovieHistoryRecord] = [],
        importedWorkRatings: [ImportedWorkRatingRecord] = [],
        customLists: [CustomListRecord],
        customListItems: [CustomListItemRecord],
        premiereReminders: [PremiereReminderRecord]
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.exportedAt = exportedAt
        self.library = library
        self.episodeProgress = episodeProgress
        self.episodeHistory = episodeHistory
        self.movieHistory = movieHistory
        self.importedWorkRatings = importedWorkRatings
        self.customLists = customLists
        self.customListItems = customListItems
        self.premiereReminders = premiereReminders
    }

    func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw WatchlistBackupError.unsupportedVersion(schemaVersion)
        }
        guard library.allSatisfy({ !$0.stableID.isEmpty && $0.tmdbID > 0 && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw WatchlistBackupError.invalidLibraryRecord
        }
        guard library.allSatisfy({
            guard MediaKind.fromStorageValue($0.mediaKind) != nil,
                  LibraryStatus(rawValue: $0.statusRawValue) != nil,
                  ($0.personalRating.map { (1...10).contains($0) } ?? true),
                  $0.voteAverage.isFinite,
                  (0...10).contains($0.voteAverage),
                  ($0.episodeTotalCount.map { $0 >= 0 } ?? true) else {
                return false
            }
            return MediaKind.matchesStorageIdentity($0.stableID, mediaKind: $0.mediaKind, tmdbID: $0.tmdbID)
        }) else {
            throw WatchlistBackupError.invalidLibraryRecord
        }
        guard episodeProgress.allSatisfy({
            $0.stableID == EpisodeProgress.makeStableID(
                seriesID: $0.seriesID,
                seasonNumber: $0.seasonNumber,
                episodeNumber: $0.episodeNumber
            ) &&
            $0.seriesID > 0 &&
            $0.episodeID > 0 &&
            $0.seasonNumber >= 0 &&
            $0.episodeNumber > 0 &&
            !$0.episodeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            throw WatchlistBackupError.invalidEpisodeRecord
        }
        guard episodeHistory.allSatisfy({ $0.seriesID > 0 && $0.episodeID > 0 && $0.seasonNumber >= 0 && $0.episodeNumber > 0 && !$0.episodeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw WatchlistBackupError.invalidEpisodeRecord
        }
        guard (movieHistory ?? []).allSatisfy({ $0.tmdbID > 0 && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw WatchlistBackupError.invalidMovieHistoryRecord
        }
        guard Set((movieHistory ?? []).map(\.id)).count == (movieHistory ?? []).count else {
            throw WatchlistBackupError.duplicateIdentity
        }
        guard (importedWorkRatings ?? []).allSatisfy({ rating in
            !rating.stableID.isEmpty &&
            ["season", "episode"].contains(rating.kind) &&
            rating.tmdbID > 0 &&
            (rating.seriesID.map { $0 > 0 } ?? false) &&
            (rating.seasonNumber.map { $0 >= 0 } ?? false) &&
            (rating.kind != "episode" || (rating.episodeNumber.map { $0 > 0 } ?? false)) &&
            rating.score.isFinite &&
            (0...10).contains(rating.score) &&
            !rating.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            throw WatchlistBackupError.invalidImportedRating
        }
        guard customLists.allSatisfy({ !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw WatchlistBackupError.invalidCustomList
        }
        guard customListItems.allSatisfy({
            guard !$0.listID.isEmpty, $0.tmdbID > 0,
                  MediaKind.fromStorageValue($0.mediaKind) != nil,
                  MediaKind.matchesStorageIdentity($0.mediaStableID, mediaKind: $0.mediaKind, tmdbID: $0.tmdbID),
                  $0.stableID == "\($0.listID)::\($0.mediaStableID)",
                  $0.voteAverage.isFinite,
                  (0...10).contains($0.voteAverage) else {
                return false
            }
            return true
        }) else {
            throw WatchlistBackupError.invalidCustomListItem
        }
        guard premiereReminders.allSatisfy({
            guard $0.tmdbID > 0,
                  MediaKind.fromStorageValue($0.mediaKind) != nil,
                  !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  [0, 1, 7].contains($0.leadDays) else {
                return false
            }
            return MediaKind.matchesStorageIdentity($0.stableID, mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) &&
                $0.notificationID == "premiere-\($0.stableID)"
        }) else {
            throw WatchlistBackupError.invalidReminder
        }
        let listIDs = Set(customLists.map(\.id))
        guard customListItems.allSatisfy({ listIDs.contains($0.listID) }) else {
            throw WatchlistBackupError.invalidCustomListItem
        }
        let canonicalLibraryIDs = library.compactMap { record -> String? in
            guard let kind = MediaKind.fromStorageValue(record.mediaKind) else { return nil }
            return "\(kind.rawValue)-\(record.tmdbID)"
        }
        let canonicalListItemIDs = customListItems.compactMap { record -> String? in
            guard let kind = MediaKind.fromStorageValue(record.mediaKind) else { return nil }
            return "\(record.listID)::\(kind.rawValue)-\(record.tmdbID)"
        }
        let canonicalReminderIDs = premiereReminders.compactMap { record -> String? in
            guard let kind = MediaKind.fromStorageValue(record.mediaKind) else { return nil }
            return "\(kind.rawValue)-\(record.tmdbID)"
        }
        guard Set(library.map(\.stableID)).count == library.count,
              Set(canonicalLibraryIDs).count == canonicalLibraryIDs.count,
              Set(episodeProgress.map(\.stableID)).count == episodeProgress.count,
              Set(episodeHistory.map(\.id)).count == episodeHistory.count,
              Set((importedWorkRatings ?? []).map(\.stableID)).count == (importedWorkRatings ?? []).count,
              listIDs.count == customLists.count,
              Set(customListItems.map(\.stableID)).count == customListItems.count,
              Set(canonicalListItemIDs).count == canonicalListItemIDs.count,
              Set(premiereReminders.map(\.stableID)).count == premiereReminders.count,
              Set(canonicalReminderIDs).count == canonicalReminderIDs.count else {
            throw WatchlistBackupError.duplicateIdentity
        }
    }
}

struct LibraryRecord: Codable {
    let stableID: String
    let tmdbID: Int
    let mediaKind: String
    let title: String
    let overview: String
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let voteAverage: Double
    let statusRawValue: String
    let dateAdded: Date
    let dateUpdated: Date
    let isFavorite: Bool
    let personalRating: Int?
    let personalNotes: String
    let episodeTotalCount: Int?
    let nextEpisodeTitle: String?
    let nextEpisodeCode: String?
    let nextEpisodeAirDate: String?

    init(_ entry: LibraryEntry) {
        stableID = entry.stableID
        tmdbID = entry.tmdbID
        mediaKind = entry.mediaKind
        title = entry.title
        overview = entry.overview
        posterPath = entry.posterPath
        backdropPath = entry.backdropPath
        releaseDate = entry.releaseDate
        voteAverage = entry.voteAverage
        statusRawValue = entry.statusRawValue
        dateAdded = entry.dateAdded
        dateUpdated = entry.dateUpdated
        isFavorite = entry.isFavorite
        personalRating = entry.personalRating
        personalNotes = entry.personalNotes
        episodeTotalCount = entry.episodeTotalCount
        nextEpisodeTitle = entry.nextEpisodeTitle
        nextEpisodeCode = entry.nextEpisodeCode
        nextEpisodeAirDate = entry.nextEpisodeAirDate
    }
}

struct EpisodeProgressRecord: Codable {
    let stableID: String
    let seriesID: Int
    let seasonNumber: Int
    let episodeNumber: Int
    let episodeID: Int
    let episodeTitle: String
    let airDate: String?
    let isWatched: Bool
    let watchedAt: Date?
    let dateUpdated: Date

    init(_ value: EpisodeProgress) {
        stableID = value.stableID
        seriesID = value.seriesID
        seasonNumber = value.seasonNumber
        episodeNumber = value.episodeNumber
        episodeID = value.episodeID
        episodeTitle = value.episodeTitle
        airDate = value.airDate
        isWatched = value.isWatched
        watchedAt = value.watchedAt
        dateUpdated = value.dateUpdated
    }
}

struct EpisodeHistoryRecord: Codable {
    let id: UUID
    let seriesID: Int
    let episodeID: Int
    let seasonNumber: Int
    let episodeNumber: Int
    let episodeTitle: String
    let watchedAt: Date
    let sourceRawValue: String

    init(_ value: EpisodeWatchEvent) {
        id = value.id
        seriesID = value.seriesID
        episodeID = value.episodeID
        seasonNumber = value.seasonNumber
        episodeNumber = value.episodeNumber
        episodeTitle = value.episodeTitle
        watchedAt = value.watchedAt
        sourceRawValue = value.sourceRawValue
    }
}

struct MovieHistoryRecord: Codable {
    let id: UUID
    let tmdbID: Int
    let title: String
    let posterPath: String?
    let watchedAt: Date
    let sourceRawValue: String

    init(_ value: MovieWatchEvent) {
        id = value.id
        tmdbID = value.tmdbID
        title = value.title
        posterPath = value.posterPath
        watchedAt = value.watchedAt
        sourceRawValue = value.sourceRawValue
    }
}

struct ImportedWorkRatingRecord: Codable {
    let stableID: String
    let kind: String
    let tmdbID: Int
    let seriesID: Int?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let title: String
    let score: Double
    let review: String?
    let isSpoiler: Bool
    let createdAt: Date?

    init(_ value: ImportedWorkRating) {
        stableID = value.stableID
        kind = value.kind
        tmdbID = value.tmdbID
        seriesID = value.seriesID
        seasonNumber = value.seasonNumber
        episodeNumber = value.episodeNumber
        title = value.title
        score = value.score
        review = value.review
        isSpoiler = value.isSpoiler
        createdAt = value.createdAt
    }
}

struct CustomListRecord: Codable {
    let id: String
    let name: String
    let createdAt: Date
    let updatedAt: Date

    init(_ value: CustomList) {
        id = value.id
        name = value.name
        createdAt = value.createdAt
        updatedAt = value.updatedAt
    }
}

struct CustomListItemRecord: Codable {
    let stableID: String
    let listID: String
    let mediaStableID: String
    let tmdbID: Int
    let mediaKind: String
    let title: String
    let overview: String
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let voteAverage: Double
    let dateAdded: Date

    init(_ value: CustomListItem) {
        stableID = value.stableID
        listID = value.listID
        mediaStableID = value.mediaStableID
        tmdbID = value.tmdbID
        mediaKind = value.mediaKind
        title = value.title
        overview = value.overview
        posterPath = value.posterPath
        backdropPath = value.backdropPath
        releaseDate = value.releaseDate
        voteAverage = value.voteAverage
        dateAdded = value.dateAdded
    }
}

struct PremiereReminderRecord: Codable {
    let stableID: String
    let tmdbID: Int
    let mediaKind: String
    let title: String
    let premiereDate: Date
    let leadDays: Int
    let notificationID: String
    let dateCreated: Date

    init(_ value: PremiereReminder) {
        stableID = value.stableID
        tmdbID = value.tmdbID
        mediaKind = value.mediaKind
        title = value.title
        premiereDate = value.premiereDate
        leadDays = value.leadDays
        notificationID = value.notificationID
        dateCreated = value.dateCreated
    }
}

enum WatchlistBackupError: LocalizedError {
    case unsupportedVersion(Int)
    case invalidLibraryRecord
    case invalidEpisodeRecord
    case invalidMovieHistoryRecord
    case invalidImportedRating
    case invalidCustomList
    case invalidCustomListItem
    case invalidReminder
    case duplicateIdentity

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            "Backupversion \(version) stöds inte."
        case .invalidLibraryRecord:
            "Backupfilen innehåller en ogiltig film- eller seriepost."
        case .invalidEpisodeRecord:
            "Backupfilen innehåller en ogiltig avsnittspost."
        case .invalidMovieHistoryRecord:
            "Backupfilen innehåller en ogiltig filmhistorikpost."
        case .invalidImportedRating:
            "Backupfilen innehåller ett ogiltigt importerat säsongs- eller avsnittsbetyg."
        case .invalidCustomList:
            "Backupfilen innehåller en ogiltig egen lista."
        case .invalidCustomListItem:
            "Backupfilen innehåller ett ogiltigt listinnehåll."
        case .invalidReminder:
            "Backupfilen innehåller en ogiltig premiumpåminnelse."
        case .duplicateIdentity:
            "Backupfilen innehåller dubbla identiteter."
        }
    }
}

private struct WatchlistBackupReadError: LocalizedError {
    let collectionName: String
    let detail: String
    let domain: String
    let code: Int

    var errorDescription: String? {
        "Kunde inte läsa \(collectionName) vid säkerhetskopiering. \(detail) (\(domain), kod \(code)). Ingen data har ändrats."
    }
}

enum WatchlistBackupService {
    static func makeBackup(from context: ModelContext, exportedAt: Date = .now) throws -> WatchlistBackup {
        // Read each collection independently so a store failure identifies the
        // exact entity that could not be fetched. This is read-only and never
        // changes or repairs the persistent store.
        let library = try readCollection("Bibliotek (LibraryEntry)") {
            try context.fetch(FetchDescriptor<LibraryEntry>()).map(LibraryRecord.init)
        }
        let episodeProgress = try readCollection("Avsnittsprogress (EpisodeProgress)") {
            try context.fetch(FetchDescriptor<EpisodeProgress>()).map(EpisodeProgressRecord.init)
        }
        let episodeHistory = try readCollection("Avsnittshistorik (EpisodeWatchEvent)") {
            try context.fetch(FetchDescriptor<EpisodeWatchEvent>()).map(EpisodeHistoryRecord.init)
        }
        let movieHistory = try readCollection("Filmhistorik (MovieWatchEvent)") {
            try context.fetch(FetchDescriptor<MovieWatchEvent>()).map(MovieHistoryRecord.init)
        }
        let importedWorkRatings = try readCollection("Importerade betyg (ImportedWorkRating)") {
            try context.fetch(FetchDescriptor<ImportedWorkRating>()).map(ImportedWorkRatingRecord.init)
        }
        let customLists = try readCollection("Egna listor (CustomList)") {
            try context.fetch(FetchDescriptor<CustomList>()).map(CustomListRecord.init)
        }
        let customListItems = try readCollection("Listinnehåll (CustomListItem)") {
            try context.fetch(FetchDescriptor<CustomListItem>()).map(CustomListItemRecord.init)
        }
        let premiereReminders = try readCollection("Premiärpåminnelser (PremiereReminder)") {
            try context.fetch(FetchDescriptor<PremiereReminder>()).map(PremiereReminderRecord.init)
        }

        return WatchlistBackup(
            exportedAt: exportedAt,
            library: library,
            episodeProgress: episodeProgress,
            episodeHistory: episodeHistory,
            movieHistory: movieHistory,
            importedWorkRatings: importedWorkRatings,
            customLists: customLists,
            customListItems: customListItems,
            premiereReminders: premiereReminders
        )
    }

    private static func readCollection<T>(
        _ collectionName: String,
        operation: () throws -> [T]
    ) throws -> [T] {
        do {
            return try operation()
        } catch {
            let nsError = error as NSError
            let detail = nsError.localizedDescription
            throw WatchlistBackupReadError(
                collectionName: collectionName,
                detail: detail,
                domain: nsError.domain,
                code: nsError.code
            )
        }
    }

    static func encode(_ backup: WatchlistBackup) throws -> Data {
        try backup.validate()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    static func decode(_ data: Data) throws -> WatchlistBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(WatchlistBackup.self, from: data)
        try backup.validate()
        return backup
    }
}
