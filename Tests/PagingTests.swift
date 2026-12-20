import Foundation
import SQLite3
import Testing

@testable import QuotaBar

struct PagingTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_MILLION"] == "1"))
  func million() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "history.sqlite")
    let accounts = (0..<50).map { Account(name: "Test \($0)") }
    let time = Date(timeIntervalSince1970: 1_800_000_000)
    let clock = ContinuousClock()
    let write = try clock.measure {
      let db = try DatabaseManager(file: file)
      try db.save(Archive(accounts: accounts))
      for batch in 0..<200 {
        let rows: [Reading] = (0..<5000).map { i in
          let n = batch * 5000 + i
          return Reading(
            account: accounts[n % 50].id, time: time.addingTimeInterval(Double(n)), used: Decimal(n)
          )
        }
        try db.record(rows)
      }
    }
    var snapshot = Archive()
    let startup = try clock.measure {
      snapshot = try DatabaseManager(file: file).load(snapshot: true)
    }
    #expect(snapshot.history.count == 50)
    #expect(snapshot.history.first?.used == 999999)
    let db = try DatabaseManager(file: file)
    var first = HistoryPage()
    var deep = HistoryPage()
    let start = try clock.measure { first = try db.page() }
    let cursor = HistoryCursor(time: time.addingTimeInterval(100).timeIntervalSince1970, row: 101)
    let late = try clock.measure { deep = try db.page(after: cursor) }
    #expect(first.readings.count == 50)
    #expect(deep.readings.first?.used == 99)
    #expect(deep.readings.last?.used == 50)
    print(
      "MILLION disk write", write, "reopen and load", startup, "first 50", start, "deep 50", late)
  }

  @MainActor @Test func pages() throws {
    let store = Store(vault: MemoryVault(), memory: true, paginate: true)
    let db = try #require(store.db)
    let a = Account(name: "A")
    let b = Account(name: "B")
    try store.commit(Archive(accounts: [a, b]))
    let t = Date(timeIntervalSince1970: 1_600_000_000)
    let rows = (0..<151).map {
      Reading(account: $0 % 2 == 0 ? a.id : b.id, time: t, used: Decimal($0))
    }
    try store.record(rows)
    #expect(store.data.history.count == 2)
    #expect(store.primary(a)?.used == 150)
    var page = try db.page()
    var ids = page.readings.map(\.id)
    try store.record([Reading(account: a.id, time: t.addingTimeInterval(2), used: 999)])
    while let cursor = page.next {
      page = try db.page(after: cursor)
      ids += page.readings.map(\.id)
    }
    #expect(ids == rows.reversed().map(\.id))
    #expect(try db.page(account: b.id, size: 100).readings.count == 75)
    #expect(store.observations(a, during: t..<t.addingTimeInterval(1)).count == 76)
    let incoming = Archive(accounts: [a], history: rows.filter { $0.account == a.id })
    let review = try LibraryMerge(local: db.load(), incoming: incoming)
    #expect(review.additions.history.isEmpty)
    try store.merge(incoming, reviewed: review)
    try store.prune(days: 30)
    #expect(try db.page().readings.count == 2)
    try store.remove(a)
    #expect(try db.load(snapshot: true).history.count == 1)
    try store.commit(Archive(), clear: true)
    #expect(try db.page().readings.isEmpty)
  }
  @MainActor @Test func pools() throws {
    let s = Store(vault: MemoryVault(), memory: true, paginate: true)
    let a = Account(name: "Source", pinned: true)
    let b = Account(product: "Custom", name: "B", pinned: true, poolSource: a.id)
    let c = Account(product: "Cursor", name: "C", poolSource: a.id, poolModel: "One")
    let rows = [
      Reading(account: a.id, model: "One", used: 90, limit: 100),
      Reading(account: a.id, window: "Daily", model: "Two", used: 10, limit: 50),
      Reading(account: a.id, metric: "Unbounded", used: 1),
    ]
    try s.commit(Archive(accounts: [a, b, c], history: rows), append: rows)
    #expect(s.current(b).count == 2)
    #expect(s.current(c).map(\.id) == [rows[0].id])
    #expect(s.observations(c).count == 1)
    #expect(s.near == 1)
    #expect(s.widgetSnapshot(favorite: "").items.count == 1)
    #expect(throws: Failure.self) { try s.record([Reading(account: b.id, used: 5)]) }
    var cycle = a
    cycle.poolSource = c.id
    #expect(throws: Failure.self) { try s.save(cycle, key: "") }
    let bytes = try JSONEncoder().encode(s.data)
    let restored = try Backup.restored(bytes, password: nil)
    let merge = try LibraryMerge(local: Archive(), incoming: restored)
    #expect(merge.additions.accounts.count == 3)
    try s.remove(a)
    #expect(s.data.accounts.allSatisfy { $0.linked == nil })
  }
}

