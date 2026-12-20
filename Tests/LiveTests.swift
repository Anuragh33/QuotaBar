import Foundation
import Testing

@testable import QuotaBar

private struct BillFixture: Transport {
  let response: String
  func get(_ url: URL, key: String?) async throws -> Data { throw Failure("Unexpected GET") }
  func send(_ request: URLRequest) async throws -> Data {
    let auth = request.value(forHTTPHeaderField: "Authorization")
    if request.url?.host == "api.github.com" {
      #expect(request.httpMethod == "GET")
      #expect(request.url?.path == "/users/sample/settings/billing/ai_credit/usage")
      #expect(request.url?.query?.contains("month=") == true)
      #expect(auth == "Bearer test")
    } else {
      #expect(request.url?.absoluteString == "https://api.cursor.com/teams/spend")
      #expect(request.httpMethod == "POST")
      #expect(auth == "Basic dGVzdDo=")
      let body =
        try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
      #expect(body?["searchTerm"] as? String == "a@example.test")
    }
    return Data(response.utf8)
  }
}

@MainActor struct LiveTests {
  @Test func copilot() async throws {
    let year = Trends.utc.component(.year, from: .now)
    let month = Trends.utc.component(.month, from: .now)
    let json =
      #"{"user":"Sample","timePeriod":{"year":\#(year),"month":\#(month)},"usageItems":[{"product":"Copilot AI Credits","unitType":"ai-credits","grossQuantity":2.5},{"product":"Copilot","unitType":"credits","grossQuantity":7},{"product":"Other","unitType":"credits","grossQuantity":100}]}"#
    let a = Account(product: "GitHub Copilot", name: "test", identity: "Sample", automatic: true)
    let v = MemoryVault()
    try v.set("test", a.id)
    let s = Store(vault: v, client: BillFixture(response: json), memory: true)
    try s.commit(Archive(accounts: [a]))
    await s.refresh(due: true)
    #expect(s.primary(a)?.used == 9.5)
    for invalid in [
      json.replacingOccurrences(of: "Sample", with: "other"),
      json.replacingOccurrences(of: "ai-credits", with: "requests"),
      json.replacingOccurrences(of: "\"month\":\(month)", with: "\"month\":0"),
    ] {
      await #expect(throws: Failure.self) {
        try await CopilotBilling().fetch(a, key: "test", using: BillFixture(response: invalid))
      }
    }
    var changed = a
    changed.identity = "other"
    #expect(throws: Failure.self) { try s.validateProfile(changed) }
    changed.identity = "../other"
    #expect(throws: Failure.self) { try changed.checkMember() }
  }
  @Test func cursor() async throws {
    let a = Account(product: "Cursor", name: "A", email: "A@example.test", automatic: true)
    let response =
      #"{"totalPages":1,"teamMemberSpend":[{"email":"ba@example.test","spendCents":71},{"email":"a@example.test","spendCents":123.45}]}"#
    let client = BillFixture(response: response)
    let s = Store(vault: MemoryVault(), client: client, memory: true)
    try s.save(a, key: "test")
    await s.refresh()
    #expect(s.primary(a)?.used == Decimal(string: "1.2345"))
    #expect(s.monthlyAPI() == nil)
    var b = a
    b.id = UUID()
    #expect(throws: Failure.self) { try s.save(b, key: "test") }
    var other = a
    other.email = "b@example.test"
    let review = try LibraryMerge(local: s.data, incoming: Archive(accounts: [other, b]))
    #expect(review.conflicts.count == 2)
    b.email = "b@example.test"
    b.enabled = false
    try s.save(b, key: "test")
    for invalid in [
      response.replacingOccurrences(of: "ba@", with: "a@"),
      response.replacingOccurrences(of: "a@", with: "c@"),
      response.replacingOccurrences(of: "123.45", with: "-1"),
    ] {
      await #expect(throws: Failure.self) {
        try await CursorSpend().fetch(a, key: "test", using: BillFixture(response: invalid))
      }
    }
  }
  @Test func liveSchedule() async throws {
    let client = Fixture()
    let vault = MemoryVault()
    let s = Store(vault: vault, client: client, memory: true)
    let a = Account(product: "Ollama Local", name: "A", automatic: true)
    let b = Account(product: "Ollama Local", name: "B", interval: 0, automatic: true)
    let c = Account(product: "Ollama Local", name: "C", automatic: true, enabled: false)
    try s.commit(Archive(accounts: [a, b, c]))
    let now = Date.now
    s.lastSuccess[a.id] = now.addingTimeInterval(-61)
    s.next[a.id] = now.addingTimeInterval(500)
    #expect(!s.dueForCheck(a))
    s.liveUntil = now.addingTimeInterval(300)
    #expect(s.dueForCheck(a))
    #expect(!s.dueForCheck(a, at: now.addingTimeInterval(301)))
    s.errors[a.id] = "retry"
    #expect(!s.dueForCheck(a))
    s.errors[a.id] = nil
    s.blocked[a.id] = now.addingTimeInterval(60)
    #expect(!s.dueForCheck(a))
    s.blocked[a.id] = nil
    await s.refresh(due: true)
    #expect(Set(s.lastSuccess.keys) == [a.id])
    #expect(!s.current(a).isEmpty)
    #expect(!s.dueForCheck(a))
    #expect(s.data.accounts == [a, b, c])
  }
  @Test func hourBoundaries() throws {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let end = try Date("2026-11-01T10:00:00Z", strategy: .iso8601)
    let id = UUID()
    let rows = (0..<181).map {
      Reading(account: id, time: end.addingTimeInterval(-60 * Double($0)), used: 1)
    }
    let heat = Trends.activity(rows, calendar: c)
    #expect(heat.cells[1] == 120)
    #expect(heat.cells[2] == 1)
    #expect(heat.cells[0] == 60)
    #expect(AnalyticsManager.latest(rows, per: .hour, calendar: c).count == 4)
  }
  @Test func rangesAndSampling() throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let a = Account(product: "Codex", name: "Account", automatic: true)
    let linked = Account(name: "Chat", automatic: true, sharedAccount: a.id)
    let b = Account(name: "Other")
    let end = Date.now
    let rows: [Reading] = (0..<500).map { (n: Int) -> Reading in
      let used = Decimal(n == 200 ? 100 : n % 7)
      return Reading(
        account: n % 2 == 0 ? a.id : b.id, time: end.addingTimeInterval(-Double(n)),
        source: "Codex CLI", metric: "codex %", used: used, limit: 100)
    }
    try s.commit(Archive(accounts: [a, linked, b], history: rows), append: rows)
    let range = end.addingTimeInterval(-100)..<end.addingTimeInterval(-10)
    #expect(s.observations(nil, during: range).count == 90)
    #expect(
      s.observations(linked, during: range).map(\.id)
        == rows.filter { $0.account == a.id && range.contains($0.time) }.map(\.id))
    let plotted = AnalyticsManager.plot(rows, remaining: true, budget: 32)
    #expect(plotted.count <= 32)
    for i in [0, 1, 200, 498, 499] { #expect(plotted.contains { $0.id == rows[i].id }) }
    #expect(AnalyticsManager.nearest(rows, to: end.addingTimeInterval(-55.6))?.id == rows[56].id)
    #expect(AnalyticsManager.nearest(rows, to: .distantPast)?.id == rows.last?.id)
    #expect(AnalyticsManager.nearest([], to: end) == nil)
  }
}
