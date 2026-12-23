import Foundation
import CSQLite

public final class LocalDatabase: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    public let url: URL

    public init(url: URL) throws {
        self.url = url
        let path = url.lastPathComponent == ":memory:" ? ":memory:" : url.path
        if path != ":memory:" { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw DatabaseError.operation("Could not open the local library.")
        }
        sqlite3_busy_timeout(db, 3000)
        try execute("PRAGMA foreign_keys=ON")
        try execute("PRAGMA journal_mode=WAL")
        try execute("CREATE TABLE IF NOT EXISTS profiles (id TEXT PRIMARY KEY, name TEXT NOT NULL, avatar INTEGER NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS library (profile_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE, media_id TEXT NOT NULL, added REAL NOT NULL, PRIMARY KEY(profile_id,media_id))")
        try execute("CREATE TABLE IF NOT EXISTS progress (profile_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE, media_id TEXT NOT NULL, position REAL NOT NULL, duration REAL NOT NULL, updated REAL NOT NULL, PRIMARY KEY(profile_id,media_id))")
        try execute("CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS catalog (id TEXT PRIMARY KEY, payload TEXT NOT NULL)")
        try execute("PRAGMA user_version=1")
    }
    deinit { sqlite3_close(db) }

    public static func defaultURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Nocturne", isDirectory: true).appendingPathComponent("library.sqlite")
    }

    public func profiles() throws -> [Profile] {
        try query("SELECT id,name,avatar FROM profiles ORDER BY rowid").map {
            Profile(id: $0[0], name: $0[1], avatar: Int($0[2]) ?? 0)
        }
    }
    public func saveProfile(_ profile: Profile) throws {
        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 32 else { throw DatabaseError.operation("Use a profile name between 1 and 32 characters.") }
        try execute("INSERT INTO profiles(id,name,avatar) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name,avatar=excluded.avatar",
                    [profile.id, name, String(max(0, min(2, profile.avatar)))])
    }
    public func deleteProfile(_ id: String) throws {
        guard try profiles().count > 1 else { throw DatabaseError.operation("Keep at least one profile on this Mac.") }
        try execute("DELETE FROM profiles WHERE id=?", [id])
    }
    public func savedIDs(profileID: String) throws -> Set<String> {
        Set(try query("SELECT media_id FROM library WHERE profile_id=? ORDER BY added DESC", [profileID]).map { $0[0] })
    }
    public func setSaved(_ saved: Bool, mediaID: String, profileID: String) throws {
        if saved {
            try execute("INSERT OR IGNORE INTO library(profile_id,media_id,added) VALUES(?,?,?)", [profileID, mediaID, String(Date().timeIntervalSince1970)])
        } else {
            try execute("DELETE FROM library WHERE profile_id=? AND media_id=?", [profileID, mediaID])
        }
    }
    public func saveProgress(_ value: ViewingProgress) throws {
        try execute("INSERT INTO progress(profile_id,media_id,position,duration,updated) VALUES(?,?,?,?,?) ON CONFLICT(profile_id,media_id) DO UPDATE SET position=excluded.position,duration=excluded.duration,updated=excluded.updated",
                    [value.profileID, value.mediaID, String(value.position), String(value.duration), String(value.updatedAt.timeIntervalSince1970)])
    }
    public func progress(profileID: String) throws -> [ViewingProgress] {
        try query("SELECT media_id,position,duration,updated FROM progress WHERE profile_id=? ORDER BY updated DESC", [profileID]).map {
            ViewingProgress(profileID: profileID, mediaID: $0[0], position: Double($0[1]) ?? 0,
                            duration: Double($0[2]) ?? 0, updatedAt: Date(timeIntervalSince1970: Double($0[3]) ?? 0))
        }
    }
    public func setting(_ key: String) throws -> String? { try query("SELECT value FROM settings WHERE key=?", [key]).first?.first }
    public func setSetting(_ key: String, value: String) throws {
        try execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", [key, value])
    }
    public func cacheMedia(_ values: [MediaItem]) throws {
        try transaction {
            for value in values {
                let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                try execute("INSERT INTO catalog(id,payload) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload", [value.id, json])
            }
        }
    }
    public func cachedMedia() throws -> [MediaItem] {
        try query("SELECT payload FROM catalog ORDER BY rowid DESC").compactMap { try? JSONDecoder().decode(MediaItem.self, from: Data($0[0].utf8)) }
    }
    private func transaction(_ operation: () throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do { try operation(); try execute("COMMIT") } catch { try? execute("ROLLBACK"); throw error }
    }
    private func execute(_ sql: String, _ values: [String] = []) throws {
        lock.lock(); defer { lock.unlock() }
        let statement = try prepare(sql, values); defer { sqlite3_finalize(statement) }
        let result = sqlite3_step(statement)
        guard result == SQLITE_DONE || result == SQLITE_ROW else { throw failure() }
    }
    private func query(_ sql: String, _ values: [String] = []) throws -> [[String]] {
        lock.lock(); defer { lock.unlock() }
        let statement = try prepare(sql, values); defer { sqlite3_finalize(statement) }
        var result: [[String]] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW else { throw failure() }
            result.append((0..<sqlite3_column_count(statement)).map { i in
                sqlite3_column_text(statement, i).map { String(cString: $0) } ?? ""
            })
        }
    }
    private func prepare(_ sql: String, _ values: [String]) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
        for (i, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(i + 1), value, -1, transient) == SQLITE_OK else {
                sqlite3_finalize(statement); throw failure()
            }
        }
        return statement
    }
    private func failure() -> DatabaseError { .operation(db.map { String(cString: sqlite3_errmsg($0)) } ?? "Local storage is unavailable.") }
}

public enum DatabaseError: LocalizedError {
    case operation(String)
    public var errorDescription: String? { if case .operation(let value) = self { return value }; return nil }
}
