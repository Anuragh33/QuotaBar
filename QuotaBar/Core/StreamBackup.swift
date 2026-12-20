import CryptoKit
import Foundation
import GRDB
import Security

// Each independently sealed frame is bound to this file, its sequence and its role.
// A sealed terminator is mandatory, including for an empty history.
enum StreamBackup {
  static let magic = Data("QBAR02".utf8)
  static let maximum = 2 * 1024 * 1024 * 1024
  static let frameLimit = 16 * 1024 * 1024
  static let invalid = Failure("Incorrect password, invalid structure or damaged backup.")
  struct Review: Sendable {
    let merge: LibraryMerge
    let count: Int
    let digest: Data
    var changes: Bool { merge.hasChanges || count > 0 }
  }
  static func number(_ n: Int) -> Data {
    withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) }
  }
  static func matches(_ url: URL) throws -> Bool {
    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
      throw invalid
    }
    let input = try FileHandle(forReadingFrom: url)
    defer { try? input.close() }
    return try input.read(upToCount: magic.count) == magic
  }

  static func write(_ database: DatabaseManager, to url: URL, password: String) throws {
    guard password.count >= 12 else { throw Failure("Use at least 12 characters.") }
    let manager = FileManager.default
    let tmp = url.deletingLastPathComponent().appending(path: "." + UUID().uuidString)
    guard
      manager.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw Failure("Cannot stage backup.") }
    defer { try? manager.removeItem(at: tmp) }
    let file = try FileHandle(forWritingTo: tmp)
    var salt = Data(count: 16)
    guard
      salt.withUnsafeMutableBytes({ buf in
        guard let address = buf.baseAddress else { return errSecParam }
        return SecRandomCopyBytes(kSecRandomDefault, buf.count, address)
      }) == errSecSuccess
    else { throw Failure("Cannot generate salt.") }
    let key = try Backup.key(password, salt: salt)
    let header = magic + salt
    try file.write(contentsOf: header)
    var sequence = 0
    var size = header.count
    func frame(_ kind: UInt8, _ payload: Data) throws {
      try Task.checkCancellation()
      guard payload.count <= frameLimit - 28 else {
        throw Failure("A backup record exceeds the 16 MiB frame limit.")
      }
      let tag = Data([kind])
      let box = try AES.GCM.seal(
        payload, using: key, authenticating: header + number(sequence) + tag)
      guard let bytes = box.combined else { throw invalid }
      size += 5 + bytes.count
      guard size <= maximum else { throw Failure("This backup exceeds 2 GiB.") }
      try file.write(contentsOf: tag + number(bytes.count) + bytes)
      sequence += 1
    }
    try database.reports.read { db in
      let decoder = JSONDecoder()
      let accounts = try Data.fetchAll(db, sql: "SELECT data FROM account ORDER BY position").map {
        try decoder.decode(Account.self, from: $0)
      }
      let plans = try Data.fetchAll(db, sql: "SELECT data FROM plan").map {
        try decoder.decode(Plan.self, from: $0)
      }
      let archive = Archive(accounts: accounts, plans: plans)
      try archive.validate()
      try frame(0, JSONEncoder().encode(archive))
      let rows = try Data.fetchCursor(db, sql: "SELECT data FROM reading ORDER BY rowid")
      var batch = Data()
      while let row = try rows.next() {
        if !batch.isEmpty && batch.count + row.count > 1024 * 1024 {
          try frame(1, Data([91]) + batch + Data([93]))
          batch.removeAll(keepingCapacity: true)
        }
        if !batch.isEmpty { batch.append(44) }
        batch.append(row)
      }
      if !batch.isEmpty { try frame(1, Data([91]) + batch + Data([93])) }
      try frame(2, Data())
    }
    try file.close()
    if manager.fileExists(atPath: url.path) {
      _ = try manager.replaceItemAt(url, withItemAt: tmp)
    } else {
      try manager.moveItem(at: tmp, to: url)
    }
  }

  static func inspect(
    _ url: URL, password: String, local: Archive, database: DatabaseManager, confirm: Review? = nil
  ) throws -> Review {
    let properties = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard properties.isRegularFile == true, (properties.fileSize ?? Int.max) <= maximum else {
      throw Failure("Choose a regular backup file up to 2 GiB.")
    }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var hash = SHA256()
    var total = 0
    func read(_ size: Int) throws -> Data {
      total += size
      guard total <= maximum, let bytes = try file.read(upToCount: size), bytes.count == size else {
        throw invalid
      }
      hash.update(data: bytes)
      return bytes
    }
    let header = try read(22)
    guard header.starts(with: magic) else { throw invalid }
    let key = try Backup.key(password, salt: header.suffix(16))
    var sequence = 0
    func frame() throws -> (UInt8, Data) {
      try Task.checkCancellation()
      let tag = try read(1)
      let size = try read(4).reduce(0) { $0 * 256 + Int($1) }
      guard (28...frameLimit).contains(size), let kind = tag.first else { throw invalid }
      let box = try AES.GCM.SealedBox(combined: read(size))
      guard
        let plain = try? AES.GCM.open(
          box, using: key, authenticating: header + number(sequence) + tag)
      else { throw invalid }
      sequence += 1
      return (kind, plain)
    }
    let decoder = JSONDecoder()
    let (type, bytes) = try frame()
    guard type == 0 else { throw invalid }
    let incoming = try Backup.prepared(decoder.decode(Archive.self, from: bytes))
    guard incoming.history.isEmpty else { throw invalid }
    let owners = Set(incoming.accounts.map(\.id))
    var plan = try LibraryMerge(local: local, incoming: incoming)
    if let confirm, !confirm.merge.sameChanges(as: plan) {
      throw Failure("Library changed. Preview the backup again.")
    }
    func scan(_ db: Database) throws -> Review {
      if confirm != nil {
        var state = local
        state.accounts += plan.additions.accounts
        state.plans += plan.additions.plans
        try state.validate()
        let encoder = JSONEncoder()
        for plan in plan.additions.plans {
          try db.execute(
            sql: "INSERT INTO plan VALUES(?,?)",
            arguments: [plan.id.uuidString, try encoder.encode(plan)])
        }
        for (index, a) in plan.additions.accounts.enumerated() {
          try db.execute(
            sql: "INSERT INTO account VALUES(?,?,?,?)",
            arguments: [
              a.id.uuidString, local.accounts.count + index, a.plan?.uuidString,
              try encoder.encode(a),
            ])
        }
      }
      var seen = Set<UUID>()
      var count = 0
      let hasReadings = try Int.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM reading)") == 1
      while true {
        let (kind, plain) = try frame()
        if kind == 2 {
          guard plain.isEmpty, (try file.read(upToCount: 1))?.isEmpty != false else {
            throw invalid
          }
          break
        }
        guard kind == 1 else { throw invalid }
        let rows = try decoder.decode([Reading].self, from: plain)
        var additions = [Reading]()
        var known = Set<String>()
        if hasReadings {
          for i in stride(from: 0, to: rows.count, by: 500) {
            let ids = rows[i..<min(i + 500, rows.count)].map { $0.id.uuidString }
            let params = ids.map { _ in "?" }.joined(separator: ",")
            known.formUnion(
              try String.fetchAll(
                db, sql: "SELECT id FROM reading WHERE id IN (\(params))",
                arguments: StatementArguments(ids)))
          }
        }
        for row in rows {
          guard owners.contains(row.account), seen.insert(row.id).inserted else { throw invalid }
          if plan.accepted.contains(row.account) && !known.contains(row.id.uuidString) {
            additions.append(row)
          } else {
            plan.skipped += 1
          }
        }
        count += additions.count
        if confirm != nil { try DatabaseManager.insert(additions, db) }
      }
      let digest = Data(hash.finalize())
      if let confirm,
        confirm.digest != digest || count != confirm.count || plan.skipped != confirm.merge.skipped
      {
        throw Failure("Backup or library changed. Preview it again.")
      }
      return Review(merge: plan, count: count, digest: digest)
    }
    if confirm != nil { return try database.queue.write(scan) }
    return try database.reports.read(scan)
  }
}
