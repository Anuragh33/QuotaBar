import Foundation
import GRDB

struct HistoryCursor: Sendable, Hashable {
  let time: Double
  let row: Int64
}
struct HistoryPage: Sendable {
  var readings = [Reading]()
  var next: HistoryCursor?
}

extension DatabaseManager {
  static let headSQL = """
    INSERT INTO series_head(account,source,metric,window,model,time,reading)
    VALUES(?,?,?,?,?,?,?)
    ON CONFLICT(account,source,metric,window,model) DO UPDATE SET
      time=excluded.time,reading=excluded.reading WHERE excluded.time>=series_head.time
    """
  static func remember(_ r: Reading, using head: Statement) throws {
    try head.execute(arguments: [
      r.account.uuidString, r.source, r.metric, r.window, r.model, r.time.timeIntervalSince1970,
      r.id.uuidString,
    ])
  }
  static func migrateHistory(_ db: Database) throws {
    try db.execute(sql: "DROP INDEX IF EXISTS reading_time")
    try rebuildHeads(db)
  }
  static func rebuildHeads(_ db: Database) throws {
    try db.execute(
      sql: """
        CREATE INDEX IF NOT EXISTS chronological ON reading(time);
        CREATE INDEX IF NOT EXISTS timeline ON reading(account,time);
        DROP TABLE IF EXISTS series_head;
        CREATE TABLE series_head(
          account TEXT NOT NULL,source TEXT NOT NULL,metric TEXT NOT NULL,window TEXT NOT NULL,model TEXT NOT NULL,
          time REAL NOT NULL,reading TEXT NOT NULL UNIQUE REFERENCES reading(id) ON DELETE CASCADE,
          PRIMARY KEY(account,source,metric,window,model));
        """)
    let decoder = JSONDecoder()
    let head = try db.makeStatement(sql: headSQL)
    let cursor = try Row.fetchCursor(
      db, sql: "SELECT id,account,time,data FROM reading ORDER BY rowid")
    while let row = try cursor.next() {
      let r = try decoder.decode(Reading.self, from: row["data"])
      guard let id: String = row["id"], let account: String = row["account"],
        let time: Double = row["time"],
        r.id.uuidString == id, r.account.uuidString == account,
        abs(r.time.timeIntervalSince1970 - time) < 0.001
      else {
        throw Failure("Inconsistent history record.")
      }
      try remember(r, using: head)
    }
  }
  func repairHistory() throws {
    try queue.write { db in
      guard try String.fetchAll(db, sql: "PRAGMA quick_check") == ["ok"] else {
        throw Failure("Database check failed.")
      }
      try Self.rebuildHeads(db)
      guard try Row.fetchOne(db, sql: "PRAGMA foreign_key_check") == nil else {
        throw Failure("Broken database references.")
      }
    }
  }
  func page(account: UUID? = nil, after: HistoryCursor? = nil, size: Int = 50) throws -> HistoryPage
  {
    let limit = min(max(size, 1), 500)
    return try queue.read { db in
      var query = "SELECT rowid,time,data FROM reading WHERE 1"
      var args: StatementArguments = []
      if let account {
        query += " AND account=?"
        args += [account.uuidString]
      }
      if let after {
        query += " AND (time,rowid)<(?,?)"
        args += [after.time, after.row]
      }
      query += " ORDER BY time DESC,rowid DESC LIMIT ?"
      args += [limit + 1]
      let cursor = try Row.fetchCursor(db, sql: query, arguments: args)
      let decoder = JSONDecoder()
      var result = HistoryPage()
      var last: HistoryCursor?
      while let row = try cursor.next() {
        if result.readings.count == limit {
          result.next = last
          break
        }
        result.readings.append(try decoder.decode(Reading.self, from: row["data"]))
        last = HistoryCursor(time: row["time"], row: row["rowid"])
      }
      return result
    }
  }
  func readings(for account: UUID?, during range: Range<Date>?) throws -> [Reading] {
    var rows = [Reading]()
    try visitReadings(account: account, linked: nil, range: range) { rows.append($0) }
    return rows
  }
  struct SeriesIndex: Sendable {
    var names = [String]()
    var groups = [String: [Reading]]()
  }
  func series(for profile: Account?, during range: Range<Date>, preferred: String? = nil) throws
    -> SeriesIndex
  {
    var result = SeriesIndex()
    var names = Set<String>()
    var selected: String?

    try visitReadings(account: profile?.id, linked: profile?.linked, range: range) { row in
      if let profile, row.account != profile.id, !profile.shares(row) { return }
      let name = row.series
      names.insert(name)
      // Until the requested series appears, keep only the alphabetically first fallback.
      if let preferred {
        if selected == nil
          || (selected != preferred && (name == preferred || name < (selected ?? name)))
        {
          result.groups.removeAll(keepingCapacity: true)
          selected = name
        }
        guard name == selected else { return }
      }
      result.groups[name, default: []].append(row)
    }
    result.names = names.sorted()
    return result
  }
  private func visitReadings(
    account: UUID?, linked: UUID?, range: Range<Date>?, visit: (Reading) -> Void
  ) throws {
    try reports.read { db in
      var sql = "SELECT data FROM reading WHERE 1"
      var args: StatementArguments = []
      if let account, let linked {
        sql += " AND account IN (?,?)"
        args += [account.uuidString, linked.uuidString]
      } else if let account {
        sql += " AND account=?"
        args += [account.uuidString]
      }
      if let range {
        sql += " AND time>=? AND time<?"
        args += [range.lowerBound.timeIntervalSince1970, range.upperBound.timeIntervalSince1970]
      }
      let cursor = try Data.fetchCursor(
        db, sql: sql + " ORDER BY time DESC,rowid DESC", arguments: args)
      let decoder = JSONDecoder()
      var count = 0
      while let bytes = try cursor.next() {
        if count % 512 == 0 { try Task.checkCancellation() }
        visit(try decoder.decode(Reading.self, from: bytes))
        count += 1
      }
    }
  }
  func oldest() throws -> Date? {
    try queue.read { db in
      try Double.fetchOne(db, sql: "SELECT MIN(time) FROM reading").map(
        Date.init(timeIntervalSince1970:))
    }
  }
  func pruneHistory(before date: Date) throws {
    try queue.write { db in
      try db.execute(
        sql: "DELETE FROM reading WHERE time<? AND id NOT IN (SELECT reading FROM series_head)",
        arguments: [date.timeIntervalSince1970])
    }
  }
}

