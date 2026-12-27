import Foundation

struct MangaTitle: Identifiable, Decodable, Sendable {
    let id: Int
    let title: MangaTitleNames
    let description: String?
    let coverImage: MangaCover?
    let averageScore: Int?
    let chapters: Int?
    let volumes: Int?
    let startDate: MangaDate?

    var displayTitle: String {
        title.english ?? title.romaji ?? title.native ?? "Unknown manga"
    }

    var coverURL: URL? {
        guard let value = coverImage?.large ?? coverImage?.medium,
              let url = URL(string: value),
              url.scheme == "https",
              url.host == "s4.anilist.co" else { return nil }
        return url
    }

    var year: Int? { startDate?.year }
}

struct MangaTitleNames: Decodable, Sendable {
    let romaji: String?
    let english: String?
    let native: String?
}

struct MangaCover: Decodable, Sendable {
    let large: String?
    let medium: String?
}

struct MangaDate: Decodable, Sendable {
    let year: Int?
}

actor AniListMangaClient {
    private let endpoint = URL(string: "https://graphql.anilist.co")!
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func trending(limit: Int = 12) async throws -> [MangaTitle] {
        let query = """
        query {
          Page(page: 1, perPage: \(min(max(limit, 1), 25))) {
            media(type: MANGA, sort: TRENDING_DESC, isAdult: false) {
              id
              title { romaji english native }
              description(asHtml: false)
              coverImage { large medium }
              averageScore
              chapters
              volumes
              startDate { year }
            }
          }
        }
        """
        return try await request(query: query)
    }

    func search(_ term: String, limit: Int = 20) async throws -> [MangaTitle] {
        let safeTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !safeTerm.isEmpty else { return [] }
        let query = """
        query {
          Page(page: 1, perPage: \(min(max(limit, 1), 25))) {
            media(type: MANGA, search: "\(Self.escapeGraphQL(safeTerm))", sort: SEARCH_MATCH, isAdult: false) {
              id
              title { romaji english native }
              description(asHtml: false)
              coverImage { large medium }
              averageScore
              chapters
              volumes
              startDate { year }
            }
          }
        }
        """
        return try await request(query: query)
    }

    private func request(query: String) async throws -> [MangaTitle] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query])
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(AniListResponse.self, from: data)
        return decoded.data.page.media
    }

    private static func escapeGraphQL(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
}

private struct AniListResponse: Decodable {
    let data: AniListPageData
}

private struct AniListPageData: Decodable {
    let page: AniListPage

    private enum CodingKeys: String, CodingKey {
        case page = "Page"
    }
}

private struct AniListPage: Decodable {
    let media: [MangaTitle]
}
