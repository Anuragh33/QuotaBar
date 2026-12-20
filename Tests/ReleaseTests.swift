import SwiftUI
import Testing

@testable import QuotaBar

struct ReleaseTests {
  @Test func protectedBackup() async throws {
    let plan = Plan(name: "Sample plan", price: 45)
    let a = Account(
      product: "Codex", name: "Sensitive account label", endpoint: "/never/trust/imported/path",
      automatic: true, plan: plan.id)
    let b = Account(product: "ChatGPT", name: "Shared", automatic: true, sharedAccount: a.id)
    let r = Reading(account: a.id, source: "Codex CLI", used: 12)
    let original = Archive(accounts: [a, b], plans: [plan], history: [r])
    let password = "fixture long password"
    let data = try Backup.encrypted(original, password: password)
    #expect(data.range(of: Data(a.name.utf8)) == nil)
    #expect(try data != Backup.encrypted(original, password: password))
    #expect(throws: Failure.self) { try Backup.restored(data, password: "wrong password") }
    var damaged = data
    damaged[damaged.count - 1] ^= 1
    #expect(throws: Failure.self) { try Backup.restored(damaged, password: password) }
    #expect(throws: Failure.self) { try Backup.restored(data.prefix(20), password: password) }
    #expect(throws: Failure.self) { try Backup.restored(data, password: nil) }
    for result in [
      try Backup.restored(data, password: password),
      try Backup.restored(JSONEncoder().encode(original), password: nil),
    ] {
      #expect(result.accounts.count == 2)
      #expect(result.accounts.allSatisfy { !$0.enabled })
      #expect(result.accounts.first?.endpoint == "")
      #expect(result.accounts.last?.linked == a.id)
      #expect(result.plans.first?.id == plan.id)
      #expect(result.history.first?.id == r.id)
    }
  }
  let now = Date(timeIntervalSince1970: 1_768_046_400)
  func samples() -> [Reading] {
    let id = UUID()
    return (0..<4).map { i in
      Reading(
        account: id, time: now.addingTimeInterval(-Double(i) * 1800), used: Decimal(60 - i * 5),
        limit: 100, reset: now.addingTimeInterval(18000))
    }
  }
  @Test func rates() throws {
    var rows = samples()
    let trend = try #require(Trends.forecast(rows, now: now))
    #expect(trend.hourly == 10)
    #expect(trend.daily == 240)
    #expect(trend.exhaustion == now.addingTimeInterval(14400))
    #expect(trend.projected == 0)
    #expect(Trends.forecast(rows, now: now.addingTimeInterval(3800)) == nil)
    rows[1].reset = now
    #expect(Trends.forecast(rows, now: now) == nil)
    rows = samples()
    rows[1].used = 90
    #expect(Trends.forecast(rows, now: now) == nil)
    rows = samples()
    rows[1].source = "Other"
    #expect(Trends.forecast(rows, now: now) == nil)
  }
  @Test func spending() throws {
    let anchor = try Date("2026-02-10T00:00:00Z", strategy: .iso8601)
    let id = UUID()
    var rows = (0..<3).map { i in
      Reading(
        account: id, time: anchor.addingTimeInterval(-86400 * Double(i)), source: "Key API",
        metric: "Spend USD", window: "Monthly", used: Decimal(90 - i * 10))
    }
    let result = try #require(Trends.forecast(rows, now: anchor))
    #expect(abs(result.projected - 280) < 0.001)
    #expect(result.exhaustion == nil)
    rows[2].time = anchor.addingTimeInterval(-15 * 86400)
    #expect(Trends.forecast(rows, now: anchor) == nil)
    let range = ChartPeriod.previous.dates(
      from: anchor, to: anchor, now: anchor, calendar: Trends.utc)
    #expect(range.lowerBound == (try Date("2026-01-01T00:00:00Z", strategy: .iso8601)))
    #expect(range.upperBound == (try Date("2026-02-01T00:00:00Z", strategy: .iso8601)))
  }
  @Test func heatmap() throws {
    var rows = samples()
    let other = samples()
    let activity = Trends.activity(rows + other, calendar: Trends.utc)
    #expect(activity.cells.values.reduce(0, +) == 30)
    #expect(activity.peak != nil)
    rows[1].reset = now
    #expect(Trends.activity(rows).cells.values.reduce(0, +) == 5)
    rows[1].limit = nil
    let counts = Trends.activity([rows[1]])
    #expect(counts.observations)
    #expect(counts.cells.values.reduce(0, +) == 1)
  }
  @MainActor @Test func renderTrends() throws {
    _ = NSApplication.shared
    let host = NSHostingView(rootView: TrendPanel(rows: samples(), single: true).frame(width: 570))
    #expect(host.fittingSize.width <= 575)
    #expect(host.fittingSize.height > 160)
  }
}

actor CostFixture: Transport {
  var requests = [URLRequest]()
  var pages: [String]
  init(_ pages: [String]) { self.pages = pages }
  func get(_ url: URL, key: String?) async throws -> Data { throw Failure("Unexpected route") }
  func send(_ request: URLRequest) async throws -> Data {
    requests.append(request)
    guard !pages.isEmpty else { throw Failure("No more pages") }
    return Data(pages.removeFirst().utf8)
  }
}
struct CostTests {
  @Test func organizations() async throws {
    let now = try Date("2026-01-10T00:00:00Z", strategy: .iso8601)
    let first =
      #"{"data":[{"start_time":1767225600,"results":[{"amount":{"value":0.35,"currency":"usd"}}]}],"has_more":true,"next_page":"x+y="}"#
    let second =
      #"{"data":[{"start_time":1767312000,"results":[{"amount":{"value":0.5,"currency":"usd"}}]}],"has_more":false}"#
    let open = CostFixture([first, second])
    let a = Account(product: "OpenAI API", name: "Sample", identity: "org", automatic: true)
    let reader = OrganizationCosts(anthropic: false, now: now)
    let reports = try await reader.fetch(a, key: "example", using: open)
    #expect(reports.first?.used == Decimal(string: "0.85"))
    let requests = await open.requests
    #expect(requests.first?.url?.host == "api.openai.com")
    #expect(requests.last?.url?.absoluteString.contains("x%2By") == true)
    #expect(requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer example")
    let claude = CostFixture([
      #"{"data":[{"starting_at":"2026-01-01T00:00:00.000Z","results":[{"amount":"123.78912","currency":"USD"}]}],"has_more":false}"#
    ])
    let b = Account(product: "Anthropic API", name: "Sample", identity: "org", automatic: true)
    let result = try await OrganizationCosts(anthropic: true, now: now).fetch(
      b, key: "fixture", using: claude)
    #expect(result.first?.used == Decimal(string: "1.2378912"))
    let call = await claude.requests.first
    #expect(call?.value(forHTTPHeaderField: "x-api-key") == "fixture")
    #expect(call?.url?.host == "api.anthropic.com")
    #expect(call?.value(forHTTPHeaderField: "Authorization") == nil)
    for pages in [
      [first, first], [first, second.replacingOccurrences(of: "usd", with: "eur")],
      [#"{"data":[],"has_more":false}"#],
    ] {
      await #expect(throws: Failure.self) {
        try await reader.fetch(a, key: "fixture", using: CostFixture(pages))
      }
    }
  }
}
