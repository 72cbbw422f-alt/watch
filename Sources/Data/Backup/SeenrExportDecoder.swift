import Foundation
import CoreFoundation

/// Decoder for Seenr's public `seenr-export/2` JSON format.
/// This layer is intentionally independent from SwiftData so files can be validated
/// and previewed before any local library records are changed.
struct SeenrImportPayload: Sendable {
    struct Title: Sendable {
        let tmdbID: Int
        let kind: String
        let title: String
        let year: Int?
        let status: String
        let rating: Int?
        let review: String?
        let favorite: Bool
        let addedAt: Date?
        let startedAt: Date?
        let completedAt: Date?
        let watchedAt: Date?
        let dates: [Date]
        let watchCount: Int
    }

    struct Episode: Sendable {
        let seriesID: Int
        let seriesTitle: String
        let season: Int
        let number: Int
        let title: String
        let tmdbID: Int?
        let airDate: String?
        let watchedAt: Date?
        let watchCount: Int
        let dates: [Date]
    }

    struct Rating: Sendable {
        let kind: String
        let tmdbID: Int
        let seriesID: Int?
        let season: Int?
        let episode: Int?
        let title: String
        let score: Double
        let review: String?
        let isSpoiler: Bool
        let createdAt: Date?
    }

    struct Viewing: Sendable {
        let kind: String
        let tmdbID: Int
        let hasValidTMDBID: Bool
        let title: String
        let seriesID: Int?
        let seriesTitle: String?
        let season: Int?
        let episode: Int?
        let watchedAt: Date
        let platform: String?
        let service: String?
        let memo: String?
    }

    let shows: [Title]
    let movies: [Title]
    let episodes: [Episode]
    let viewings: [Viewing]
    let ratings: [Rating]
    let warnings: [String]

    var totalTitles: Int { shows.count + movies.count }
}

enum SeenrExportError: LocalizedError {
    case invalidJSON
    case unsupportedFormat(String)
    case invalidRoot

    var errorDescription: String? {
        switch self {
        case .invalidJSON: "The file is not valid JSON."
        case .unsupportedFormat(let value): "Seenr format is not supported: \(value)."
        case .invalidRoot: "The export does not contain a valid Seenr library."
        }
    }
}

enum SeenrExportDecoder {
    /// Identifies the format from the parsed JSON root, independent of whitespace,
    /// key order, or how far into the file the format field appears.
    static func isSeenrExport(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let root = object as? [String: Any] else {
            return false
        }
        return (root["format"] as? String) == "seenr-export/2"
    }

    static func decode(_ data: Data) throws -> SeenrImportPayload {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw SeenrExportError.invalidJSON
        }
        guard let root = object as? [String: Any] else { throw SeenrExportError.invalidRoot }
        let format = root["format"] as? String ?? ""
        guard format == "seenr-export/2" else { throw SeenrExportError.unsupportedFormat(format.isEmpty ? "unknown" : format) }

        var warnings: [String] = []
        func records(_ key: String, missingWarning: String) -> [[String: Any]] {
            guard let rawValue = root[key] else {
                warnings.append(missingWarning)
                return []
            }
            guard let values = rawValue as? [Any] else {
                warnings.append("Export section \(key) is malformed and cannot be imported.")
                return []
            }
            let objects = values.compactMap { $0 as? [String: Any] }
            let malformedObjects = values.count - objects.count
            if malformedObjects > 0 {
                warnings.append("\(malformedObjects) records in export section \(key) are not valid objects and will be skipped.")
            }
            return objects
        }

        let showRecords = records("shows", missingWarning: "Export is missing the shows list.")
        let movieRecords = records("movies", missingWarning: "Export is missing the movies list.")
        let episodeRecords = records("episode_watches", missingWarning: "Export is missing episode_watches; episode progress cannot be restored.")
        let viewingRecords = records("viewings", missingWarning: "Export is missing viewings; separate viewing history cannot be restored.")
        let ratingRecords = records("ratings", missingWarning: "Export is missing ratings; season and episode ratings cannot be restored.")

