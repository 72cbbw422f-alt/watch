import XCTest
@testable import WATCHLIST

final class MediaItemTests: XCTestCase {
    func testDiscoveryCountryFilterUsesOriginCountryNotLanguage() {
        let defaults = UserDefaults.standard
        let key = DiscoveryCountryPreferences.storageKey
        let previousValue = defaults.object(forKey: key)
        defaults.set("JP", forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let missingCountry = MediaItem(
            id: 101,
            kind: .television,
            title: "Unknown origin",
            overview: "",
            originalLanguage: "ja"
        )
        let japaneseOrigin = MediaItem(
            id: 102,
            kind: .television,
            title: "Japanese origin",
            overview: "",
            originalLanguage: "en",
            originCountry: ["jp"]
        )

        XCTAssertTrue(missingCountry.isAllowedForDiscovery, "Missing origin-country metadata must not be inferred from language.")
        XCTAssertFalse(japaneseOrigin.isAllowedForDiscovery, "Country codes must be compared case-insensitively.")
    }

    func testDiscoveryCountryFilterHidesTitleWhenAnyOriginCountryIsHidden() {
        let defaults = UserDefaults.standard
        let key = DiscoveryCountryPreferences.storageKey
        let previousValue = defaults.object(forKey: key)
        defaults.set("JP,KR", forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let item = MediaItem(
            id: 103,
            kind: .movie,
            title: "International production",
            overview: "",
            originCountry: ["US", "KR"]
        )

        XCTAssertFalse(item.isAllowedForDiscovery)
    }

    func testDiscoveryCountryFilterAlwaysExcludesAdultTitles() {
        let item = MediaItem(
            id: 104,
            kind: .movie,
            title: "Adult title",
            overview: "",
            isAdult: true
        )

        XCTAssertFalse(item.isAllowedForDiscovery)
    }

    func testDecodesMovieResult() throws {
        let json = """
        {
          "id": 550,
          "title": "Fight Club",
          "overview": "A movie description",
          "poster_path": "/poster.jpg",
          "backdrop_path": "/backdrop.jpg",
          "release_date": "1999-10-15",
          "vote_average": 8.4
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(MediaItem.self, from: json)

        XCTAssertEqual(item.id, 550)
        XCTAssertEqual(item.kind, .movie)
        XCTAssertEqual(item.title, "Fight Club")
        XCTAssertEqual(item.releaseDate, "1999-10-15")
        XCTAssertEqual(item.voteAverage, 8.4)
        XCTAssertEqual(item.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w500/poster.jpg")
    }

    func testDecodesTelevisionResult() throws {
        let json = """
        {
          "id": 1396,
          "name": "Breaking Bad",
          "overview": "A series description",
          "first_air_date": "2008-01-20",
          "vote_average": 9.5
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(MediaItem.self, from: json)

        XCTAssertEqual(item.kind, .television)
        XCTAssertEqual(item.title, "Breaking Bad")
        XCTAssertEqual(item.releaseDate, "2008-01-20")
        XCTAssertNil(item.posterURL)
    }

    func testEncodesAndDecodesTelevisionIdentity() throws {
        let original = MediaItem(
            id: 123,
            kind: .television,
            title: "Example Series",
            overview: "Description",
            releaseDate: "2024-01-01",
            voteAverage: 7.2
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MediaItem.self, from: data)

        XCTAssertEqual(decoded, original)
    }

    func testEncodesAndDecodesOriginCountryMetadata() throws {
        let original = MediaItem(
            id: 321,
            kind: .television,
            title: "Nordic Series",
            overview: "A series",
            originalLanguage: "sv",
            originCountry: ["SE", "NO"]
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MediaItem.self, from: data)

        XCTAssertEqual(decoded.originCountry, ["SE", "NO"])
        XCTAssertEqual(decoded, original)
    }

    func testEmptyPosterPathProducesNoURL() {
        let item = MediaItem(
            id: 1,
            kind: .movie,
            title: "No poster",
            overview: "",
            posterPath: ""
        )

        XCTAssertNil(item.posterURL)
    }

    func testWhitespacePosterPathProducesNoURL() {
        let item = MediaItem(
            id: 2,
            kind: .movie,
            title: "Whitespace poster",
            overview: "",
            posterPath: "   \\n  "
        )

        XCTAssertNil(item.posterURL)
    }

    func testPosterPathWithoutLeadingSlashProducesNoURL() {
        let item = MediaItem(
            id: 3,
            kind: .movie,
            title: "Malformed poster",
            overview: "",
            posterPath: "poster.jpg"
        )

        XCTAssertNil(item.posterURL)
    }

    func testPosterPathWithFullURLInsteadOfRelativePathProducesNoURL() {
        let item = MediaItem(
            id: 5,
            kind: .movie,
            title: "Malformed URL",
            overview: "",
            posterPath: "https://image.tmdb.org/t/p/w500/poster.jpg"
        )

        XCTAssertNil(item.posterURL)
    }

    func testBackdropPathWithSurroundingWhitespaceIsNormalized() {
        let item = MediaItem(
            id: 6,
            kind: .movie,
            title: "Padded backdrop",
            overview: "",
            backdropPath: "  /backdrop.jpg  "
        )

        XCTAssertEqual(item.backdropURL?.absoluteString, "https://image.tmdb.org/t/p/w1280/backdrop.jpg")
    }


    func testArtworkPathValidatorNormalizesValidRelativePath() {
        XCTAssertEqual(TMDBArtworkPath.normalized("  /poster.jpg  "), "/poster.jpg")
    }

    func testArtworkURLBuildsEpisodeStillURLFromValidPath() {
        XCTAssertEqual(
            TMDBArtworkPath.url(for: "/episode-still.jpg", size: "w300")?.absoluteString,
            "https://image.tmdb.org/t/p/w300/episode-still.jpg"
        )
    }

    func testArtworkURLRejectsMalformedEpisodeStillPaths() {
        for path in ["/still.jpg?x=1", "/../still.jpg", "https://example.com/still.jpg", "//example.com/still.jpg"] {
            XCTAssertNil(TMDBArtworkPath.url(for: path, size: "w300"), "Expected invalid path to be rejected: \\(path)")
        }
        XCTAssertNil(TMDBArtworkPath.url(for: nil, size: "w300"))
    }

    func testArtworkPathValidatorRejectsFullURL() {
        XCTAssertNil(TMDBArtworkPath.normalized("https://image.tmdb.org/t/p/w500/poster.jpg"))
    }

    func testArtworkPathValidatorRejectsPathWithoutLeadingSlash() {
        XCTAssertNil(TMDBArtworkPath.normalized("poster.jpg"))
    }

    func testArtworkPathValidatorRejectsSchemeRelativeURL() {
        XCTAssertNil(TMDBArtworkPath.normalized("//image.tmdb.org/poster.jpg"))
    }

    func testArtworkPathValidatorRejectsQueryAndFragment() {
        XCTAssertNil(TMDBArtworkPath.normalized("/poster.jpg?size=500"))
        XCTAssertNil(TMDBArtworkPath.normalized("/poster.jpg#fragment"))
    }

    func testArtworkPathValidatorRejectsTraversalSegments() {
        XCTAssertNil(TMDBArtworkPath.normalized("/../poster.jpg"))
        XCTAssertNil(TMDBArtworkPath.normalized("/folder/../poster.jpg"))
    }

    func testArtworkPathValidatorRejectsEmbeddedWhitespace() {
        XCTAssertNil(TMDBArtworkPath.normalized("/poster image.jpg"))
    }

    func testPosterURLRejectsQueryAndTraversalPaths() {
        for path in ["/poster.jpg?size=500", "/../poster.jpg", "/folder/../poster.jpg", "//other-host/poster.jpg"] {
            let item = MediaItem(
                id: 7,
                kind: .movie,
                title: "Invalid artwork",
                overview: "",
                posterPath: path
            )
            XCTAssertNil(item.posterURL, "Expected invalid path to be rejected: \(path)")
        }
    }

    func testArtworkRepairPreservesValidExistingBackdropWhenReplacementIsMissing() {
        XCTAssertEqual(
            TMDBArtworkPath.repaired(existing: "/saved-backdrop.jpg", replacement: nil),
            "/saved-backdrop.jpg"
        )
    }

    func testArtworkRepairReplacesValidBackdropWhenReplacementExists() {
        XCTAssertEqual(
            TMDBArtworkPath.repaired(existing: "/old-backdrop.jpg", replacement: "/new-backdrop.jpg"),
            "/new-backdrop.jpg"
        )
    }

    func testArtworkRepairClearsMalformedBackdropWhenReplacementIsMissing() {
        XCTAssertNil(TMDBArtworkPath.repaired(existing: "/bad backdrop.jpg", replacement: nil))
    }

    func testBackdropURLRejectsMalformedStoredPath() {
        let item = MediaItem(
            id: 8,
            kind: .movie,
            title: "Invalid backdrop",
            overview: "",
            backdropPath: "/backdrop.jpg#fragment"
        )

        XCTAssertNil(item.backdropURL)
    }

    func testPosterPathWithSurroundingWhitespaceIsNormalized() {
        let item = MediaItem(
            id: 4,
            kind: .movie,
            title: "Padded poster",
            overview: "",
            posterPath: "  /poster.jpg  "
        )

        XCTAssertEqual(item.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w500/poster.jpg")
    }
}
