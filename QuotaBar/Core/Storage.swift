import Foundation
import GRDB
import Security

struct DatabaseManager: Sendable {
  static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "QuotaBar/usage.sqlite")
  }
  static func reopen(_ file: URL) throws -> DatabaseManager {
    var config = Configuration()
    config.readonly = true
    let reader = try DatabaseQueue(path: file.path, configuration: config)
    guard try reader.read({ try $0.tableExists("account") && $0.tableExists("reading") }) else {
      throw Failure("Missing usage database.")
    }
    return try DatabaseManager(file: file)
  }
  let queue: DatabaseQueue
  let reports: DatabaseQueue
  init(memory: Bool = false, file: URL? = nil) throws {
    var config = Configuration()
    config.busyMode = .timeout(1)
    config.journalMode = .wal
    if let file {
      queue = try DatabaseQueue(path: file.path, configuration: config)
    } else if memory {
      queue = try DatabaseQueue()
    } else {
      let directory = URL.applicationSupportDirectory.appending(path: "QuotaBar")
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      queue = try DatabaseQueue(
        path: directory.appending(path: "usage.sqlite").path, configuration: config)
    }
    var migration = DatabaseMigrator()
    migration.registerMigration("initial") { db in
      try db.execute(
        sql: """
          CREATE TABLE plan(id TEXT PRIMARY KEY, data BLOB NOT NULL);
          CREATE TABLE account(id TEXT PRIMARY KEY, position INTEGER, plan TEXT REFERENCES plan, data BLOB NOT NULL);
          CREATE TABLE reading(id TEXT PRIMARY KEY, account TEXT NOT NULL REFERENCES account ON DELETE CASCADE,time REAL,data BLOB NOT NULL);
          CREATE INDEX timeline ON reading(account,time);
          CREATE TABLE alert(account TEXT REFERENCES account ON DELETE CASCADE, event TEXT, PRIMARY KEY(account,event));
          """)
    }
    migration.registerMigration("syncState") { db in
      try db.execute(
        sql:
          "CREATE TABLE sync_state(account TEXT PRIMARY KEY REFERENCES account ON DELETE CASCADE,success REAL,due REAL,blocked REAL,error TEXT,failures INTEGER NOT NULL)"
      )
    }
    migration.registerMigration("globalTimeline") { db in
      try db.execute(sql: "CREATE INDEX reading_time ON reading(time DESC)")
    }
    migration.registerMigration("seriesHeads") { try Self.migrateHistory($0) }
    try migration.migrate(queue)
    let missing = try queue.read { db in
      guard try db.tableExists("series_head") else { return true }
      // Probe the latest reading per account via timeline. Avoid scanning the full archive.
      return try Bool.fetchOne(
        db,
        sql: """
          SELECT EXISTS (
            SELECT 1 FROM account a
            WHERE EXISTS (SELECT 1 FROM reading WHERE account=a.id)
              AND (SELECT r.id FROM reading r WHERE r.account=a.id
                   ORDER BY r.time DESC,r.rowid DESC LIMIT 1)
                  NOT IN (SELECT reading FROM series_head)
          ) OR EXISTS (
            SELECT 1 FROM series_head h LEFT JOIN reading r ON r.id=h.reading
            WHERE r.id IS NULL OR r.account IS NOT h.account OR abs(r.time-h.time)>=0.001
          )
          """) == true
    }
    if missing { try queue.write { try Self.rebuildHeads($0) } }
    if memory && file == nil {
      reports = queue
    } else {
      var read = Configuration()
      read.busyMode = .timeout(1)
      read.readonly = true
      reports = try DatabaseQueue(path: queue.path, configuration: read)
    }
  }
  func load(snapshot: Bool = false) throws -> Archive {
    try (snapshot ? queue : reports).read { db in
      func records<T: Decodable>(_ sql: String) throws -> [T] {
        let decoder = JSONDecoder()
        let cursor = try Data.fetchCursor(db, sql: "SELECT data FROM " + sql)
        var values = [T]()
        while let bytes = try cursor.next() {
          values.append(try decoder.decode(T.self, from: bytes))
        }
        return values
      }
      return try Archive(
        accounts: records("account ORDER BY position"), plans: records("plan"),
        history: records(
          snapshot
            ? "series_head h CROSS JOIN reading r ON r.id=h.reading ORDER BY r.time DESC,r.rowid DESC"
            : "reading ORDER BY time DESC,rowid DESC"))
    }
  }
  func save(_ state: Archive, append: [Reading] = [], clear: Bool = false) throws {
    try queue.write { db in
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      if clear {
        try db.execute(sql: "DELETE FROM reading; DELETE FROM alert; DELETE FROM sync_state")
      }
      for p in state.plans {
        try db.execute(
          sql:
            "INSERT INTO plan VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data WHERE plan.data IS NOT excluded.data",
          arguments: [p.id.uuidString, try encoder.encode(p)])
      }
      for (i, a) in state.accounts.enumerated() {
        try db.execute(
          sql:
            "INSERT INTO account VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET position=excluded.position,plan=excluded.plan,data=excluded.data WHERE account.position IS NOT excluded.position OR account.plan IS NOT excluded.plan OR account.data IS NOT excluded.data",
          arguments: [a.id.uuidString, i, a.plan?.uuidString, try encoder.encode(a)])
      }
      for table in ["account", "plan"] {
        let keep = Set(
          table == "account"
            ? state.accounts.map { $0.id.uuidString } : state.plans.map { $0.id.uuidString })
        for id in try String.fetchAll(db, sql: "SELECT id FROM " + table) where !keep.contains(id) {
          try db.execute(sql: "DELETE FROM " + table + " WHERE id=?", arguments: [id])
        }
      }
      try Self.insert(append, db)
    }
  }
  static func insert(_ readings: [Reading], _ db: Database) throws {
    guard !readings.isEmpty else { return }
    let insert = try db.makeStatement(sql: "INSERT INTO reading VALUES(?,?,?,?)")
    let encoder = JSONEncoder()
    let head = try db.makeStatement(sql: headSQL)
    for r in readings {
      try insert.execute(
        arguments: [
          r.id.uuidString, r.account.uuidString, r.time.timeIntervalSince1970,
          try encoder.encode(r),
        ])
      try remember(r, using: head)
    }
  }
  func record(_ readings: [Reading]) throws { try queue.write { try Self.insert(readings, $0) } }
  func claim(_ id: UUID, _ event: String) throws -> Bool {
    try queue.write { db in
      try db.execute(
        sql: "INSERT OR IGNORE INTO alert VALUES(?,?)", arguments: [id.uuidString, event])
      return db.changesCount > 0
    }
  }
}
protocol Vault: Sendable {
  func read(_ id: UUID) throws -> String?
  func set(_ value: String?, _ id: UUID) throws
}
struct Keychain: Vault {
  private func query(_ id: UUID) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.quotabar.desktop.api",
      kSecAttrAccount as String: id.uuidString,
    ]
  }
  func read(_ id: UUID) throws -> String? {
    var q = query(id)
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = item as? Data else {
      throw Failure("Cannot access Keychain (\(status)).")
    }
    return String(data: data, encoding: .utf8)
  }
  func set(_ value: String?, _ id: UUID) throws {
    var q = query(id)
    if let value {
      let attr = [kSecValueData as String: Data(value.utf8)]
      let result = SecItemUpdate(q as CFDictionary, attr as CFDictionary)
      if result == errSecSuccess { return }
      guard result == errSecItemNotFound else { throw Failure("Keychain update denied.") }
      q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      q[kSecValueData as String] = Data(value.utf8)
      guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
        throw Failure("Could not save key.")
      }
    } else {
      let status = SecItemDelete(q as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw Failure("Could not remove key.")
      }
    }
  }
}

struct SyncState: Sendable {
  let account: UUID
  let success: Date?
  let next: Date?
  let blocked: Date?
  let error: String?
  let failures: Int
}
extension DatabaseManager {
  func states() throws -> [SyncState] {
    try queue.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM sync_state").compactMap { row in
        guard let id = UUID(uuidString: row["account"]) else { return nil }
        func date(_ field: String) -> Date? {
          let time: Double? = row[field]
          return time.map { Date(timeIntervalSince1970: $0) }
        }
        return SyncState(
          account: id, success: date("success"), next: date("due"), blocked: date("blocked"),
          error: row["error"], failures: row["failures"])
      }
    }
  }
  func setState(_ state: SyncState) throws {
    try queue.write { db in
      try db.execute(
        sql: "INSERT OR REPLACE INTO sync_state VALUES(?,?,?,?,?,?)",
        arguments: [
          state.account.uuidString, state.success?.timeIntervalSince1970,
          state.next?.timeIntervalSince1970, state.blocked?.timeIntervalSince1970, state.error,
          state.failures,
        ])
    }
  }
}
