import Foundation

/// Validates and normalizes TMDB's relative artwork paths before they are
/// persisted or used to construct an image URL.
enum TMDBArtworkPath {
    static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let path = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/"),
              !path.hasPrefix("//"),
              !path.contains("\\"),
              !path.unicodeScalars.contains(where: CharacterSet.whitespacesAndNewlines.contains),
              let components = URLComponents(string: path),
              components.scheme == nil,
              components.host == nil,
              components.query == nil,
              components.fragment == nil else {
            return nil
        }

        let segments = components.path.split(separator: "/")
        guard !segments.isEmpty,
              !segments.contains("."),
              !segments.contains(".."),
              URL(string: "https://image.tmdb.org/t/p/w500\(path)") != nil else {
            return nil
        }
        return path
    }

    /// Builds a TMDB image URL only from a validated relative artwork path.
    static func url(for value: String?, size: String) -> URL? {
        guard let path = normalized(value) else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")
    }

    /// Prefer a newly fetched valid path, but never erase valid saved artwork
    /// merely because a metadata response omitted that optional image.
    static func repaired(existing: String?, replacement: String?) -> String? {
        normalized(replacement) ?? normalized(existing)
    }
}

enum MediaKind: String, Codable, CaseIterable, Sendable {
    case movie
    case television

    var displayName: String {
        switch self {
        case .movie: "Movie"
        case .television: "TV Show"
        }
    }

    var tmdbPath: String {
        switch self {
        case .movie: "movie"
        case .television: "tv"
        }
    }

    /// Accepts both the current persisted raw value and the legacy value used
    /// by older imports. New writes continue to use the canonical enum raw value.
    static func isTelevisionStorageValue(_ value: String) -> Bool {
        value == television.rawValue || value == "tv"
    }

    /// Decodes both canonical and legacy persisted values without silently
    /// converting an older television entry into a movie.
    static func fromStorageValue(_ value: String) -> MediaKind? {
        if isTelevisionStorageValue(value) { return .television }
        return MediaKind(rawValue: value)
    }

    /// Validates identities written by both current and legacy TV storage.
    static func matchesStorageIdentity(_ stableID: String, mediaKind: String, tmdbID: Int) -> Bool {
        guard tmdbID > 0 else { return false }

        switch mediaKind {
        case "movie":
            return stableID == "movie-\(tmdbID)"
        case "television":
            return stableID == "television-\(tmdbID)" || stableID == "tv-\(tmdbID)"
        case "tv":
            return stableID == "television-\(tmdbID)" || stableID == "tv-\(tmdbID)"
        default:
            return false
        }
    }
}

struct MediaItem: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let kind: MediaKind
    let title: String
    let overview: String
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let voteAverage: Double
    let originalLanguage: String?
    let originCountry: [String]?
    let isAdult: Bool

    var isAllowedForDiscovery: Bool {
        guard !isAdult else { return false }
        let hiddenCountries = DiscoveryCountryPreferences.hiddenCountryCodes
        guard !hiddenCountries.isEmpty else { return true }
        // Discovery preferences are explicitly based on TMDB origin-country
        // metadata, never on audio/original language. If TMDB omits countries,
        // keep the title visible rather than guessing its production market.
        let countries = Set((originCountry ?? []).map { $0.uppercased() })
        return countries.isDisjoint(with: hiddenCountries)
    }

    var stableID: String { "\(kind.rawValue)-\(id)" }

    var posterURL: URL? {
        imageURL(path: posterPath, size: "w500")
    }

    var backdropURL: URL? {
        imageURL(path: backdropPath, size: "w1280")
    }

    private func imageURL(path: String?, size: String) -> URL? {
        TMDBArtworkPath.url(for: path, size: size)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
        case originalLanguage = "original_language"
        case originCountry = "origin_country"
        case isAdult = "adult"
    }

    init(
        id: Int,
        kind: MediaKind,
        title: String,
        overview: String,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        releaseDate: String? = nil,
        voteAverage: Double = 0,
        originalLanguage: String? = nil,
        originCountry: [String]? = nil,
        isAdult: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.overview = overview
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.releaseDate = releaseDate
        self.voteAverage = voteAverage
        self.originalLanguage = originalLanguage
        self.originCountry = originCountry
        self.isAdult = isAdult
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        overview = try values.decodeIfPresent(String.self, forKey: .overview) ?? ""
        posterPath = try values.decodeIfPresent(String.self, forKey: .posterPath)
        backdropPath = try values.decodeIfPresent(String.self, forKey: .backdropPath)
        voteAverage = try values.decodeIfPresent(Double.self, forKey: .voteAverage) ?? 0
        originalLanguage = try values.decodeIfPresent(String.self, forKey: .originalLanguage)
        originCountry = try values.decodeIfPresent([String].self, forKey: .originCountry)
        isAdult = try values.decodeIfPresent(Bool.self, forKey: .isAdult) ?? false

        if let movieTitle = try values.decodeIfPresent(String.self, forKey: .title) {
            kind = .movie
            title = movieTitle
            releaseDate = try values.decodeIfPresent(String.self, forKey: .releaseDate)
        } else {
            kind = .television
            title = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
            releaseDate = try values.decodeIfPresent(String.self, forKey: .firstAirDate)
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(kind == .movie ? title : nil, forKey: .title)
        try values.encode(kind == .television ? title : nil, forKey: .name)
        try values.encode(overview, forKey: .overview)
        try values.encodeIfPresent(posterPath, forKey: .posterPath)
        try values.encodeIfPresent(backdropPath, forKey: .backdropPath)
        try values.encodeIfPresent(releaseDate, forKey: kind == .movie ? .releaseDate : .firstAirDate)
        try values.encode(voteAverage, forKey: .voteAverage)
        try values.encodeIfPresent(originalLanguage, forKey: .originalLanguage)
        try values.encodeIfPresent(originCountry, forKey: .originCountry)
        try values.encode(isAdult, forKey: .isAdult)
    }
}
