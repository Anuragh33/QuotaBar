import Foundation
import Testing

@testable import QuotaBar

@MainActor struct MergeTests {
  @Test func additiveAndRepeatable() throws {
    let v = MemoryVault()
    let p = Plan(name: "Local", price: 60)
    let store = Store(vault: v, memory: true)
    let a = Account(
      product: "OpenRouter", name: "Local", identity: "a", automatic: true, plan: p.id)
    let existing = Reading(account: a.id, used: 5)
    try store.commit(Archive(accounts: [a], plans: [p], history: [existing]), append: [existing])
    try v.set("fixture", a.id)
    var other = a
    other.name = "Backup"
    var plan = p
    plan.price = 130
    let b = Account(
      product: "Codex", name: "B", endpoint: "/tmp/not-trusted", automatic: true, plan: p.id)
    let linked = store.sharedDraft(b)
    let incoming = Archive(
      accounts: [linked, other, b], plans: [plan],
      history: [
        existing, Reading(account: a.id, used: 7),
        Reading(account: b.id, source: "Codex CLI", metric: "Codex %", used: 20, limit: 100),
      ])
    let backup = try Backup.restored(
      Backup.encrypted(incoming, password: "backup fixture"), password: "backup fixture")
    let review = try LibraryMerge(local: store.data, incoming: backup)
    #expect(review.additions.accounts.count == 2)
    #expect(review.matched == 1 && review.skipped == 1)
    #expect(review.additions.plans.isEmpty)
    let concurrent = Reading(account: a.id, used: 8)
    try store.record([concurrent])
    try store.merge(backup, reviewed: review)
    #expect(store.data.accounts.first == a)
    #expect(store.data.accounts.dropFirst().allSatisfy { !$0.enabled && $0.endpoint.isEmpty })
    #expect(store.owner(linked)?.id == b.id)
    #expect(store.monthlyCosts["USD"] == 60)
    #expect(try v.read(a.id) == "fixture")
    let again = try LibraryMerge(local: store.data, incoming: backup)
    #expect(!again.hasChanges)
    try store.merge(backup, reviewed: again)
    let persisted = try #require(store.db).load()
    #expect(persisted.history.count == 4)
    #expect(persisted.history.contains { $0.id == concurrent.id })
  }
  @Test func conflictsAndReviewChanges() throws {
    let store = Store(memory: true)
    let a = Account(name: "Same", identity: "org")
    var sameID = a
    sameID.identity = "other"
    let b = Account(name: "B", identity: "org")
    let c = Account(name: "Different profile")
    let incoming = Archive(
      accounts: [sameID, b, c], history: [Reading(account: a.id), Reading(account: b.id)])
    try store.commit(Archive(accounts: [a]))
    let review = try LibraryMerge(local: store.data, incoming: incoming)
    #expect(review.conflicts.count == 2)
    #expect(review.skipped == 2 && review.additions.accounts.count == 1)
    try store.save(c, key: "")
    #expect(throws: Failure.self) { try store.merge(incoming, reviewed: review) }
    #expect(store.data.accounts == [a, c])
    #expect(store.data.history.isEmpty)
  }
  @Test func widgetPrivacyAndTimelines() throws {
    let s = Store(memory: true)
    let a = Account(
      product: "Codex", name: "PRIVATE", email: "PRIVATE", automatic: true, pinned: true)
    var b = s.sharedDraft(a)
    b.pinned = true
    let c = Account(product: "Claude", name: "PRIVATE", pinned: true)
    let now = Date.now
    let rows = [
      Reading(
        account: a.id, source: "Codex CLI", metric: "Codex %", used: 80, limit: 100,
        reset: now.addingTimeInterval(100)),
      Reading(account: c.id, used: 12, limit: 100, reset: now.addingTimeInterval(30)),
    ]
    s.data = Archive(accounts: [a, b, c], plans: [Plan(name: "PRIVATE", price: 8)], history: rows)
    let snapshot = s.widgetSnapshot(favorite: "Claude")
    #expect(snapshot.items.count == 2)
    #expect(snapshot.favorite == "Claude")
    #expect(snapshot.lowest(at: now)?.percent == 20)
    #expect(snapshot.lowest(at: now.addingTimeInterval(110)) == nil)
    #expect(snapshot.upcoming(at: now).first?.product == "Claude")
    let bytes = try PropertyListEncoder().encode(snapshot)
    #expect(bytes.range(of: Data("PRIVATE".utf8)) == nil)
    #expect(bytes.range(of: Data("monthly".utf8)) == nil)
    #expect(bytes.range(of: Data("paymentsEnabled".utf8)) == nil)
    #expect(try PropertyListDecoder().decode(WidgetSnapshot.self, from: bytes) == snapshot)
  }
  @Test func indexAfterMixedUpdates() throws {
    let s = Store(memory: true)
    let a = Account(name: "A")
    let b = Account(name: "B")
    try s.commit(Archive(accounts: [a, b]))
    let now = Date.now
    for n in [0, 3, 1, 5, 4, 8] {
      let value = Reading(
        account: n % 2 == 0 ? a.id : b.id, time: now.addingTimeInterval(Double(n)), used: Decimal(n)
      )
      try s.record([value])
      for account in [a, b] {
        #expect(
          s.current(account).first?.id == s.data.history.first { $0.account == account.id }?.id)
      }
    }
    try s.remove(b)
    #expect(s.primary(a)?.used == 8 && s.current(b).isEmpty)
  }
}

