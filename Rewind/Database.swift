import Foundation
import SQLite3

nonisolated(unsafe) private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

actor Database {
    static let shared = Database()

    // nonisolated(unsafe) lets init() write to db before actor isolation kicks in.
    // All subsequent access goes through actor-serialized methods, maintaining thread safety.
    nonisolated(unsafe) private var db: OpaquePointer?

    init() {
        openDB()
        setupSchema()
    }

    // MARK: - Setup (nonisolated — called only from init before any concurrent access)

    nonisolated private func openDB() {
        let dir = appSupportDirURL()
        let path = dir.appendingPathComponent("rewind.db").path
        guard sqlite3_open(path, &db) == SQLITE_OK else { return }
        sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA foreign_keys=ON;", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA synchronous=NORMAL;", nil, nil, nil)
    }

    nonisolated private func setupSchema() {
        let ddl = """
        CREATE TABLE IF NOT EXISTS screenshots (
            id            TEXT    PRIMARY KEY,
            timestamp     REAL    NOT NULL,
            image_path    TEXT    NOT NULL,
            thumbnail_path TEXT   NOT NULL,
            ocr_text      TEXT    NOT NULL DEFAULT '',
            active_app    TEXT    NOT NULL DEFAULT '',
            bundle_id     TEXT    NOT NULL DEFAULT '',
            window_title  TEXT    NOT NULL DEFAULT '',
            browser_url   TEXT,
            tab_name      TEXT,
            display_number INTEGER NOT NULL DEFAULT 0
        );

        CREATE VIRTUAL TABLE IF NOT EXISTS screenshots_fts USING fts5(
            id UNINDEXED,
            ocr_text,
            active_app,
            window_title,
            browser_url,
            content=screenshots,
            content_rowid=rowid
        );

        CREATE TRIGGER IF NOT EXISTS ss_ai AFTER INSERT ON screenshots BEGIN
            INSERT INTO screenshots_fts(rowid, id, ocr_text, active_app, window_title, browser_url)
            VALUES (new.rowid, new.id, new.ocr_text, new.active_app, new.window_title, coalesce(new.browser_url,''));
        END;

        CREATE TRIGGER IF NOT EXISTS ss_ad AFTER DELETE ON screenshots BEGIN
            INSERT INTO screenshots_fts(screenshots_fts, rowid, id, ocr_text, active_app, window_title, browser_url)
            VALUES ('delete', old.rowid, old.id, old.ocr_text, old.active_app, old.window_title, coalesce(old.browser_url,''));
        END;

        CREATE TABLE IF NOT EXISTS embeddings (
            screenshot_id TEXT PRIMARY KEY,
            feature_print BLOB NOT NULL,
            FOREIGN KEY (screenshot_id) REFERENCES screenshots(id) ON DELETE CASCADE
        );
        """
        sqlite3_exec(db, ddl, nil, nil, nil)
    }

    // MARK: - Write

    func insert(screenshot: Screenshot, featurePrint: Data? = nil) {
        let sql = """
        INSERT OR REPLACE INTO screenshots
        (id, timestamp, image_path, thumbnail_path, ocr_text, active_app, bundle_id,
         window_title, browser_url, tab_name, display_number)
        VALUES (?,?,?,?,?,?,?,?,?,?,?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, 1, screenshot.id.uuidString)
        sqlite3_bind_double(stmt, 2, screenshot.timestamp.timeIntervalSince1970)
        bindText(stmt, 3, screenshot.imagePath)
        bindText(stmt, 4, screenshot.thumbnailPath)
        bindText(stmt, 5, screenshot.ocrText)
        bindText(stmt, 6, screenshot.activeApp)
        bindText(stmt, 7, screenshot.bundleID)
        bindText(stmt, 8, screenshot.windowTitle)
        bindNullable(stmt, 9, screenshot.browserURL)
        bindNullable(stmt, 10, screenshot.tabName)
        sqlite3_bind_int(stmt, 11, Int32(screenshot.displayNumber))
        sqlite3_step(stmt)

        if let fp = featurePrint {
            let embSQL = "INSERT OR REPLACE INTO embeddings (screenshot_id, feature_print) VALUES (?,?);"
            var embStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, embSQL, -1, &embStmt, nil) == SQLITE_OK {
                defer { sqlite3_finalize(embStmt) }
                bindText(embStmt, 1, screenshot.id.uuidString)
                fp.withUnsafeBytes { ptr in
                    _ = sqlite3_bind_blob(embStmt, 2, ptr.baseAddress, Int32(fp.count), SQLITE_TRANSIENT)
                }
                sqlite3_step(embStmt)
            }
        }
    }

    func delete(id: UUID) {
        if let ss = fetchById(id) {
            try? FileManager.default.removeItem(atPath: ss.imagePath)
            try? FileManager.default.removeItem(atPath: ss.thumbnailPath)
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM screenshots WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id.uuidString)
        sqlite3_step(stmt)
    }

    func deleteRange(start: Date, end: Date) {
        var pathStmt: OpaquePointer?
        let pathSQL = "SELECT image_path, thumbnail_path FROM screenshots WHERE timestamp BETWEEN ? AND ?;"
        if sqlite3_prepare_v2(db, pathSQL, -1, &pathStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(pathStmt) }
            sqlite3_bind_double(pathStmt, 1, start.timeIntervalSince1970)
            sqlite3_bind_double(pathStmt, 2, end.timeIntervalSince1970)
            while sqlite3_step(pathStmt) == SQLITE_ROW {
                try? FileManager.default.removeItem(atPath: colText(pathStmt, 0))
                try? FileManager.default.removeItem(atPath: colText(pathStmt, 1))
            }
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM screenshots WHERE timestamp BETWEEN ? AND ?;", -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, start.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, end.timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    // MARK: - Read

    func search(query: String, filter: SearchFilter?, limit: Int = 60) -> [Screenshot] {
        var conditions: [String] = []
        var bindings: [(index: Int32, value: BindValue)] = []
        var idx: Int32 = 1

        if !query.isEmpty {
            conditions.append("s.id IN (SELECT id FROM screenshots_fts WHERE screenshots_fts MATCH ?)")
            bindings.append((idx, .text(query + "*")))
            idx += 1
        }
        if let app = filter?.app, !app.isEmpty {
            conditions.append("s.active_app = ?")
            bindings.append((idx, .text(app)))
            idx += 1
        }
        if let start = filter?.startDate {
            conditions.append("s.timestamp >= ?")
            bindings.append((idx, .real(start.timeIntervalSince1970)))
            idx += 1
        }
        if let end = filter?.endDate {
            conditions.append("s.timestamp <= ?")
            bindings.append((idx, .real(end.timeIntervalSince1970)))
            idx += 1
        }
        if let url = filter?.urlContains, !url.isEmpty {
            conditions.append("s.browser_url LIKE ?")
            bindings.append((idx, .text("%\(url)%")))
            idx += 1
        }

        let whereClause = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        let sql = """
        SELECT s.id, s.timestamp, s.image_path, s.thumbnail_path, s.ocr_text,
               s.active_app, s.bundle_id, s.window_title, s.browser_url, s.tab_name, s.display_number
        FROM screenshots s
        \(whereClause)
        ORDER BY s.timestamp DESC
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        for bv in bindings {
            switch bv.value {
            case .text(let s): bindText(stmt, bv.index, s)
            case .real(let d): sqlite3_bind_double(stmt, bv.index, d)
            }
        }
        sqlite3_bind_int(stmt, idx, Int32(limit))

        return readAll(stmt)
    }

    func recent(limit: Int = 100) -> [Screenshot] {
        let sql = """
        SELECT id, timestamp, image_path, thumbnail_path, ocr_text,
               active_app, bundle_id, window_title, browser_url, tab_name, display_number
        FROM screenshots ORDER BY timestamp DESC LIMIT ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))
        return readAll(stmt)
    }

    func distinctApps() -> [(name: String, bundleID: String)] {
        let sql = "SELECT DISTINCT active_app, bundle_id FROM screenshots WHERE active_app != '' ORDER BY active_app;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var results: [(String, String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append((colText(stmt, 0), colText(stmt, 1)))
        }
        return results
    }

    func totalCount() -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM screenshots;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        sqlite3_step(stmt)
        return Int(sqlite3_column_int(stmt, 0))
    }

    func featurePrint(for id: UUID) -> Data? {
        let sql = "SELECT feature_print FROM embeddings WHERE screenshot_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id.uuidString)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let ptr = sqlite3_column_blob(stmt, 0) else { return nil }
        return Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, 0)))
    }

    func screenshotsDir() -> URL {
        let dir = appSupportDirURL().appendingPathComponent("Screenshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func deleteOlderThan(days: Int) -> Int {
        guard days > 0 else { return 0 }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        var count = 0
        var pathStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT image_path, thumbnail_path FROM screenshots WHERE timestamp < ?;", -1, &pathStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(pathStmt) }
            sqlite3_bind_double(pathStmt, 1, cutoff.timeIntervalSince1970)
            while sqlite3_step(pathStmt) == SQLITE_ROW {
                try? FileManager.default.removeItem(atPath: colText(pathStmt, 0))
                try? FileManager.default.removeItem(atPath: colText(pathStmt, 1))
                count += 1
            }
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM screenshots WHERE timestamp < ?;", -1, &stmt, nil) == SQLITE_OK else { return count }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, cutoff.timeIntervalSince1970)
        sqlite3_step(stmt)
        return count
    }

    func deleteAll() {
        let dir = screenshotsDir()
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        sqlite3_exec(db, "DELETE FROM screenshots;", nil, nil, nil)
        sqlite3_exec(db, "DELETE FROM embeddings;", nil, nil, nil)
        sqlite3_exec(db, "VACUUM;", nil, nil, nil)
    }

    func storageStats() -> StorageStats {
        let count = totalCount()
        let dir = screenshotsDir()
        var bytes: Int64 = 0
        let keys: [URLResourceKey] = [.fileSizeKey]
        if let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) {
            for case let url as URL in enumerator {
                bytes += Int64((try? url.resourceValues(forKeys: Set(keys)))?.fileSize ?? 0)
            }
        }
        return StorageStats(screenshotCount: count, totalBytes: bytes)
    }

    // MARK: - Private Helpers

    private enum BindValue {
        case text(String)
        case real(Double)
    }

    private func fetchById(_ id: UUID) -> Screenshot? {
        let sql = """
        SELECT id, timestamp, image_path, thumbnail_path, ocr_text,
               active_app, bundle_id, window_title, browser_url, tab_name, display_number
        FROM screenshots WHERE id = ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id.uuidString)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readOne(stmt)
    }

    private func readAll(_ stmt: OpaquePointer?) -> [Screenshot] {
        var results: [Screenshot] = []
        while sqlite3_step(stmt) == SQLITE_ROW { results.append(readOne(stmt)) }
        return results
    }

    private func readOne(_ stmt: OpaquePointer?) -> Screenshot {
        Screenshot(
            id: UUID(uuidString: colText(stmt, 0)) ?? UUID(),
            timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1)),
            imagePath: colText(stmt, 2),
            thumbnailPath: colText(stmt, 3),
            ocrText: colText(stmt, 4),
            activeApp: colText(stmt, 5),
            bundleID: colText(stmt, 6),
            windowTitle: colText(stmt, 7),
            browserURL: colOptText(stmt, 8),
            tabName: colOptText(stmt, 9),
            displayNumber: Int(sqlite3_column_int(stmt, 10))
        )
    }

    private func colText(_ stmt: OpaquePointer?, _ col: Int32) -> String {
        guard let cstr = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: cstr)
    }

    private func colOptText(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL,
              let cstr = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: cstr)
    }

    private func bindText(_ stmt: OpaquePointer?, _ col: Int32, _ text: String) {
        sqlite3_bind_text(stmt, col, text, -1, SQLITE_TRANSIENT)
    }

    private func bindNullable(_ stmt: OpaquePointer?, _ col: Int32, _ text: String?) {
        if let t = text { sqlite3_bind_text(stmt, col, t, -1, SQLITE_TRANSIENT) }
        else { sqlite3_bind_null(stmt, col) }
    }

    nonisolated private func appSupportDirURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Rewind")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