        let shows = showRecords.compactMap { title($0, kind: "television") }
        let movies = movieRecords.compactMap { title($0, kind: "movie") }
        let episodes = episodeRecords.compactMap(episode)
        let viewings = viewingRecords.compactMap(viewing)
        let ratings = ratingRecords.compactMap(rating)
        let malformedTitles = showRecords.count - shows.count + movieRecords.count - movies.count
        let malformedEpisodes = episodeRecords.count - episodes.count
        let malformedViewings = viewingRecords.count - viewings.count
        let malformedRatings = ratingRecords.count - ratings.count
        if malformedTitles > 0 { warnings.append("\(malformedTitles) movie or TV records were missing required details and will be skipped.") }
        if malformedEpisodes > 0 { warnings.append("\(malformedEpisodes) episode records could not be read and will be skipped.") }
        if malformedViewings > 0 { warnings.append("\(malformedViewings) viewing events could not be read and will be skipped.") }
        if malformedRatings > 0 { warnings.append("\(malformedRatings) rating records could not be read and will be skipped.") }
        if shows.isEmpty && movies.isEmpty && episodes.isEmpty && viewings.isEmpty && ratings.isEmpty {
            warnings.append("The export contains no importable movies, TV shows, episodes, viewing events, or ratings.")
        }

        let incompleteEpisodeViewings = viewings.filter {
            $0.kind == "episode" && ($0.seriesID == nil || $0.season == nil || $0.episode == nil
                || ($0.seriesID ?? 0) <= 0 || ($0.season ?? -1) < 0 || ($0.episode ?? 0) <= 0)
        }.count
        if incompleteEpisodeViewings > 0 {
            warnings.append("\(incompleteEpisodeViewings) episode views were missing a TV, season, or episode ID and cannot be imported into history.")
        }

        let unsupportedViewings = viewings.filter { !["movie", "episode"].contains($0.kind) }.count
        if unsupportedViewings > 0 {
            warnings.append("\(unsupportedViewings) viewing events had an unknown work type and will be skipped.")
        }

        let unsupportedRatings = ratings.filter { !["season", "episode"].contains($0.kind) }.count
        if unsupportedRatings > 0 {
            warnings.append("\(unsupportedRatings) ratings had a work type that Watchlist does not support and will be skipped.")
        }

        let invalidRatingScores = ratings.filter { !((0...10).contains($0.score)) }.count
        if invalidRatingScores > 0 {
            warnings.append("\(invalidRatingScores) ratings had values outside the 0–10 range and will be skipped.")
        }

        let incompleteRatingCoordinates = ratings.filter { rating in
            guard ["season", "episode"].contains(rating.kind),
                  let seriesID = rating.seriesID, seriesID > 0,
                  let season = rating.season, season >= 0 else {
                return ["season", "episode"].contains(rating.kind)
            }
            if rating.kind == "episode" {
                return (rating.episode ?? 0) <= 0
            }
            return false
        }.count
        if incompleteRatingCoordinates > 0 {
            warnings.append("\(incompleteRatingCoordinates) season or episode ratings were missing a valid TV, season, or episode ID and will be skipped.")
        }

