import Foundation
import Testing

@testable import QuotaBar

@MainActor struct PerformanceTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_BENCHMARK"] == "1"))
  func largeArchive() throws {
    let accounts = (0..<50).map { Account(name: "Profile \($0)") }
    let anchor = Date.now
    let rows = (0..<100000).map { index in
      Reading(
        account: accounts[index % accounts.count].id,
        time: anchor.addingTimeInterval(-Double(index)), used: Decimal(index % 100), limit: 100)
    }
    let store = Store(vault: MemoryVault(), memory: true)
    let clock = ContinuousClock()
    let write = try clock.measure {
      try store.commit(Archive(accounts: accounts, history: rows), append: rows)
    }
    let db = try #require(store.db)
    let load = try clock.measure { store.data = try db.load() }
    #expect(store.data.history.count == rows.count)
    var scan = [UUID]()
    let baseline = clock.measure {
      for a in accounts {
        var seen = Set<String>()
        for r in store.data.history where r.account == a.id {
          if seen.insert(r.series).inserted { scan.append(r.id) }
        }
      }
    }
    var ids = [UUID]()
    let cold = clock.measure { ids = accounts.flatMap { store.current($0).map(\.id) } }
    #expect(ids == scan)
    let warm = clock.measure { for _ in 0..<100 { _ = store.matches(AccountFilter(near: true)) } }
    let range = anchor.addingTimeInterval(-3600)..<anchor
    var expected = [UUID]()
    var actual = [UUID]()
    let full = clock.measure {
      for a in accounts {
        expected += rows.filter { $0.account == a.id && range.contains($0.time) }.map(\.id)
      }
    }
    let indexed = clock.measure {
      for a in accounts { actual += store.observations(a, during: range).map(\.id) }
    }
    #expect(actual == expected)
    #expect(actual.count == 3600)
    var chart = [Reading]()
    let sampling = clock.measure { chart = AnalyticsManager.plot(rows, remaining: false) }
    #expect(chart.count <= 1200)
    var selected = [UUID]()
    let selection = clock.measure {
      for i in 0..<10000 {
        if let row = AnalyticsManager.nearest(rows, to: anchor.addingTimeInterval(-Double(i * 10)))
        {
          selected.append(row.id)
        }
      }
    }
    #expect(selected == stride(from: 0, to: rows.count, by: 10).map { rows[$0].id })
    print(
      "REPORT range scans", full, "indexed", indexed, "sampling", sampling, "points", chart.count,
      "10000 selections", selection)
    var heat = Trends.Activity()
    let heatmap = clock.measure { heat = Trends.activity(rows) }
    #expect(!heat.cells.isEmpty)
    var days = [Reading]()
    let grouping = clock.measure { days = AnalyticsManager.latest(rows, per: .day) }
    #expect(days.count >= 50)
    print("HISTORY heatmap", heatmap, "daily grouping", grouping)
    let update = try clock.measure {
      for a in accounts {
        try store.record([
          Reading(account: a.id, time: anchor.addingTimeInterval(1), used: 75, limit: 100)
        ])
        _ = store.current(a)
      }
    }
    #expect(accounts.allSatisfy { store.primary($0)?.percent == 25 })
    print(
      "BENCHMARK 50 profiles 100000 rows", "sqlite write", write, "load", load, "reference scan",
      baseline, "indexed cold", cold, "100 cached filters", warm, "50 singleton updates", update)
  }
}

extension PerformanceTests {
  @Test func selectedSeriesRetention() throws {
    let db = try DatabaseManager(memory: true)
    let a = Account(name: "Fixture")
    try db.save(Archive(accounts: [a]))
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for batch in 0..<10 {
      let rows = (0..<1000).map { i in
        Reading(
          account: a.id, time: start.addingTimeInterval(Double(batch * 1000 + i)),
          metric: "Counter \(i % 100)", used: Decimal(i))
      }
      try db.record(rows)
    }
    let key = Reading(account: a.id, metric: "Counter 73").series
    let result = try db.series(
      for: a, during: start..<start.addingTimeInterval(10000), preferred: key)
    #expect(result.names.count == 100)
    #expect(result.groups.count == 1)
    #expect(result.groups[key]?.count == 100)
    #expect(result.groups[key]?.first?.used == 973)
    #expect(result.groups[key]?.last?.used == 73)
  }
}
