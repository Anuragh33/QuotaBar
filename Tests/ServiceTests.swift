import Foundation
import Testing

@testable import QuotaBar

struct ServiceReply: Transport {
  let body: String
  func get(_ url: URL, key: String?) async throws -> Data {
    #expect(key == "fixture")
    #expect(
      url.absoluteString
        == (body.contains("key")
          ? "https://api.tavily.com/usage" : "https://api.firecrawl.dev/v2/team/credit-usage"))
    return Data(body.utf8)
  }
  func send(_ request: URLRequest) async throws -> Data {
    #expect(request.url?.absoluteString == "https://api.elevenlabs.io/v1/user/subscription")
    #expect(request.value(forHTTPHeaderField: "xi-api-key") == "fixture")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    return Data(body.utf8)
  }
}
@MainActor struct ServiceTests {
  func fetch(_ name: String, _ body: String) async throws -> [Reading] {
    let a = Account(product: name, name: "Example", automatic: true)
    #expect(a.metadata?.automatic == true && a.keyRequired && a.minimumMinutes == 5)
    let vault = MemoryVault()
    try vault.set("fixture", a.id)
    return try await ProviderRegistry().refresh(a, vault: vault, client: ServiceReply(body: body))
  }
  @Test func tavily() async throws {
    let report =
      #"{"key":{"usage":8,"limit":null},"account":{"plan":"Test","plan_usage":700,"plan_limit":1000,"paygo_usage":4,"paygo_limit":10}}"#
    let rows = try await fetch("Tavily", report)
    #expect(rows.map(\.used) == [8, 700, 4])
    #expect(rows.map(\.remaining) == [nil, 300, 6])
    #expect(Set(rows.map(\.time)).count == 1)
    await #expect(throws: Failure.self) { try await fetch("Tavily", #"{"key":{"usage":-3}}"#) }
    let s = Store(vault: MemoryVault(), memory: true, paginate: true)
    let a = Account(id: rows[0].account, product: "Tavily", name: "Test", automatic: true)
    try s.commit(Archive(accounts: [a]))
    try s.record(rows)
    #expect(s.primary(a)?.metric == "Plan credits")
    try s.record([
      Reading(
        account: a.id, time: rows[0].time.addingTimeInterval(10), source: "Tavily API",
        metric: "Key credits", window: "Billing cycle", used: 9)
    ])
    #expect(s.current(a).count == 1)
  }
  @Test func firecrawl() async throws {
    let body =
      #"{"success":true,"data":{"remainingCredits":30,"planCredits":100,"billingPeriodEnd":"2030-01-01T00:00:00.000Z"}}"#
    let row = try #require(try await fetch("Firecrawl", body).first)
    #expect(row.percent == 30 && row.used == nil)
    #expect(row.reset == Date(timeIntervalSince1970: 1_893_456_000))
    let extra = try await fetch(
      "Firecrawl", #"{"success":true,"data":{"remainingCredits":125,"planCredits":100}}"#)
    #expect(extra.first?.percent == nil && extra.first?.balance == 125)
    for bad in [
      #"{"success":false}"#, body.replacingOccurrences(of: "30,", with: "-1,"),
      body.replacingOccurrences(of: "2030", with: "invalid"),
    ] {
      await #expect(throws: Failure.self) { try await fetch("Firecrawl", bad) }
    }
  }
  @Test func eleven() async throws {
    let body =
      #"{"tier":"studio","character_count":126,"character_limit":100,"next_character_count_reset_unix":1893456000}"#
    let row = try #require(try await fetch("ElevenLabs", body).first)
    #expect(row.used == 126 && row.remaining == 0)
    #expect(row.reportedPlan == "studio")
    #expect(row.reset == Date(timeIntervalSince1970: 1_893_456_000))
    await #expect(throws: Failure.self) {
      try await fetch(
        "ElevenLabs", body.replacingOccurrences(of: "1893456000", with: "1893456000000"))
    }
  }
  @Test func focusedMonitoring() async throws {
    let name = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: name))
    defer { prefs.removePersistentDomain(forName: name) }
    let a = Account(product: "Ollama Local", name: "A", automatic: true)
    let b = Account(
      product: a.product, name: "B", endpoint: "http://127.0.0.1:1234", automatic: true)
    let state = Archive(accounts: [a, b])
    let s = Store(vault: MemoryVault(), client: Fixture(), memory: true, preferences: prefs)
    try s.commit(state)
    s.setAccountLive(a, true)
    await s.refresh(due: true, liveOnly: true)
    #expect(s.lastSuccess[a.id] != nil && s.lastSuccess[b.id] == nil)
    s.liveWorker?.cancel()
    let other = Store(vault: MemoryVault(), client: Fixture(), memory: true, preferences: prefs)
    try other.commit(state)
    other.resumeMonitoring()
    #expect(other.isLive(a) && !other.isLive(b))
    other.toggleLive()
    #expect(other.isLive(b))
    other.toggleLive()
    #expect(other.isLive(a) && !other.isLive(b))
    let now = Date.now
    other.lastSuccess[a.id] = now
    other.next[a.id] = now.addingTimeInterval(600)
    #expect(other.eligibleCheck(a, at: now) == now.addingTimeInterval(60))
    other.blocked[a.id] = now.addingTimeInterval(120)
    #expect(!other.dueForCheck(a, at: now.addingTimeInterval(90)))
    try other.remove(a)
    #expect(other.liveAccounts.isEmpty && other.liveWorker == nil)
    #expect(prefs.stringArray(forKey: "liveAccounts") == [])
  }
  @Test func mixedBatches() throws {
    let s = Store(vault: MemoryVault(), memory: true, paginate: true)
    let accounts = (0..<8).map { Account(name: String($0)) }
    try s.commit(Archive(accounts: accounts))
    let db = try #require(s.db)
    for n in 0..<30 {
      var rows = [Reading]()
      for i in 0..<12 {
        let a = accounts[(i * 5 + n) % 8]
        let time = Date(timeIntervalSince1970: Double(1_700_000_000 + (n * 7 + i) % 6))
        rows.append(Reading(account: a.id, time: time, metric: String(i % 3), used: Decimal(n)))
      }
      rows.append(Reading(account: rows[0].account, time: rows[0].time, metric: "0", used: 100))
      try s.record(rows)
      let expected = try db.load(snapshot: true).history
      #expect(s.data.history.map(\.id) == expected.map(\.id))
      for a in accounts {
        #expect(s.current(a).map(\.id) == expected.filter { $0.account == a.id }.map(\.id))
      }
    }
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_BENCHMARK"] == "1"))
  func manySeries() throws {
    let accounts = (0..<100).map { Account(name: String($0)) }
    let store = Store(vault: MemoryVault(), memory: true, paginate: true)
    let anchor = Date(timeIntervalSince1970: 1_700_000_000)
    let rows = (0..<10000).map { i in
      Reading(account: accounts[i % 100].id, time: anchor, metric: String(i / 100), used: 1)
    }
    try store.commit(Archive(accounts: accounts), append: rows)
    var reference = store.data.history
    let updates = accounts.map {
      Reading(account: $0.id, time: anchor.addingTimeInterval(1), metric: "0", used: 2)
    }
    let clock = ContinuousClock()
    struct Key: Hashable {
      let id: UUID
      let source, metric, window, model: String
    }
    let baseline = clock.measure {
      for row in updates {
        var seen = Set<Key>()
        reference = ([row] + reference).sorted { $0.time > $1.time }.filter {
          seen.insert(
            Key(
              id: $0.account, source: $0.source, metric: $0.metric, window: $0.window,
              model: $0.model)
          ).inserted
        }
      }
    }
    let current = try clock.measure { for row in updates { try store.record([row]) } }
    #expect(store.data.history.map(\.id) == reference.map(\.id))
    print("SERIES 100 updates, 10000 series, old merge", baseline, "new including SQLite", current)
  }
}

