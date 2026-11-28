import Foundation
import XCTest
@testable import WATCHLIST

final class TMDBPersonProfileTests: XCTestCase {
    func testCreditsDecodeCastAndProductionCrew() throws {
        let data = """
        {
          "cast": [{ "id": 10, "name": "Actor", "character": "Lead", "order": 0 }],
          "crew": [
            { "id": 20, "name": "Director", "department": "Directing", "job": "Director", "profile_path": "/director.jpg" },
            { "id": 21, "name": "Writer", "department": "Writing", "job": "Screenplay" }
          ]
        }
        """.data(using: .utf8)!
        let credits = try JSONDecoder().decode(TMDBCredits.self, from: data)
        XCTAssertEqual(credits.cast.count, 1)
        XCTAssertEqual(credits.crew.count, 2)
        XCTAssertEqual(credits.crew[0].job, "Director")
        XCTAssertEqual(credits.crew[0].localizedJob, "Regi")
        XCTAssertEqual(credits.crew[0].asCastMember.character, "Regi")
        XCTAssertEqual(credits.crew[0].profileURL?.absoluteString, "https://image.tmdb.org/t/p/w185/director.jpg")
        XCTAssertEqual(credits.crew[1].department, "Writing")
    }

    func testCreditsHandleMissingCrewArray() throws {
        let data = """{ "cast": [] }""".data(using: .utf8)!
        let credits = try JSONDecoder().decode(TMDBCredits.self, from: data)
        XCTAssertTrue(credits.crew.isEmpty)
    }

    func testPersonDetailsDecodesBiographyAndProfile() throws {
        let data = """
        {
          "id": 287,
          "name": "Brad Pitt",
          "biography": "An American actor and producer.",
          "birthday": "1963-12-18",
          "place_of_birth": "Shawnee, Oklahoma, USA",
          "profile_path": "/cckcYc2v0jV6v8x1s4i9X6Xx7x.jpg"
        }
        """.data(using: .utf8)!

        let person = try JSONDecoder().decode(TMDBPersonDetails.self, from: data)

        XCTAssertEqual(person.id, 287)
        XCTAssertEqual(person.name, "Brad Pitt")
        XCTAssertEqual(person.biography, "An American actor and producer.")
        XCTAssertEqual(person.birthday, "1963-12-18")
        XCTAssertEqual(person.placeOfBirth, "Shawnee, Oklahoma, USA")
        XCTAssertEqual(person.profileURL?.absoluteString, "https://image.tmdb.org/t/p/w500/cckcYc2v0jV6v8x1s4i9X6Xx7x.jpg")
    }

    func testCombinedCreditsDecodeMoviesAndTelevisionWithDistinctIdentity() throws {
        let data = """
        {
          "cast": [
            {
              "id": 550,
              "media_type": "movie",
              "title": "Fight Club",
              "character": "Tyler Durden",
              "poster_path": "/movie.jpg",
              "release_date": "1999-10-15"
            },
            {
              "id": 550,
              "media_type": "tv",
              "name": "Example Series",
              "character": "Himself",
              "poster_path": "/series.jpg",
              "first_air_date": "2020-03-01"
            }
          ]
        }
        """.data(using: .utf8)!

        let response = try JSONDecoder().decode(TMDBPersonCombinedCredits.self, from: data)

        XCTAssertEqual(response.cast.count, 2)
        XCTAssertEqual(response.cast[0].displayTitle, "Fight Club")
        XCTAssertEqual(response.cast[0].displayYear, "1999")
        XCTAssertEqual(response.cast[0].mediaType, "movie")
        XCTAssertEqual(response.cast[1].displayTitle, "Example Series")
        XCTAssertEqual(response.cast[1].displayYear, "2020")
        XCTAssertEqual(response.cast[1].mediaType, "tv")
        XCTAssertNotEqual(response.cast[0].identity, response.cast[1].identity)
        XCTAssertEqual(response.cast[0].posterURL?.absoluteString, "https://image.tmdb.org/t/p/w185/movie.jpg")
    }

    func testCombinedCreditsHandleMissingOptionalFields() throws {
        let data = """
        { "cast": [{ "id": 42, "media_type": "movie" }] }
        """.data(using: .utf8)!

        let response = try JSONDecoder().decode(TMDBPersonCombinedCredits.self, from: data)

        XCTAssertEqual(response.cast.first?.displayTitle, "Okänd titel")
        XCTAssertNil(response.cast.first?.displayYear)
        XCTAssertNil(response.cast.first?.posterURL)
    }
}