extension PagingTests {
  @Test func legacyMigrationAndStream() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "legacy.sqlite")
    let profile = Account(name: "Example", email: "private@example.test")
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let rows = (0..<1003).map { n in
      Reading(account: profile.id, time: date.addingTimeInterval(-Double(n)), used: Decimal(n))
    }
    do {
      let db = try DatabaseManager(file: file)
      try db.save(Archive(accounts: [profile]), append: rows)
    }
    do {
      var handle: OpaquePointer?
      try #require(sqlite3_open(file.path, &handle) == SQLITE_OK)
      defer { sqlite3_close(handle) }
      let ddl =
        "DROP TABLE series_head;DROP INDEX chronological;CREATE INDEX reading_time ON reading(time DESC);DELETE FROM grdb_migrations WHERE identifier='seriesHeads';"
      try #require(sqlite3_exec(handle, ddl, nil, nil, nil) == SQLITE_OK)
    }
    let db = try DatabaseManager(file: file)
    let heads = try db.load(snapshot: true)
    #expect(heads.history.map(\.id) == [rows[0].id])
    let selection = ExportSelection(
      accounts: [profile.id], metric: "Messages", from: .distantPast, to: .distantFuture)
    #expect(try db.count(selection) == rows.count)
    let out = dir.appending(path: "test")
    try db.export(selection, profiles: [profile], csv: false, to: out)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let decoded = try decoder.decode([Reading].self, from: Data(contentsOf: out))
    #expect(decoded.map(\.id) == rows.map(\.id))
    try db.export(selection, profiles: [profile], csv: true, to: out)
    #expect(
      try Data(contentsOf: out) == ExportManager.csv(Archive(accounts: [profile], history: rows)))
    let archive = try db.load()
    #expect(archive.history.count == 1003)
  }
}

extension PagingTests {
  @Test func recoverDerivedHistory() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "test.sqlite")
    func execute(_ sql: String) throws {
      var handle: OpaquePointer?
      try #require(sqlite3_open(file.path, &handle) == SQLITE_OK)
      defer { sqlite3_close(handle) }
      try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
    }
    let a = Account(name: "Test")
    let t = Date()
    let rows = [1, 2].map { Reading(account: a.id, time: t, used: Decimal($0)) }
    let archive = Archive(accounts: [a])
    try DatabaseManager(file: file).save(archive, append: rows)
    for sql in ["DROP TABLE series_head", "DELETE FROM series_head"] {
      try execute(sql)
      let db = try DatabaseManager(file: file)
      #expect(try db.load(snapshot: true).history.first?.used == 2)
      #expect(try db.page().readings.count == 2)
    }
    let second = Account(name: "Other")
    let other = Reading(account: second.id, time: t, used: 5)
    try DatabaseManager(file: file).save(Archive(accounts: [a, second]), append: [other])
    for damage in [
      "DELETE FROM series_head WHERE account='\(a.id.uuidString)'",
      "UPDATE series_head SET reading='missing' WHERE account='\(a.id.uuidString)'",
      "UPDATE series_head SET time=0 WHERE account='\(a.id.uuidString)'",
      "UPDATE series_head SET reading='\(rows[0].id.uuidString)' WHERE account='\(a.id.uuidString)'",
    ] {
      try execute(damage)
      let db = try DatabaseManager(file: file)
      let snapshot = try db.load(snapshot: true)
      #expect(Set(snapshot.history.map(\.id)) == [rows[1].id, other.id])
      #expect(try db.page().readings.count == 3)
    }
    try execute(
      "CREATE TRIGGER unchanged BEFORE UPDATE ON account BEGIN SELECT RAISE(ABORT,'rewrite'); END")
    let db = try DatabaseManager(file: file)
    try db.save(archive)
    try execute("UPDATE series_head SET reading='\(rows[0].id.uuidString)'")
    try db.repairHistory()
    #expect(try db.load(snapshot: true).history.first?.used == 2)
    try execute("UPDATE reading SET data=x'ff' WHERE id='\(rows[0].id.uuidString)'")
    #expect(throws: (any Error).self) { try db.repairHistory() }
    #expect(try db.load(snapshot: true).history.first?.used == 2)
    let bad = dir.appending(path: "broken.sqlite")
    let bytes = Data(repeating: 77, count: 4096)
    try bytes.write(to: bad)
    #expect(throws: (any Error).self) { _ = try DatabaseManager(file: bad) }
    #expect(try Data(contentsOf: bad) == bytes)
  }
}

extension PagingTests {
  @Test @MainActor func retryExistingStorage() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "missing.sqlite")
    let store = Store(vault: MemoryVault(), memory: true, paginate: true)
    store.db = nil
    await store.retryStorage(file: file)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(store.db == nil && !store.reopening)
    let a = Account(name: "Restored")
    try DatabaseManager(file: file).save(
      Archive(accounts: [a]), append: [Reading(account: a.id, used: 7)])
    await store.retryStorage(file: file)
    #expect(store.db != nil && store.primary(a)?.used == 7 && store.message.isEmpty)
  }
}