extension ServiceTests {
  @Test func linkedAnalytics() throws {
    let owner = Account(name: "Owner")
    let member = Account(name: "Member", poolSource: owner.id, poolModel: "one")
    let db = try DatabaseManager(memory: true)
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let all = [
      Reading(account: owner.id, time: now, model: "one", used: 10, limit: 20),
      Reading(account: owner.id, time: now, model: "two", used: 2, limit: 20),
      Reading(
        account: owner.id, time: now.addingTimeInterval(2), model: "one", used: 12, limit: 20),
      Reading(
        account: member.id, time: now.addingTimeInterval(-1), model: "one", used: 1, limit: 20),
      Reading(
        account: owner.id, time: now.addingTimeInterval(3), model: "one", used: 13, limit: 20),
    ]
    try db.save(Archive(accounts: [owner, member]), append: all)
    let range = now.addingTimeInterval(-1)..<now.addingTimeInterval(3)
    let index = try db.series(for: member, during: range)
    #expect(index.names == [all[0].series])
    #expect(index.groups[all[0].series]?.map(\.used) == [12, 10, 1])
    let compare = try db.series(for: nil, during: range)
    for name in compare.names + ["", "missing"] {
      let selected = try db.series(for: nil, during: range, preferred: name)
      let key = compare.names.contains(name) ? name : compare.names[0]
      #expect(selected.names == compare.names)
      #expect(selected.groups.count == 1)
      #expect(selected.groups[key]?.map(\.id) == compare.groups[key]?.map(\.id))
    }
    #expect(compare.groups.count == 2)
    #expect(compare.groups.values.reduce(0) { $0 + $1.count } == 4)
  }
}

