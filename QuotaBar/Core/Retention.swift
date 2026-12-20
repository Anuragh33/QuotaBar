import Foundation
import GRDB

extension Archive {
  // History is newest first. Keep the latest reading in each source and series,
  // even for paused or infrequently updated accounts.
  func expiredReadings(before cutoff: Date) -> [UUID] {
    struct Series: Hashable {
      let id: UUID
      let source: String
      let metric: String
      let model: String
      let window: String
    }
    var seen = Set<Series>()
    return history.compactMap { r in
      let key = Series(
        id: r.account, source: r.source, metric: r.metric, model: r.model, window: r.window)
      let latest = seen.insert(key).inserted
      return !latest && r.time < cutoff ? r.id : nil
    }
  }
}
extension DatabaseManager {
  func removeReadings(_ ids: [UUID]) throws {
    try queue.write { db in
      let deletion = try db.makeStatement(sql: "DELETE FROM reading WHERE id = ?")
      for id in ids { try deletion.execute(arguments: [id.uuidString]) }
    }
  }
}
extension Store {
  func prune(days: Int, now: Date = .now) throws {
    guard !importing, [30, 90, 180, 365].contains(days), let db,
      let date = Calendar.current.date(byAdding: .day, value: -days, to: now)
    else { return }
    if paged {
      try db.pruneHistory(before: date)
      historyRevision &+= 1
      return
    }
    let ids = data.expiredReadings(before: date)
    guard !ids.isEmpty else { return }
    try db.removeReadings(ids)
    let obsolete = Set(ids)
    data.history.removeAll { obsolete.contains($0.id) }
  }
}
