import Foundation

struct MDBListRating: Decodable, Identifiable, Sendable {
    let source: String
    let value: String?
    let score: Double?
    let votes: Int?
    let url: String?

    var id: String { source.lowercased() }
    var displaySource: String {
        switch source.lowercased() {
        case "imdb": "IMDb"
        case "tmdb": "TMDB"
        case "trakt": "Trakt"
        case "letterboxd": "Letterboxd"
        case "metacritic": "Metacritic"
        case "rottentomatoes": "Rotten Tomatoes"
        case "myanimelist": "MyAnimeList"
        default: source.capitalized
        }
    }
    var displayValue: String {
        let tenPointSources: Set<String> = ["imdb", "tmdb", "trakt", "myanimelist", "metacriticuser"]
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard tenPointSources.contains(source.lowercased()),
                  let numeric = Double(value.replacingOccurrences(of: ",", with: ".")),
                  numeric > 10, numeric <= 100 else {
                return value
            }
            return String(format: "%.1f", numeric / 10)
        }
        if let score {
            let normalized = tenPointSources.contains(source.lowercased()) && score > 10 && score <= 100
                ? score / 10
                : score
            return String(format: "%.1f", normalized)
        }
        return "—"
    }

    /// Describes the provider's native scale without converting or guessing
    /// the meaning of its raw rating value.
    var scaleLabel: String? {
        switch source.lowercased() {
        case "imdb", "tmdb", "trakt", "myanimelist", "metacriticuser": "AV 10"
        case "letterboxd": "AV 5"
        case "metacritic": "AV 100"
        case "rottentomatoes", "tomatoes", "tomato": "POSITIVA"
        default: nil
        }
    }

    enum CodingKeys: String, CodingKey { case source, value, score, votes, url }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        source = try values.decode(String.self, forKey: .source)
        if let string = try? values.decode(String.self, forKey: .value) {
            value = string
        } else if let number = try? values.decode(Double.self, forKey: .value) {
            value = number.rounded() == number ? String(Int(number)) : String(number)
        } else {
            value = nil
        }
        score = try? values.decode(Double.self, forKey: .score)
        votes = try? values.decode(Int.self, forKey: .votes)
        url = try? values.decode(String.self, forKey: .url)
    }
}

private struct MDBListRatingsResponse: Decodable, Sendable {
    let ratings: [MDBListRating]
}

private struct MDBListAPIError: Decodable {
    let error: String?
    let message: String?
}

enum MDBListError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case httpStatus(Int, String?)
    case rateLimited(String?)

    private static func retryDelaySeconds(_ value: String) -> Int? {
        if let seconds = Int(value), seconds > 0 { return seconds }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
        guard let date = formatter.date(from: value) else { return nil }
        return max(0, Int(ceil(date.timeIntervalSinceNow)))
    }

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "MDBList API-nyckel saknas."
        case .invalidResponse: "MDBList svarade med ett ogiltigt svar."
        case .httpStatus(401, _): "MDBList avvisade API-nyckeln. Kontrollera den i inställningarna."
        case .httpStatus(404, let detail):
            if let detail, !detail.isEmpty {
                "MDBList hittade inte titeln: \(detail)"
            } else {
                "MDBList hittade inte titeln (HTTP 404)."
            }
        case .rateLimited(let retryAfter):
            if let retryAfter, let seconds = Self.retryDelaySeconds(retryAfter), seconds > 0 {
                "MDBList-anropsgränsen är nådd. Försök igen om cirka \(seconds) sekunder."
            } else {
                "MDBList-anropsgränsen är nådd. Försök igen senare."
            }
        case .httpStatus(let status, let detail):
            if let detail, !detail.isEmpty {
                "MDBList returnerade HTTP-status \(status): \(detail)"
            } else {
                "MDBList returnerade HTTP-status \(status)."
            }
        }
    }
}

actor MDBListClient {
    private let apiKey: String
    private let session: URLSession
    private let baseURL = URL(string: "https://api.mdblist.com")!

    init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
    }

    /// Verifies the API key independently from a specific media lookup.
    /// MDBList's /user endpoint reports the authenticated account and quota.
    func validateAPIKey() async throws {
        guard !apiKey.isEmpty else { throw MDBListError.missingAPIKey }
        var components = URLComponents(url: baseURL.appending(path: "/user"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "apikey", value: apiKey)]
        guard let url = components?.url else { throw MDBListError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MDBListError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 429 {
                throw MDBListError.rateLimited(http.value(forHTTPHeaderField: "Retry-After"))
            }
            let apiError = try? JSONDecoder().decode(MDBListAPIError.self, from: data)
            let detail = apiError?.error ?? apiError?.message ?? String(data: data, encoding: .utf8)
            throw MDBListError.httpStatus(http.statusCode, detail)
        }
    }

    func ratings(for item: MediaItem) async throws -> [MDBListRating] {
        guard !apiKey.isEmpty else { throw MDBListError.missingAPIKey }
        let mediaType = item.kind == .movie ? "movie" : "show"
        var components = URLComponents(url: baseURL.appending(path: "/tmdb/\(mediaType)/\(item.id)/"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "apikey", value: apiKey)]
        guard let url = components?.url else { throw MDBListError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MDBListError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 429 {
                throw MDBListError.rateLimited(http.value(forHTTPHeaderField: "Retry-After"))
            }
            let apiError = try? JSONDecoder().decode(MDBListAPIError.self, from: data)
            let detail = apiError?.error ?? apiError?.message ?? String(data: data, encoding: .utf8)
            throw MDBListError.httpStatus(http.statusCode, detail)
        }
        let decoded = try JSONDecoder().decode(MDBListRatingsResponse.self, from: data)
        // Do not render a source row when MDBList has no actual rating for it.
        // Keep the provider's original value/scale instead of normalizing it.
        return decoded.ratings
            .filter { rating in
                let hasValue = rating.value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                return hasValue || rating.score != nil
            }
            .sorted { $0.source.localizedCaseInsensitiveCompare($1.source) == .orderedAscending }
    }
}