struct ExportSelection: Sendable, Hashable {
  let accounts: [UUID]
  let metric: String
  let from: Date, to: Date
  func query(count: Bool) -> (String, StatementArguments) {
    let placeholders = accounts.map { _ in "?" }.joined(separator: ",")
    var sql =
      "SELECT " + (count ? "count(*)" : "data")
      + " FROM reading WHERE time>=? AND time<? AND account IN (\(placeholders))"
    var args: StatementArguments = [from.timeIntervalSince1970, to.timeIntervalSince1970]
    for id in accounts { args += [id.uuidString] }
    if !metric.isEmpty {
      sql += " AND json_extract(CAST(data AS TEXT),'$.metric')=?"
      args += [metric]
    }
    if !count { sql += " ORDER BY time DESC,rowid DESC" }
    return (sql, args)
  }
}

extension DatabaseManager {
  func count(_ selection: ExportSelection) throws -> Int {
    let (sql, args) = selection.query(count: true)
    return try reports.read { try Int.fetchOne($0, sql: sql, arguments: args) ?? 0 }
  }

  // Stage next to the destination so a failed write never truncates an existing report.
  func export(_ selection: ExportSelection, profiles: [Account], csv: Bool, to url: URL) throws {
    let file = url.deletingLastPathComponent().appending(path: "." + UUID().uuidString)
    let manager = FileManager.default
    guard
      manager.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw Failure("Unable to create a temporary report.") }
    defer { try? manager.removeItem(at: file) }
    let out = try FileHandle(forWritingTo: file)
    let (sql, args) = selection.query(count: false)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let header = ExportManager.csv(Archive())
    try out.write(contentsOf: csv ? header : Data("[".utf8))
    try reports.read { db in
      let cursor = try Data.fetchCursor(db, sql: sql, arguments: args)
      let decoder = JSONDecoder()
      var first = true
      while true {
        var batch = [Reading]()
        while batch.count < 500, let bytes = try cursor.next() {
          batch.append(try decoder.decode(Reading.self, from: bytes))
        }
        if batch.isEmpty { break }
        if csv {
          let bytes = ExportManager.csv(Archive(accounts: profiles, history: batch))
          try out.write(contentsOf: bytes.dropFirst(header.count))
        } else {
          if !first { try out.write(contentsOf: Data(",".utf8)) }
          try out.write(contentsOf: encoder.encode(batch).dropFirst().dropLast())
        }
        first = false
      }
      if first { throw Failure("No readings match the selected dates and filters.") }
    }
    if !csv { try out.write(contentsOf: Data("]".utf8)) }
    try out.close()
    if manager.fileExists(atPath: url.path) {
      _ = try manager.replaceItemAt(url, withItemAt: file)
    } else {
      try manager.moveItem(at: file, to: url)
    }
  }
}
