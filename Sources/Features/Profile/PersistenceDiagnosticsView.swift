import SwiftUI
import SwiftData
import SQLite3
import UniformTypeIdentifiers

/// Read-only inspection of the active SwiftData context and its persistent store.
/// This view deliberately performs fetchCount only; it never inserts, updates,
/// deletes, migrates, or repairs user records.
struct PersistenceDiagnosticsView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var results: [DiagnosticRow] = []
    @State private var isChecking = false
    @State private var checkedAt: Date?
    @State private var storeLocations: [String] = []
    @State private var configurationDetails: [String] = []
    @State private var fileInventory: [String] = []
    @State private var sqliteInspection: [String] = []
    @State private var snapshotDocument: PersistenceSnapshotDocument?
    @State private var isPreparingSnapshot = false
    @State private var isExportingSnapshot = false
    @State private var snapshotStatus: String?
    @State private var performanceLogDocument: PersistenceSnapshotDocument?
    @State private var isExportingPerformanceLog = false
    @State private var performanceLogStatus: String?

    private struct DiagnosticRow: Identifiable {
        let name: String
        let count: Int?
        let error: String?
        var id: String { name }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("READ-ONLY DIAGNOSTIK")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.6)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("Lagringskontroll")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("This check only reads record counts from the active SwiftData store. No records are changed or deleted.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }

                    Button(action: runCheck) {
                        HStack {
                            if isChecking { ProgressView().tint(WatchlistColor.background) }
                            Label(isChecking ? "Kontrollerar…" : "Kontrollera lagringen",
                                  systemImage: "waveform.path.ecg")
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(WatchlistColor.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled(isChecking)

                    if let checkedAt {
                        Text("Senast kontrollerad: " + checkedAt.formatted(date: .abbreviated, time: .standard))
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(results) { row in
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(WatchlistColor.primaryText)
                                    if let error = row.error {
                                        Text(error)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.red)
                                            .textSelection(.enabled)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(row.count.map(String.init) ?? "FEL")
                                    .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(row.error == nil ? WatchlistColor.accent : .red)
                            }
                            .padding(.vertical, 11)
                            if row.id != results.last?.id {
                                Divider().overlay(WatchlistColor.hairline)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("AKTIV LAGRING")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(WatchlistColor.accent)
                        if storeLocations.isEmpty {
                            Text("Select Check Storage to inspect storage information.")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        } else {
                            ForEach(Array(storeLocations.enumerated()), id: \.offset) { index, location in
                                Text("Lagring \(index + 1): " + location)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                                    .textSelection(.enabled)
                            }
                        }
                        Text("Appversion: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"))")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                        ForEach(Array(configurationDetails.enumerated()), id: \.offset) { _, detail in
                            Text(detail)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(WatchlistColor.secondaryText)
                                .textSelection(.enabled)
                        }
                        Divider().overlay(WatchlistColor.hairline)
                        Text("FILES IN STORAGE LOCATIONS")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(WatchlistColor.accent)
                        ForEach(Array(fileInventory.enumerated()), id: \.offset) { _, item in
                            Text(item)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(WatchlistColor.secondaryText)
                                .textSelection(.enabled)
                        }
                        Divider().overlay(WatchlistColor.hairline)
                        Text("RAW SQLITE DATA (READ-ONLY)")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(WatchlistColor.accent)
                        ForEach(Array(sqliteInspection.enumerated()), id: \.offset) { _, item in
                            Text(item)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(WatchlistColor.secondaryText)
                                .textSelection(.enabled)
                        }

                        Divider().overlay(WatchlistColor.hairline)
                        Text("PRESTANDA")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("Collect startup, library, home screen, and network measurements from this device. The log contains technical timings and counts, not movie database contents.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                        Button(action: preparePerformanceLogExport) {
                            Label(isExportingPerformanceLog ? "Preparing log…" : "Export performance log",
                                  systemImage: "waveform.path.ecg")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchlistColor.background)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(isExportingPerformanceLog)
                        if let performanceLogStatus {
                            Text(performanceLogStatus)
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                                .textSelection(.enabled)
                        }
                        #if DEBUG
                        Button(action: prepareDatabaseSnapshot) {
                            HStack {
                                if isPreparingSnapshot { ProgressView().tint(WatchlistColor.background) }
                                Label(isPreparingSnapshot ? "Creating read-only copy…" : "Export database snapshot for diagnostics",
                                      systemImage: "externaldrive.badge.arrow.up")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchlistColor.background)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(isPreparingSnapshot || storeLocations.isEmpty)
                        if let snapshotStatus {
                            Text(snapshotStatus)
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                                .textSelection(.enabled)
                        }
                        Text("The export creates a separate, read-only SQLite copy of the active database. The original database is not modified.")
                            .font(.system(size: 9))
                            .foregroundStyle(WatchlistColor.mutedText)
                        #endif
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(20)
            }
        }
        .navigationTitle("Lagringsdiagnostik")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear(perform: runCheck)
        .fileExporter(
            isPresented: $isExportingPerformanceLog,
            document: performanceLogDocument,
            contentType: .plainText,
            defaultFilename: "watchlist-performance.log"
        ) { result in
            switch result {
            case .success:
                performanceLogStatus = "Performance log exported. Send the file here for analysis."
            case .failure(let error):
                performanceLogStatus = "Could not export performance log: \(error.localizedDescription)"
            }
        }
        #if DEBUG
        .fileExporter(
            isPresented: $isExportingSnapshot,
            document: snapshotDocument,
            contentType: .data,
            defaultFilename: "watchlist-store-snapshot.sqlite"
        ) { result in
            switch result {
            case .success:
                snapshotStatus = "Database snapshot exported. Send the file here for further analysis."
            case .failure(let error):
                snapshotStatus = "Could not export database snapshot: \(error.localizedDescription)"
            }
        }
        #endif
    }

    private func preparePerformanceLogExport() {
        guard !isExportingPerformanceLog else { return }
        let data = WatchlistPerformanceLog.exportData()
        guard !data.isEmpty else {
            performanceLogStatus = "No performance log is available yet. Use the app for a while and try again."
            return
        }
        performanceLogDocument = PersistenceSnapshotDocument(data: data)
        performanceLogStatus = "Log is ready (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))). Choose where to save it."
        isExportingPerformanceLog = true
    }

    private func prepareDatabaseSnapshot() {
        guard !isPreparingSnapshot,
              let storeURL = modelContext.container.configurations.first?.url.standardizedFileURL else {
            snapshotStatus = "Hittade ingen aktiv databas att kopiera."
            return
        }
        isPreparingSnapshot = true
        snapshotStatus = "Creating a consistent SQLite copy. The original remains untouched…"
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try Self.makeReadOnlySnapshot(at: storeURL)
                }.value
                snapshotDocument = PersistenceSnapshotDocument(data: data)
                isExportingSnapshot = true
                snapshotStatus = "Copy is ready (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))). Choose where to save it."
            } catch {
                snapshotStatus = "Could not create database snapshot: \(error.localizedDescription)"
            }
            isPreparingSnapshot = false
        }
    }

    private func runCheck() {
        guard !isChecking else { return }
        isChecking = true
        let context = modelContext
        Task { @MainActor in
            var rows: [DiagnosticRow] = []
            rows.append(check("Bibliotek · LibraryEntry") { try context.fetchCount(FetchDescriptor<LibraryEntry>()) })
            rows.append(check("Avsnittsprogress · EpisodeProgress") { try context.fetchCount(FetchDescriptor<EpisodeProgress>()) })
            rows.append(check("Avsnittshistorik · EpisodeWatchEvent") { try context.fetchCount(FetchDescriptor<EpisodeWatchEvent>()) })
            rows.append(check("Filmhistorik · MovieWatchEvent") { try context.fetchCount(FetchDescriptor<MovieWatchEvent>()) })
            rows.append(check("Importerade betyg · ImportedWorkRating") { try context.fetchCount(FetchDescriptor<ImportedWorkRating>()) })
            rows.append(check("Egna listor · CustomList") { try context.fetchCount(FetchDescriptor<CustomList>()) })
            rows.append(check("List items · CustomListItem") { try context.fetchCount(FetchDescriptor<CustomListItem>()) })
            rows.append(check("Premiere reminders · PremiereReminder") { try context.fetchCount(FetchDescriptor<PremiereReminder>()) })
            results = rows
            let configurations = Array(context.container.configurations)
            let storeURLs = configurations.map { $0.url.standardizedFileURL }
            storeLocations = storeURLs.map(\.path)
            configurationDetails = configurations.enumerated().flatMap { index, configuration in
                [
                    "Konfiguration \(index + 1): \(configuration.name)",
                    "App Group: \(configuration.groupAppContainerIdentifier ?? "ingen angiven")",
                    "Endast minne: \(configuration.isStoredInMemoryOnly ? "Ja" : "Nej")",
                    "URL: \(configuration.url.standardizedFileURL.path)"
                ]
            }
            // Directory enumeration and full SQLite table counts can be expensive on
            // larger stores. Keep that forensic work off the main actor so opening
            // diagnostics never freezes the profile/navigation UI.
            let storageReport = await Task.detached(priority: .utility) {
                let inventory = Self.inspectStorageFiles(near: storeURLs)
                let sqlite = storeURLs.flatMap { Self.inspectSQLite(at: $0) }
                return (inventory, sqlite)
            }.value
            fileInventory = storageReport.0
            sqliteInspection = storageReport.1
            checkedAt = .now
            isChecking = false
        }
    }

    nonisolated private static func inspectStorageFiles(near storeURLs: [URL]) -> [String] {
        let manager = FileManager.default
        var directories = Set<URL>()
        for storeURL in storeURLs { directories.insert(storeURL.deletingLastPathComponent()) }
        if let appSupport = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            directories.insert(appSupport)
            directories.insert(appSupport.appendingPathComponent("Watchlist", isDirectory: true))
        }
        if let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first {
            directories.insert(documents)
        }

        var output: [String] = []
        let legacyGroupID = "group.3090daa7b8d8c75c.4"
        if let groupURL = manager.containerURL(forSecurityApplicationGroupIdentifier: legacyGroupID) {
            let groupSupport = groupURL.appendingPathComponent("Library/Application Support", isDirectory: true)
            directories.insert(groupSupport)
            output.append("Known legacy App Group \(legacyGroupID): access available")
        } else {
            output.append("Known legacy App Group \(legacyGroupID): no access from this app installation (this does not prove that the container is missing)")
        }
        for directory in directories.sorted(by: { $0.path < $1.path }) {
            output.append("Mapp: " + directory.path)
            guard let urls = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else {
                output.append("  Could not read directory contents")
                continue
            }
            let candidates = urls.filter { url in
                let name = url.lastPathComponent.lowercased()
                return name.contains("default.store") || name.hasSuffix(".sqlite") || name.hasSuffix(".sqlite-wal") || name.hasSuffix(".sqlite-shm") || name.contains("swiftdata") || name.contains("watchlist")
            }
            if candidates.isEmpty { output.append("  Inga tydliga SwiftData-/SQLite-filer hittades") }
            for url in candidates.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let size = values?.fileSize.map { String($0) + " bytes" } ?? "storlek unknown"
                let modified = values?.contentModificationDate?.formatted(date: .numeric, time: .standard) ?? "unknown date"
                output.append("  \(url.lastPathComponent) · \(size) · modified \(modified)")
            }
        }
        return output
    }
    /// Creates a consistent SQLite snapshot through the backup API.
    /// The source database is opened read-only; only a temporary destination is written.
    nonisolated private static func makeReadOnlySnapshot(at sourceURL: URL) throws -> Data {
        var source: OpaquePointer?
        let sourceFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        let sourceResult = sqlite3_open_v2(sourceURL.path, &source, sourceFlags, nil)
        guard sourceResult == SQLITE_OK, let source else {
            let message = source.map { String(cString: sqlite3_errmsg($0)) } ?? "Could not open source database"
            if let source { sqlite3_close(source) }
            throw NSError(domain: "WatchlistDiagnostics", code: Int(sourceResult),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
        defer { sqlite3_close(source) }

        let destinationURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("watchlist-snapshot-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: destinationURL) }

        var destination: OpaquePointer?
        let destinationResult = sqlite3_open_v2(
            destinationURL.path, &destination,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil
        )
        guard destinationResult == SQLITE_OK, let destination else {
            let message = destination.map { String(cString: sqlite3_errmsg($0)) } ?? "Could not create destination database"
            if let destination { sqlite3_close(destination) }
            throw NSError(domain: "WatchlistDiagnostics", code: Int(destinationResult),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
        defer { sqlite3_close(destination) }

        guard let backup = sqlite3_backup_init(destination, "main", source, "main") else {
            throw NSError(domain: "WatchlistDiagnostics", code: Int(sqlite3_errcode(destination)),
                          userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(destination))])
        }
        // A live SwiftData store may briefly hold a write lock. Retry transient
        // BUSY/LOCKED responses instead of failing a valid export immediately.
        var stepResult: Int32 = SQLITE_OK
        var retries = 0
        repeat {
            stepResult = sqlite3_backup_step(backup, 256)
            if stepResult == SQLITE_BUSY || stepResult == SQLITE_LOCKED {
                retries += 1
                if retries <= 20 {
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
        } while (stepResult == SQLITE_OK ||
                 stepResult == SQLITE_BUSY ||
                 stepResult == SQLITE_LOCKED) && retries <= 20

        let finishResult = sqlite3_backup_finish(backup)
        guard stepResult == SQLITE_DONE, finishResult == SQLITE_OK else {
            throw NSError(domain: "WatchlistDiagnostics", code: Int(stepResult),
                          userInfo: [NSLocalizedDescriptionKey: "SQLite-kopieringen misslyckades (steg \(stepResult), avslut \(finishResult))."])
        }
        return try Data(contentsOf: destinationURL, options: [.mappedIfSafe])
    }

    /// Opens the active SQLite store read-only and reports raw table row counts.
    /// This does not write, migrate, checkpoint, or alter the database.
    nonisolated private static func inspectSQLite(at url: URL) -> [String] {
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        let openResult = sqlite3_open_v2(url.path, &database, flags, nil)
        guard openResult == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Could not open file"
            if let database { sqlite3_close(database) }
            return ["SQLite could not be opened: \(message) (kod \(openResult))"]
        }
        defer { sqlite3_close(database) }

        var statement: OpaquePointer?
        let schemaSQL = "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name"
        guard sqlite3_prepare_v2(database, schemaSQL, -1, &statement, nil) == SQLITE_OK, let statement else {
            return ["Could not read SQLite tables: \(String(cString: sqlite3_errmsg(database)))"]
        }
        defer { sqlite3_finalize(statement) }

        var output = ["SQLite-tabeller:"]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let namePointer = sqlite3_column_text(statement, 0) else { continue }
            let tableName = String(cString: namePointer)
            let safeName = tableName.replacingOccurrences(of: "\"", with: "\"\"")
            let countSQL = "SELECT COUNT(*) FROM \"\(safeName)\""
            var countStatement: OpaquePointer?
            let prepareResult = sqlite3_prepare_v2(database, countSQL, -1, &countStatement, nil)
            if prepareResult == SQLITE_OK, let countStatement {
                let stepResult = sqlite3_step(countStatement)
                if stepResult == SQLITE_ROW {
                    output.append("\(tableName): \(sqlite3_column_int64(countStatement, 0))")
                } else {
                    output.append("\(tableName): could not count rows (code \(stepResult))")
                }
                sqlite3_finalize(countStatement)
            } else {
                output.append("\(tableName): could not read (code \(prepareResult))")
            }
        }
        if output.count == 1 { output.append("Inga tabeller hittades") }

        // Read-only SQLite page statistics can reveal free space left by deleted rows.
        output.append("SQLite-sidstatistik:")
        for pragma in ["page_count", "page_size", "freelist_count", "journal_mode"] {
            if let value = readSingleValue(database, sql: "PRAGMA \(pragma)") {
                output.append("\(pragma): \(value)")
            } else {
                output.append("\(pragma): could not be read")
            }
        }
        if let integrity = readSingleValue(database, sql: "PRAGMA integrity_check") {
            output.append("integrity_check: \(integrity)")
        }

        // Z_PRIMARYKEY allocation values may show whether model rows existed previously.
        output.append("SwiftData Z_PRIMARYKEY:")
        var primaryStatement: OpaquePointer?
        if sqlite3_prepare_v2(database, "SELECT * FROM Z_PRIMARYKEY ORDER BY Z_ENT", -1, &primaryStatement, nil) == SQLITE_OK,
           let primaryStatement {
            let columnCount = Int(sqlite3_column_count(primaryStatement))
            let columnNames = (0..<columnCount).map { String(cString: sqlite3_column_name(primaryStatement, Int32($0))) }
            output.append("Kolumner: " + columnNames.joined(separator: ", "))
            while sqlite3_step(primaryStatement) == SQLITE_ROW {
                let values = (0..<columnCount).map { index -> String in
                    guard let value = sqlite3_column_text(primaryStatement, Int32(index)) else { return "NULL" }
                    return String(cString: value)
                }
                output.append(values.joined(separator: " | "))
            }
            sqlite3_finalize(primaryStatement)
        } else {
            if let primaryStatement { sqlite3_finalize(primaryStatement) }
            output.append("Could not read Z_PRIMARYKEY")
        }
        return output
    }

    nonisolated private static func readSingleValue(_ database: OpaquePointer, sql: String) -> String? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let value = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: value)
    }

    private func check(_ name: String, operation: () throws -> Int) -> DiagnosticRow {
        do {
            return DiagnosticRow(name: name, count: try operation(), error: nil)
        } catch {
            let nsError = error as NSError
            return DiagnosticRow(
                name: name,
                count: nil,
                error: "\(nsError.localizedDescription) [\(nsError.domain), kod \(nsError.code)]"
            )
        }
    }
}


private struct PersistenceSnapshotDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
