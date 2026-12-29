import XCTest
import SwiftData
@testable import WATCHLIST

@MainActor
final class WatchlistSchemaMigrationTests: XCTestCase {
    private func makeStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchlistSchemaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("V1.store")
    }

    private func seedV1Store(at storeURL: URL) throws {
            let v1Schema = Schema(versionedSchema: WatchlistSchemaV1.self)
            let v1Configuration = ModelConfiguration(
                "WatchlistV1Fixture",
                schema: v1Schema,
                url: storeURL,
                allowsSave: true,
                cloudKitDatabase: .none
            )
            let v1Container = try ModelContainer(for: v1Schema, configurations: [v1Configuration])
            let v1Context = ModelContext(v1Container)
    
            let item = MediaItem(
                id: 501,
                kind: .movie,
                title: "Migration fixture",
                overview: "Must survive V1 to V2",
                releaseDate: "2025-01-02"
            )
            let entry = LibraryEntry(item: item, status: .watched)
            entry.personalNotes = "Preserve this note"
            entry.personalRating = 9
            v1Context.insert(entry)
    
            let list = CustomList(
                id: "fixture-list",
                name: "Fixture list",
                createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )
            v1Context.insert(list)
            v1Context.insert(CustomListItem(listID: list.id, item: item))
            try v1Context.save()
    }

    func testV1StoreMigratesToV2AndReceiptPersistsAcrossContainers() throws {
        let storeURL = try makeStoreURL()
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        try seedV1Store(at: storeURL)

        let v2Schema = Schema(versionedSchema: WatchlistSchemaV2.self)
        let v2Configuration = ModelConfiguration(
            "WatchlistV2Fixture",
            schema: v2Schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let v2Container = try ModelContainer(
            for: v2Schema,
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [v2Configuration]
        )
        let v2Context = ModelContext(v2Container)

        let migratedEntries = try v2Context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(migratedEntries.count, 1)
        XCTAssertEqual(migratedEntries.first?.stableID, "movie-501")
        XCTAssertEqual(migratedEntries.first?.title, "Migration fixture")
        XCTAssertEqual(migratedEntries.first?.personalNotes, "Preserve this note")
        XCTAssertEqual(migratedEntries.first?.personalRating, 9)
        XCTAssertEqual(migratedEntries.first?.status, .watched)
        XCTAssertEqual(try v2Context.fetch(FetchDescriptor<CustomList>()).count, 1)
        XCTAssertEqual(try v2Context.fetch(FetchDescriptor<CustomListItem>()).count, 1)

        let identity = UUID()
        let receipt = WatchlistInstallationReceipt(
            storeIdentity: identity,
            schemaMajorVersion: 2,
            migrationSourceFingerprint: "fixture-source-fingerprint"
        )
        v2Context.insert(receipt)
        try v2Context.save()

        // Reopen with a fresh container/context to prove the receipt is durable,
        // not merely retained in the first ModelContext's in-memory state.
        let reopenedContainer = try ModelContainer(
            for: v2Schema,
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [v2Configuration]
        )
        let reopenedContext = ModelContext(reopenedContainer)
        let receipts = try reopenedContext.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        XCTAssertEqual(receipts.count, 1)
        XCTAssertEqual(receipts.first?.storeIdentity, identity)
        XCTAssertEqual(receipts.first?.schemaMajorVersion, 2)
        XCTAssertEqual(receipts.first?.migrationSourceFingerprint, "fixture-source-fingerprint")
    }
}