        return SeenrImportPayload(shows: shows, movies: movies, episodes: episodes, viewings: viewings, ratings: ratings, warnings: warnings)
    }

    private static func title(_ value: [String: Any], kind: String) -> SeenrImportPayload.Title? {
        guard let id = integer(value["tmdb_id"]), id > 0,
              let name = value["title"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let status = value["status"] as? String else { return nil }
        return .init(
            tmdbID: id, kind: kind, title: name,
            year: integer(value["year"]), status: status,
            rating: integer(value["rating"]), review: value["review"] as? String,
            favorite: value["favorite"] as? Bool ?? false,
            addedAt: date(value["added_at"]), startedAt: date(value["started_at"]),
            completedAt: date(value["completed_at"]), watchedAt: date(value["watched_at"]) ?? date(value["first_watched_at"]),
            dates: (value["dates"] as? [String] ?? []).compactMap(date),
            watchCount: max(0, integer(value["watch_count"]) ?? integer(value["plays"]) ?? 0)
        )
    }

    private static func episode(_ value: [String: Any]) -> SeenrImportPayload.Episode? {
        guard let seriesID = integer(value["show_tmdb_id"]), seriesID > 0,
              let season = integer(value["season"]), season >= 0,
              let number = integer(value["episode"]), number > 0 else { return nil }
        // Seenr can omit episode_title for otherwise complete episode records.
        // Keep the progress record instead of discarding a watched episode.
        let name = (value["episode_title"] as? String)
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            ?? "S\(season)E\(number)"
        let dates = (value["dates"] as? [String] ?? []).compactMap(date)
        return .init(
            seriesID: seriesID, seriesTitle: value["show_title"] as? String ?? "",
            season: season, number: number, title: name,
            tmdbID: episodeID(value["episode_tmdb_id"]), airDate: value["air_date"] as? String,
            watchedAt: date(value["watched_at"]) ?? dates.last,
            watchCount: max(1, integer(value["watch_count"]) ?? 1), dates: dates
        )
    }

    private static func episodeID(_ value: Any?) -> Int? {
        guard let id = integer(value), id > 0 else { return nil }
        return id
    }

    private static func rating(_ value: [String: Any]) -> SeenrImportPayload.Rating? {
        guard let kind = value["type"] as? String,
              let work = value["work"] as? [String: Any],
              let id = integer(work["tmdb_id"]), id > 0,
              let scoreNumber = value["score"] as? NSNumber,
              CFGetTypeID(scoreNumber) != CFBooleanGetTypeID(),
              scoreNumber.doubleValue.isFinite else { return nil }
        let score = scoreNumber.doubleValue
        return .init(
            kind: kind, tmdbID: id,
            seriesID: integer(work["show_tmdb_id"]),
            season: integer(work["season"]), episode: integer(work["episode"]),
            title: work["title"] as? String ?? work["show_title"] as? String ?? "",
            score: score, review: value["review"] as? String,
            isSpoiler: value["is_spoiler"] as? Bool ?? false,
            createdAt: date(value["created_at"])
        )
    }

    private static func viewing(_ value: [String: Any]) -> SeenrImportPayload.Viewing? {
        guard let kind = value["type"] as? String,
              let work = value["work"] as? [String: Any],
              let watchedAt = date(value["watched_at"]) else { return nil }
        // Episode viewing IDs are optional in some exports. Preserve the viewing
        // when its coordinates are valid by using the episode number as a fallback.
        // Movie IDs remain mandatory because there is no equivalent local fallback.
        let suppliedID = episodeID(work["tmdb_id"])
        let id: Int
        if kind == "episode" {
            // Keep records with a real episode TMDB ID even when coordinates are
            // incomplete so the decoder can report the specific missing-coordinate
            // warning. When the optional ID is invalid, a valid episode number is
            // required as the fallback identity.
            let fallbackNumber = integer(work["episode"]).flatMap { $0 > 0 ? $0 : nil }
            guard let resolvedID = suppliedID ?? fallbackNumber else { return nil }
            id = resolvedID
        } else {
            guard let suppliedID else { return nil }
            id = suppliedID
        }
        let suppliedTitle = (work["title"] as? String)
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let name: String
        if let suppliedTitle {
            name = suppliedTitle
        } else if kind == "episode",
                  let season = integer(work["season"]), let episode = integer(work["episode"]) {
            name = "S\(season)E\(episode)"
        } else if let showTitle = work["show_title"] as? String {
            name = showTitle
        } else {
            return nil
        }
        return .init(
            kind: kind, tmdbID: id, hasValidTMDBID: suppliedID != nil, title: name,
            seriesID: integer(work["show_tmdb_id"]),
            seriesTitle: work["show_title"] as? String,
            season: integer(work["season"]), episode: integer(work["episode"]),
            watchedAt: watchedAt, platform: value["platform"] as? String,
            service: value["service"] as? String, memo: value["memo"] as? String
        )
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            // JSON booleans bridge to NSNumber too; never interpret true as ID 1.
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            let rawValue = number.doubleValue
            guard rawValue.isFinite,
                  rawValue.rounded(.towardZero) == rawValue,
                  let exactValue = Int(exactly: rawValue) else { return nil }
            return exactValue
        }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func date(_ value: Any?) -> Date? {
        guard let string = value as? String else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractional.date(from: string) { return parsed }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }
}