private actor SlowService: Transport {
  var calls = 0
  var peak = 0
  var running = 0
  func get(_ url: URL, key: String?) async throws -> Data {
    calls += 1
    running += 1
    peak = max(peak, running)
    defer { running -= 1 }
    try await Task.sleep(for: .milliseconds(75))
    return Data(#"{"key":{"usage":8,"limit":10}}"#.utf8)
  }
}
extension ServiceTests {
  @Test func boundedRefresh() async throws {
    let client = SlowService()
    let vault = MemoryVault()
    let s = Store(vault: vault, client: client, memory: true)
    let profiles = (0..<20).map { Account(product: "Tavily", name: "Test \($0)", automatic: true) }
    for a in profiles { try vault.set("fixture", a.id) }
    try s.commit(Archive(accounts: profiles))
    let run = Task { await s.refresh() }
    for _ in 0..<100 where s.active.count < 5 { await Task.yield() }
    let cancelled = Task { await s.refresh(profiles.last?.id) }
    await Task.yield()
    cancelled.cancel()
    await cancelled.value
    await run.value
    #expect(await client.peak == 5)
    #expect(await client.calls == 20)
    #expect(s.active.isEmpty && s.jobs.isEmpty)
    #expect(s.data.history.count == 20)
    await s.repairHistory()
    #expect(!s.importing && !s.repairing && s.data.history.count == 20)
  }
}

extension ServiceTests {
  @Test func updateConfiguration() {
    let key = Data(repeating: 42, count: 32).base64EncodedString()
    let feed = "https://updates.example.org/appcast.xml"
    #expect(UpdateConfiguration.valid(feed: feed, key: key))
    for invalid in [
      "", "http://example.org/feed", "https://user:pass@example.org/feed", "$(QB_UPDATE_FEED)",
      "https:///path",
    ] {
      #expect(!UpdateConfiguration.valid(feed: invalid, key: key))
    }
    #expect(
      !UpdateConfiguration.valid(
        feed: feed, key: Data(repeating: 0, count: 32).base64EncodedString()))
    #expect(!UpdateConfiguration.valid(feed: feed, key: "abc"))
    #expect(!UpdateConfiguration.valid(feed: feed, key: nil))
  }
  @Test func intentReadiness() async throws {
    let s = Store(memory: true)
    var attempts = 0
    let result = try await AppContext.ready {
      attempts += 1
      return attempts > 1 ? s : nil
    }
    #expect(result === s)
    #expect(AppContext.pinnedReport(s) == "No pinned accounts")
    let a = Account(name: "Fixture", pinned: true)
    try s.commit(Archive(accounts: [a]))
    #expect(AppContext.pinnedReport(s).contains("No reading yet"))
    try s.record([Reading(account: a.id, used: 3)])
    s.errors[a.id] = "Waiting for network"
    let report = AppContext.pinnedReport(s)
    #expect(
      report.contains("Fixture") && report.contains("Waiting for network")
        && report.contains("3 used"))
    s.importing = true
    await #expect(throws: Failure.self) { _ = try await AppContext.ready { s } }
    s.importing = false
    s.db = nil
    await #expect(throws: Failure.self) { _ = try await AppContext.ready { s } }
  }
}

extension ServiceTests {
  @Test func refreshAfterCancelledLogin() async throws {
    let vault = MemoryVault()
    let s = Store(vault: vault, client: SlowService(), memory: true)
    let a = Account(product: "Tavily", name: "Reconnect", automatic: true)
    try vault.set("fixture", a.id)
    try s.commit(Archive(accounts: [a]))
    await s.refresh(a.id, waitForCompletion: false)
    let stale = try #require(s.jobs[a.id])
    stale.cancel()
    await s.refresh(a.id, verifiedLogin: true)
    #expect(s.data.history.count == 1)
    #expect(s.jobs.isEmpty && s.active.isEmpty)
  }
}
