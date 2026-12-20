import Foundation
import Testing

@testable import QuotaBar

struct StreamTests {
  let pass = "QuotaBar fixture only"
  func exercise(_ large: Bool) throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "test.qbar")
    let source = try DatabaseManager(file: dir.appending(path: "a.sqlite"))
    let target = try DatabaseManager(file: dir.appending(path: "b.sqlite"))
    let a = Account(name: "Private Fixture Profile")
    try source.save(Archive(accounts: [a]))
    let count = large ? 34000 : 300
    let label = String(repeating: "X", count: 8192)
    for i in stride(from: 0, to: count, by: 100) {
      try source.record(
        (i..<i + 100).map { n in Reading(account: a.id, used: Decimal(n), reportedPlan: label) })
    }
    try StreamBackup.write(source, to: url, password: pass)
    let size = try #require(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
    if large {
      print("STREAM backup bytes", size)
      #expect(size > Backup.ceiling)
    }
    let local = Archive()
    func inspect(_ review: StreamBackup.Review? = nil) throws -> StreamBackup.Review {
      try StreamBackup.inspect(url, password: pass, local: local, database: target, confirm: review)
    }
    let review = try inspect()
    #expect(review.count == count)
    #expect(review.merge.additions.accounts.first?.enabled == false)
    if !large {
      let bytes = try Data(contentsOf: url)
      #expect(bytes.range(of: Data(a.name.utf8)) == nil)
      #expect(throws: Failure.self) {
        try StreamBackup.inspect(url, password: "wrong", local: local, database: target)
      }
      var bad = bytes
      bad[bad.count - 1] ^= 1
      for altered in [bad, Data(bytes.dropLast(33)), bytes + Data([0])] {
        try altered.write(to: url)
        #expect(throws: Failure.self) { try inspect(review) }
        #expect(try target.load().accounts.isEmpty)
      }
      try StreamBackup.write(source, to: url, password: pass)
      #expect(throws: Failure.self) { try inspect(review) }
      try bytes.write(to: url)
    }
    _ = try inspect(review)
    let snapshot = try target.load(snapshot: true)
    #expect(snapshot.history.count == 1)
    let repeatImport = try StreamBackup.inspect(
      url, password: pass, local: snapshot, database: target)
    #expect(!repeatImport.changes)
    #expect(repeatImport.merge.skipped == count)
  }
  @Test func roundTrip() throws { try exercise(false) }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_LARGE_BACKUP"] == "1"))
  func largeFile() throws { try exercise(true) }
}

extension StreamTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_BACKUP_LIMIT"] == "1"))
  func exactLimit() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "limit.qbar")
    let source = try DatabaseManager(file: root.appending(path: "src.sqlite"))
    let target = try DatabaseManager(file: root.appending(path: "dst.sqlite"))
    let a = Account(name: "Boundary fixture")
    let state = Archive(accounts: [a])
    try source.save(state)
    // Each padded record occupies one frame. Account for header, metadata and end frame.
    let overhead = 22 + 33 * 2 + (try JSONEncoder().encode(state).count)
    let block = 1024 * 1024
    for batch in 0..<128 {
      try source.record(
        try (batch * 16..<(batch + 1) * 16).map { index in
          var r = Reading(
            account: a.id, time: Date(timeIntervalSince1970: Double(1_700_000_000 + index)),
            used: Decimal(index), reportedPlan: "")
          let base = try JSONEncoder().encode(r).count
          r.reportedPlan = String(
            repeating: "X", count: block - 35 - base - (index == 2047 ? overhead : 0))
          return r
        })
    }
    try StreamBackup.write(source, to: file, password: pass)
    let size = try #require(file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
    try #require(size == StreamBackup.maximum)
    let preview = try StreamBackup.inspect(file, password: pass, local: Archive(), database: target)
    try #require(preview.count == 2048)
    _ = try StreamBackup.inspect(
      file, password: pass, local: Archive(), database: target, confirm: preview)
    let selected = ExportSelection(
      accounts: [a.id], metric: "", from: .distantPast, to: .distantFuture)
    #expect(try target.count(selected) == 2048)
    #expect(try target.load(snapshot: true).history.first?.used == 2047)
    try source.record([Reading(account: a.id, used: 2048)])
    #expect(throws: Failure.self) { try StreamBackup.write(source, to: file, password: pass) }
    #expect(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == size)
    #expect(
      try StreamBackup.inspect(file, password: pass, local: Archive(), database: target).digest
        == preview.digest)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data([0]))
    try handle.close()
    #expect(throws: Failure.self) {
      try StreamBackup.inspect(file, password: pass, local: Archive(), database: target)
    }
    print("LIMIT verified bytes", size, "restored", preview.count)
  }
}