actor BillingFixture: Transport {
  var urls = [URL]()
  var pages: [String]
  init(_ pages: [String]) { self.pages = pages }
  func get(_ url: URL, key: String?) async throws -> Data {
    guard !pages.isEmpty, key == "fixture" else { throw Failure("Unexpected request") }
    urls.append(url)
    return Data(pages.removeFirst().utf8)
  }
}
struct GatewayTests {
  @Test func together() async throws {
    let page =
      #"{"billing_period":"2026-01","organization_id":"org","currency":"USD","data":[{"start_time":"2026-01-01T01:00:00Z","end_time":"2026-01-01T02:00:00Z","line_items":[{"cost":"0.123"},{"cost":"1.25"}]}],"next_cursor":"a+b="}"#
    let last =
      #"{"billing_period":"2026-01","organization_id":"org","currency":"USD","data":[],"next_cursor":null}"#
    let client = BillingFixture([page, last])
    let a = Account(product: "Together AI", identity: "org", automatic: true)
    let reader = TogetherBilling(now: try Date("2026-01-03T00:00:00Z", strategy: .iso8601))
    let rows = try await reader.fetch(a, key: "fixture", using: client)
    #expect(rows.first?.used == Decimal(string: "1.373"))
    #expect(await client.urls.last?.absoluteString.contains("after=a%2Bb") == true)
    #expect(await client.urls.first?.host == "api.together.ai")
    for bad in [
      [page, page], [page, last.replacingOccurrences(of: "USD", with: "EUR")],
      [page.replacingOccurrences(of: "\"org\"", with: "\"other\"")], [last],
    ] {
      await #expect(throws: Failure.self) {
        try await reader.fetch(a, key: "fixture", using: BillingFixture(bad))
      }
    }
  }
  @Test func vercel() async throws {
    let client = BillingFixture([#"{"balance":"3.25","total_used":"8.5"}"#])
    let a = Account(product: "Vercel AI Gateway", identity: "team_test", automatic: true)
    let v = MemoryVault()
    try v.set("fixture", a.id)
    let rows = try await ProviderRegistry().refresh(a, vault: v, client: client)
    #expect(rows.first?.balance == Decimal(string: "3.25"))
    #expect(rows.last?.used == Decimal(string: "8.5"))
    #expect(
      await client.urls.first?.absoluteString
        == "https://ai-gateway.vercel.sh/v1/credits?teamId=team_test")
    #expect(!rows.contains { Trends.spending($0) })
    await #expect(throws: Failure.self) {
      try await GatewayCredits().fetch(
        a, key: "fixture", using: BillingFixture([#"{"balance":"3abc","total_used":"1"}"#]))
    }
  }
}
