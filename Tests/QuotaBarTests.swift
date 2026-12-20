import Foundation
import SwiftUI
import Testing
import XCTest

@testable import QuotaBar

final class MemoryVault: Vault, @unchecked Sendable {
  private let lock = NSLock()
  private var entries = [UUID: String]()
  func read(_ id: UUID) throws -> String? { lock.withLock { entries[id] } }
  func set(_ value: String?, _ id: UUID) throws { lock.withLock { entries[id] = value } }
}
actor Fixture: Transport {
  var requests = 0
  func get(_ url: URL, key: String?) async throws -> Data {
    requests += 1
    if key == "expired" { throw Failure("Expired", 3600) }
    if key == "limited" { throw Failure("Slow down", 600) }
    if url.path.hasPrefix("/api/") && url.host != "openrouter.ai" {
      return Data(#"{"models":[{"name":"local","size":200}]}"#.utf8)
    }
    return Data(#"{"data":{"usage":3.5,"usage_monthly":1.5,"limit":10,"limit_remaining":9}}"#.utf8)
  }
}
@MainActor struct Isolation {
  @Test func persistence() throws {
    let s = Store(memory: true)
    let p = Plan(name: "Shared", price: 120, months: 12)
    s.data.plans = [p]
    let a = Account(name: "A", identity: "one", plan: p.id)
    let b = Account(name: "B", plan: p.id)
    try s.save(a, key: "")
    try s.save(b, key: "")
    #expect(throws: Failure.self) { try s.save(Account(name: "Another", identity: "one"), key: "") }
    try s.record([Reading(account: a.id, used: 3), Reading(account: b.id, used: 6)])
    let db = try #require(s.db)
    let copy = try db.load()
    #expect(copy.accounts.count == 2)
    #expect(copy.plans.reduce(Decimal.zero) { $0 + $1.monthly } == 10)
    #expect(try db.claim(a.id, "weekly50"))
    #expect(try !db.claim(a.id, "weekly50"))
    #expect(try db.claim(b.id, "weekly50"))
    try s.remove(a)
    let after = try db.load()
    #expect(after.accounts == [b])
    #expect(after.history.map(\.account) == [b.id])
  }
  @Test func credentials() async throws {
    let vault = MemoryVault()
    let client = Fixture()
    let s = Store(vault: vault, client: client, memory: true)
    let a = Account(product: "OpenRouter", name: "First", automatic: true)
    let b = Account(product: "OpenRouter", name: "Other", automatic: true)
    try s.commit(Archive(accounts: [a, b]))
    try vault.set("private-key", a.id)
    try vault.set("separate", b.id)
    await s.refresh(a.id)
    #expect(s.current(b).isEmpty)
    #expect(s.primary(a)?.percent == 90)
    try vault.set("expired", a.id)
    await s.refresh()
    #expect(s.errors[a.id] != nil)
    #expect(s.errors[b.id] == nil)
    let previous = s.data.history.count
    try s.save(a, key: "reconnected-secret")
    await s.refresh(a.id)
    #expect(s.errors[a.id] == nil)
    #expect(s.data.history.count > previous)
    for bytes in [try JSONEncoder().encode(s.data), ExportManager.csv(s.data)] {
      let output = String(decoding: bytes, as: UTF8.self)
      #expect(!output.contains("reconnected-secret"))
      #expect(!output.contains("separate"))
    }
    try s.remove(a)
    #expect(try vault.read(a.id) == nil)
    #expect(try vault.read(b.id) == "separate")
    #expect(!s.current(b).isEmpty)
  }
  @Test func fifty() async throws {
    let client = Fixture()
    let s = Store(client: client, memory: true)
    let profiles = (0..<50).map {
      Account(
        product: "Ollama Local", name: "Server \($0)", endpoint: "http://localhost:\(12000+$0)",
        automatic: true)
    }
    try s.commit(Archive(accounts: profiles))
    await s.refresh()
    #expect(await client.requests == 100)
    #expect(Set(s.data.history.map(\.account)).count == 50)
    await s.refresh(due: true)
    #expect(await client.requests == 100)
  }
  @Test func rateLimit() async throws {
    let v = MemoryVault()
    let client = Fixture()
    let a = Account(product: "OpenRouter", name: "Test", automatic: true)
    let s = Store(vault: v, client: client, memory: true)
    try s.commit(Archive(accounts: [a]))
    try v.set("limited", a.id)
    s.online = false
    await s.refresh()
    #expect(await client.requests == 0)
    s.online = true
    await s.refresh()
    await s.refresh()
    #expect(await client.requests == 1)
  }
}
final class DomainTests: XCTestCase {
  func testUnknownAndReset() {
    let id = UUID()
    XCTAssertNil(Reading(account: id).percent)
    XCTAssertNil(Reading(account: id, used: 5, limit: 0).percent)
    XCTAssertNil(Reading(account: id, used: 5, limit: 10, reset: .distantPast).validPercent)
    XCTAssertEqual(Reading(account: id, used: 5, limit: 10, reset: .distantFuture).validPercent, 50)
  }
  func testOrigins() {
    for invalid in [
      "http://example.org", "https://user:key@example.com", "https://example.com?key=123",
      "file:///tmp", "http://localhost.evil.com",
    ] { XCTAssertThrowsError(try Ollama.base(invalid)) }
  }
  func testLiveInventory() async throws {
    guard let origin = ProcessInfo.processInfo.environment["QB_LIVE_OLLAMA"] else {
      throw XCTSkip("Opt-in server")
    }
    let rows = try await Ollama().fetch(
      Account(product: "Ollama Local", endpoint: origin), key: nil, using: HTTP())
    XCTAssertTrue(rows.contains { $0.metric == "Installed models" })
    XCTAssertTrue(rows.contains { $0.metric == "Running models" })
  }
  func testRedirect() async throws {
    guard let url = ProcessInfo.processInfo.environment["QB_REDIRECT"].flatMap(URL.init(string:))
    else { throw XCTSkip("Opt-in redirect fixture") }
    do {
      _ = try await HTTP().get(url, key: "test")
      XCTFail()
    } catch let failure as Failure { XCTAssertEqual(failure.message, "HTTP 302") }
    let http = HTTP(limit: 4)
    for path in ["known", "unknown"] {
      do {
        _ = try await http.get(url.appending(path: path))
        XCTFail("Expected oversized response rejection")
      } catch let failure as Failure {
        XCTAssertTrue(failure.message.contains("size limit"))
      }
    }
    let body = try await http.get(url.appending(path: "exact"))
    XCTAssertEqual(body, Data("1234".utf8))
  }
}
@Test func codexWindows() throws {
  let raw = Data(
    #"{"rateLimits":{"primary":{"usedPercent":4}},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":40,"windowDurationMins":300,"resetsAt":123456},"secondary":{"usedPercent":87,"resetsAt":234567}}}}"#
      .utf8)
  let rows = try JSONDecoder().decode(CodexReport.self, from: raw).rows(UUID(), date: .now)
  #expect(rows.count == 2)
  #expect(rows.first?.percent == 60)
  #expect(rows[1].reset != rows[0].reset)
}
@Test func generationPrivacy() throws {
  let raw = Data(
    #"{"done":true,"created_at":"2026-12-02T10:00:00Z","model":"local","eval_count":50,"eval_duration":2000000000,"response":"secret content"}"#
      .utf8)
  let rows = try JSONDecoder().decode(Generation.self, from: raw).rows(UUID())
  #expect(rows.last?.used == 25)
  #expect(
    try !String(decoding: JSONEncoder().encode(rows), as: UTF8.self).contains("secret content"))
}

@MainActor struct ViewTests {
  @Test func accountAndPopover() throws {
    _ = NSApplication.shared
    let s = Store(demo: true)
    let account = try #require(s.data.accounts.first)
    let view = AccountCard(s: s, a: account, compact: false) { _ in }.frame(width: 370)
    let image = ImageRenderer(content: view).nsImage
    #expect((image?.size.height ?? 0) > 100)
    let pop = NSHostingView(rootView: Popover(s: s))
    #expect(pop.fittingSize.width >= 350)
    #expect(s.pinned.count == 2)
  }
}
@Test func forecast() {
  let now = Date(timeIntervalSince1970: 1_900_000_000)
  let id = UUID()
  var rows = (0..<3).map {
    Reading(
      account: id, time: now.addingTimeInterval(Double(-600 * $0)), used: Decimal(80 - 10 * $0),
      limit: 100, reset: now.addingTimeInterval(4000))
  }
  #expect(AnalyticsManager.exhaustion(rows, now: now) == now.addingTimeInterval(1200))
  #expect(AnalyticsManager.latest(rows, per: .month).count == 1)
  rows[1].reset = nil
  #expect(AnalyticsManager.exhaustion(rows, now: now) == nil)
}

@Test func keychainRoundTrip() throws {
  let keychain = Keychain()
  let a = UUID()
  let b = UUID()
  defer {
    try? keychain.set(nil, a)
    try? keychain.set(nil, b)
  }
  try keychain.set("fixture-A", a)
  try keychain.set("fixture-B", b)
  try keychain.set("replacement", a)
  #expect(try keychain.read(a) == "replacement")
  try keychain.set(nil, a)
  #expect(try keychain.read(a) == nil)
  #expect(try keychain.read(b) == "fixture-B")
}
@Test func creditSources() async throws {
  struct Balances: Transport {
    func get(_ url: URL, key: String?) async throws -> Data {
      switch url.host {
      case "api.deepseek.com":
        return Data(#"{"balance_infos":[{"currency":"CNY","total_balance":"12.07"}]}"#.utf8)
      case "api.moonshot.ai": return Data(#"{"data":{"available_balance":23.96}}"#.utf8)
      default: throw Failure("Wrong host")
      }
    }
  }
  let a = Account()
  let deep = try await DeepSeek().fetch(a, key: "fixture", using: Balances())
  let kimi = try await Kimi().fetch(a, key: "fixture", using: Balances())
  #expect(deep.first?.balance == Decimal(string: "12.07"))
  #expect(kimi.first?.balance == Decimal(string: "23.96"))
  #expect(deep.first?.percent == nil)
}
