import AppKit
import CryptoKit
import Foundation
import ImageIO
import OSLog
import SQLite3

private nonisolated let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public nonisolated enum ClipboardFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case text = "文字"
    case image = "图片"

    public var id: String { rawValue }
}

public nonisolated struct ClipboardPage: Sendable {
    public let items: [ClipboardItem]
    public let totalMatchingCount: Int
    public let hasMore: Bool
}

public actor ClipboardStore {
    public static let shared = ClipboardStore()

    /// Safety limits to prevent unbounded memory/disk usage on giant copies.
    public static let maxTextBytes: Int = 2 * 1024 * 1024       // 2 MB
    public static let maxImageBytes: Int = 25 * 1024 * 1024     // 25 MB
    public static let maxStoredItems: Int = 5_000

    private let logger = Logger(subsystem: "com.h3r4.zap", category: "ClipboardStore")
    private var db: OpaquePointer?
    public nonisolated let imagesDirectory: URL
    private let dbURL: URL
    private let maxItemsCap: Int

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let baseDir = appSupport.appendingPathComponent("Zap", isDirectory: true)
        self.maxItemsCap = Self.maxStoredItems
        let imgDir = baseDir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imgDir, withIntermediateDirectories: true)

        self.imagesDirectory = imgDir
        self.dbURL = baseDir.appendingPathComponent("clipboard.sqlite")

        var handle: OpaquePointer?
        if sqlite3_open(dbURL.path, &handle) == SQLITE_OK {
            self.db = handle
            Self.configureAndMigrate(db: handle)
        } else {
            if let handle { sqlite3_close(handle) }
            logger.error("Failed to open SQLite database at \(self.dbURL.path, privacy: .public)")
        }
    }

    /// Designated initializer for isolated storage (e.g., unit tests).
    public init(directoryURL: URL, maxItemsCap: Int = ClipboardStore.maxStoredItems) {
        self.maxItemsCap = maxItemsCap
        let imgDir = directoryURL.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imgDir, withIntermediateDirectories: true)

        self.imagesDirectory = imgDir
        self.dbURL = directoryURL.appendingPathComponent("clipboard.sqlite")

        var handle: OpaquePointer?
        if sqlite3_open(dbURL.path, &handle) == SQLITE_OK {
            self.db = handle
            Self.configureAndMigrate(db: handle)
        } else {
            if let handle { sqlite3_close(handle) }
            logger.error("Failed to open SQLite database at \(self.dbURL.path, privacy: .public)")
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private static func configureAndMigrate(db: OpaquePointer?) {
        guard let db else { return }
        sqlite3_exec(db, "PRAGMA busy_timeout=3000;", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA synchronous=NORMAL;", nil, nil, nil)
        let sql = """
        CREATE TABLE IF NOT EXISTS clipboard_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            text_content TEXT,
            image_file TEXT,
            thumb_file TEXT,
            image_width INTEGER,
            image_height INTEGER,
            byte_size INTEGER NOT NULL,
            content_hash TEXT NOT NULL UNIQUE,
            created_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_clipboard_created_at ON clipboard_items(created_at DESC);
        CREATE INDEX IF NOT EXISTS idx_clipboard_kind_created_at ON clipboard_items(kind, created_at DESC);
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    // MARK: - Save Text / Image

    @discardableResult
    public func saveText(_ text: String) -> Bool {
        guard let db else { return false }
        let trimmedCheck = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCheck.isEmpty else { return false }

        let data = Data(text.utf8)
        guard data.count <= Self.maxTextBytes else {
            logger.info("Skipping oversized clipboard text (\(data.count) bytes)")
            return false
        }

        let hash = sha256Hex(data)
        let now = Date().timeIntervalSince1970

        if updateTimestampIfExists(hash: hash, now: now) {
            return true
        }

        let sql = """
        INSERT INTO clipboard_items (kind, text_content, byte_size, content_hash, created_at)
        VALUES ('text', ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            logSQLiteError("prepare saveText")
            return false
        }

        sqlite3_bind_text(stmt, 1, text, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 2, Int64(data.count))
        sqlite3_bind_text(stmt, 3, hash, -1, SQLITE_TRANSIENT)
        sqlite3_bind_double(stmt, 4, now)

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            logSQLiteError("step saveText")
            return false
        }

        enforceMaxItemCap()
        return true
    }

    @discardableResult
    public func saveImageData(_ rawData: Data, isPNG: Bool) -> Bool {
        guard let db else { return false }
        guard !rawData.isEmpty, rawData.count <= Self.maxImageBytes else {
            logger.info("Skipping empty or oversized raw clipboard image (\(rawData.count) bytes)")
            return false
        }

        let pngData: Data
        if isPNG {
            pngData = rawData
        } else {
            guard let rep = NSBitmapImageRep(data: rawData),
                  let converted = rep.representation(using: .png, properties: [:]) else {
                return false
            }
            pngData = converted
        }

        guard !pngData.isEmpty, pngData.count <= Self.maxImageBytes else {
            logger.info("Skipping oversized PNG clipboard image (\(pngData.count) bytes)")
            return false
        }
        let hash = sha256Hex(pngData)
        let now = Date().timeIntervalSince1970

        if updateTimestampIfExists(hash: hash, now: now) {
            return true
        }

        // Inspect dimensions and generate lightweight thumbnail via ImageIO
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil) else {
            return false
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard width > 0, height > 0 else { return false }

        let baseName = String(hash.prefix(24))
        let imageFileName = "\(baseName).png"
        let thumbFileName = "\(baseName)_thumb.jpg"

        let imageURL = imagesDirectory.appendingPathComponent(imageFileName)
        let thumbURL = imagesDirectory.appendingPathComponent(thumbFileName)

        do {
            try pngData.write(to: imageURL, options: .atomic)
        } catch {
            logger.error("Failed to write clipboard image file: \(error.localizedDescription, privacy: .public)")
            return false
        }

        var savedThumbName: String? = nil
        if let thumbData = makeThumbnailJPEG(from: source, maxPixelSize: 180) {
            if (try? thumbData.write(to: thumbURL, options: .atomic)) != nil {
                savedThumbName = thumbFileName
            }
        }

        func cleanupWrittenFiles() {
            try? FileManager.default.removeItem(at: imageURL)
            if let savedThumbName {
                try? FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(savedThumbName))
            }
        }

        let sql = """
        INSERT INTO clipboard_items (kind, image_file, thumb_file, image_width, image_height, byte_size, content_hash, created_at)
        VALUES ('image', ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            logSQLiteError("prepare saveImageData")
            cleanupWrittenFiles()
            return false
        }

        sqlite3_bind_text(stmt, 1, imageFileName, -1, SQLITE_TRANSIENT)
        if let savedThumbName {
            sqlite3_bind_text(stmt, 2, savedThumbName, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, 2)
        }
        sqlite3_bind_int(stmt, 3, Int32(width))
        sqlite3_bind_int(stmt, 4, Int32(height))
        sqlite3_bind_int64(stmt, 5, Int64(pngData.count))
        sqlite3_bind_text(stmt, 6, hash, -1, SQLITE_TRANSIENT)
        sqlite3_bind_double(stmt, 7, now)

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            logSQLiteError("step saveImageData")
            cleanupWrittenFiles()
            return false
        }

        enforceMaxItemCap()
        return true
    }

    // MARK: - Query & Search

    public func fetchItems(
        query rawQuery: String = "",
        filter: ClipboardFilter = .all,
        limit: Int = 300,
        offset: Int = 0
    ) -> [ClipboardItem] {
        fetchPage(query: rawQuery, filter: filter, limit: limit, offset: offset).items
    }

    public func fetchPage(
        query rawQuery: String = "",
        filter: ClipboardFilter = .all,
        limit: Int = 100,
        offset: Int = 0
    ) -> ClipboardPage {
        guard let db else {
            return ClipboardPage(items: [], totalMatchingCount: 0, hasMore: false)
        }
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        var conditions: [String] = []
        var whereBindStrings: [String] = []
        var orderBindStrings: [String] = []
        var orderByClause = "ORDER BY created_at DESC"

        switch filter {
        case .all:
            break
        case .text:
            conditions.append("kind = 'text'")
        case .image:
            conditions.append("kind = 'image'")
        }

        if !trimmed.isEmpty {
            let lowered = trimmed.lowercased()
            let matchesImageKeyword = lowered == "图片" || lowered == "image" || lowered == "img" || lowered == "png"
            if matchesImageKeyword {
                conditions.append("(kind = 'image' OR (kind = 'text' AND text_content LIKE ? ESCAPE '\\'))")
            } else {
                conditions.append("(kind = 'text' AND text_content LIKE ? ESCAPE '\\')")
            }
            let escaped = trimmed
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            whereBindStrings.append("%\(escaped)%")

            orderByClause = """
            ORDER BY
                CASE
                    WHEN kind = 'text' AND lower(trim(text_content, char(9, 10, 13, 32))) = ? THEN 0
                    WHEN kind = 'text' AND trim(text_content, char(9, 10, 13, 32)) LIKE ? ESCAPE '\\' THEN 1
                    WHEN kind = 'image' THEN 2
                    WHEN kind = 'text' AND (
                        text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                        OR text_content LIKE ? ESCAPE '\\'
                    ) THEN 2
                    ELSE 3
                END ASC,
                created_at DESC
            """
            orderBindStrings = [
                lowered,
                "\(escaped)%",
                "% \(escaped)%",
                "%\n\(escaped)%",
                "%\t\(escaped)%",
                "%/\(escaped)%",
                "%-\(escaped)%",
                "%\\_\(escaped)%",
                "%.\(escaped)%",
                "%:\(escaped)%"
            ]
        }

        let whereClause = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")

        // 1. Exact total matching count
        let countSQL = "SELECT COUNT(*) FROM clipboard_items \(whereClause);"
        var totalCount = 0
        var countStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, countSQL, -1, &countStmt, nil) == SQLITE_OK {
            var idx: Int32 = 1
            for str in whereBindStrings {
                sqlite3_bind_text(countStmt, idx, str, -1, SQLITE_TRANSIENT)
                idx += 1
            }
            if sqlite3_step(countStmt) == SQLITE_ROW {
                totalCount = Int(sqlite3_column_int64(countStmt, 0))
            }
        }
        sqlite3_finalize(countStmt)

        // 2. Requested page
        let sql = """
        SELECT id, kind, text_content, image_file, thumb_file, image_width, image_height, byte_size, content_hash, created_at
        FROM clipboard_items
        \(whereClause)
        \(orderByClause)
        LIMIT ? OFFSET ?;
        """

        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            logSQLiteError("prepare fetchPage")
            return ClipboardPage(items: [], totalMatchingCount: totalCount, hasMore: false)
        }

        var bindIdx: Int32 = 1
        for str in whereBindStrings {
            sqlite3_bind_text(stmt, bindIdx, str, -1, SQLITE_TRANSIENT)
            bindIdx += 1
        }
        for str in orderBindStrings {
            sqlite3_bind_text(stmt, bindIdx, str, -1, SQLITE_TRANSIENT)
            bindIdx += 1
        }
        sqlite3_bind_int(stmt, bindIdx, Int32(limit))
        sqlite3_bind_int(stmt, bindIdx + 1, Int32(offset))

        var items: [ClipboardItem] = []
        items.reserveCapacity(min(limit, max(0, totalCount - offset)))
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            let kindRaw = columnString(stmt, 1) ?? "text"
            let kind = ClipboardItemKind(rawValue: kindRaw) ?? .text
            let textContent = columnString(stmt, 2)
            let imageFile = columnString(stmt, 3)
            let thumbFile = columnString(stmt, 4)
            let width = sqlite3_column_type(stmt, 5) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 5))
            let height = sqlite3_column_type(stmt, 6) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 6))
            let byteSize = Int(sqlite3_column_int64(stmt, 7))
            let hash = columnString(stmt, 8) ?? ""
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 9))

            items.append(
                ClipboardItem(
                    id: id,
                    kind: kind,
                    textContent: textContent,
                    imageFileName: imageFile,
                    thumbnailFileName: thumbFile,
                    imageWidth: width,
                    imageHeight: height,
                    byteSize: byteSize,
                    contentHash: hash,
                    createdAt: createdAt
                )
            )
        }
        let hasMore = (offset + items.count) < totalCount
        return ClipboardPage(items: items, totalMatchingCount: totalCount, hasMore: hasMore)
    }

    public func itemCount() -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM clipboard_items;", -1, &stmt, nil) == SQLITE_OK else {
            return 0
        }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return Int(sqlite3_column_int64(stmt, 0))
        }
        return 0
    }

    // MARK: - Delete & Retention Pruning

    public func deleteItem(id: Int64) {
        guard let db else { return }

        let selectSQL = "SELECT image_file, thumb_file FROM clipboard_items WHERE id = ?;"
        var selectStmt: OpaquePointer?
        var filesToRemove: [String] = []
        if sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil) == SQLITE_OK {
            sqlite3_bind_int64(selectStmt, 1, id)
            if sqlite3_step(selectStmt) == SQLITE_ROW {
                if let img = columnString(selectStmt, 0) { filesToRemove.append(img) }
                if let thumb = columnString(selectStmt, 1) { filesToRemove.append(thumb) }
            }
        }
        sqlite3_finalize(selectStmt)

        let deleteSQL = "DELETE FROM clipboard_items WHERE id = ?;"
        var delStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, deleteSQL, -1, &delStmt, nil) == SQLITE_OK {
            sqlite3_bind_int64(delStmt, 1, id)
            sqlite3_step(delStmt)
        }
        sqlite3_finalize(delStmt)

        removeFiles(filesToRemove)
    }

    public func clearAll() {
        guard let db else { return }
        sqlite3_exec(db, "DELETE FROM clipboard_items;", nil, nil, nil)
        sqlite3_exec(db, "VACUUM;", nil, nil, nil)

        if let files = try? FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path) {
            removeFiles(files)
        }
    }

    public func prune(retention: ClipboardRetention) {
        guard let db, let interval = retention.timeInterval else { return }
        let cutoff = Date().timeIntervalSince1970 - interval

        var filesToRemove: [String] = []
        let selectSQL = "SELECT image_file, thumb_file FROM clipboard_items WHERE created_at < ?;"
        var selectStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil) == SQLITE_OK {
            sqlite3_bind_double(selectStmt, 1, cutoff)
            while sqlite3_step(selectStmt) == SQLITE_ROW {
                if let img = columnString(selectStmt, 0) { filesToRemove.append(img) }
                if let thumb = columnString(selectStmt, 1) { filesToRemove.append(thumb) }
            }
        }
        sqlite3_finalize(selectStmt)

        let deleteSQL = "DELETE FROM clipboard_items WHERE created_at < ?;"
        var delStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, deleteSQL, -1, &delStmt, nil) == SQLITE_OK {
            sqlite3_bind_double(delStmt, 1, cutoff)
            sqlite3_step(delStmt)
        }
        sqlite3_finalize(delStmt)

        removeFiles(filesToRemove)
    }

    public nonisolated func imageURL(for fileName: String) -> URL {
        imagesDirectory.appendingPathComponent(fileName)
    }

    // MARK: - Helpers

    private func enforceMaxItemCap() {
        guard let db, maxItemsCap > 0 else { return }
        let current = itemCount()
        guard current > maxItemsCap else { return }

        let overflow = current - maxItemsCap
        var idsToDelete: [Int64] = []
        var filesToRemove: [String] = []

        let selectSQL = """
        SELECT id, image_file, thumb_file
        FROM clipboard_items
        ORDER BY created_at ASC
        LIMIT ?;
        """
        var selectStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil) == SQLITE_OK {
            sqlite3_bind_int(selectStmt, 1, Int32(overflow))
            while sqlite3_step(selectStmt) == SQLITE_ROW {
                idsToDelete.append(sqlite3_column_int64(selectStmt, 0))
                if let img = columnString(selectStmt, 1) { filesToRemove.append(img) }
                if let thumb = columnString(selectStmt, 2) { filesToRemove.append(thumb) }
            }
        }
        sqlite3_finalize(selectStmt)

        guard !idsToDelete.isEmpty else { return }
        let deleteSQL = "DELETE FROM clipboard_items WHERE id = ?;"
        var delStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, deleteSQL, -1, &delStmt, nil) == SQLITE_OK {
            for id in idsToDelete {
                sqlite3_bind_int64(delStmt, 1, id)
                sqlite3_step(delStmt)
                sqlite3_reset(delStmt)
            }
        }
        sqlite3_finalize(delStmt)
        removeFiles(filesToRemove)
    }

    private func updateTimestampIfExists(hash: String, now: Double) -> Bool {
        guard let db else { return false }
        let sql = "UPDATE clipboard_items SET created_at = ? WHERE content_hash = ?;"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        sqlite3_bind_double(stmt, 1, now)
        sqlite3_bind_text(stmt, 2, hash, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return false }
        return sqlite3_changes(db) > 0
    }

    private func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    private func removeFiles(_ fileNames: [String]) {
        let fm = FileManager.default
        for name in fileNames {
            let url = imagesDirectory.appendingPathComponent(name)
            try? fm.removeItem(at: url)
        }
    }

    private func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func logSQLiteError(_ context: String) {
        if let db, let cMsg = sqlite3_errmsg(db) {
            let msg = String(cString: cMsg)
            logger.error("SQLite error during \(context, privacy: .public): \(msg, privacy: .public)")
        }
    }

    private func makeThumbnailJPEG(from source: CGImageSource, maxPixelSize: Int) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.78])
    }
}
