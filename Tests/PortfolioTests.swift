import SwiftUI
import Testing

@testable import QuotaBar

@MainActor struct PortfolioTests {
  @Test func sharedViewAndFilters() throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let p = Plan(name: "Work plan", price: 120, months: 12)
    let a = Account(
      product: "Codex", name: "Sam", group: "Work", automatic: true, pinned: true, plan: p.id)
    let b = s.sharedDraft(a)
    let c = Account(product: "ChatGPT", name: "Sam", group: "Home")
    let rows = [
      Reading(
        account: a.id, source: "Codex CLI", metric: "Codex %", model: "Work model", used: 90,
        limit: 100, reset: .now.addingTimeInterval(90)),
      Reading(account: c.id, time: .now.addingTimeInterval(-200000), used: 5, limit: 100),
    ]
    try s.commit(
      Archive(
        accounts: [a, b, c],
        plans: [
          p, Plan(name: "Euro", currency: "EUR", price: 12),
          Plan(name: "Cancelled", price: 88, cancelled: true),
        ], history: rows), append: rows)
    #expect(s.near == 1)
    #expect(s.monthlyCosts == ["USD": 10, "EUR": 12])
    #expect(s.matches(AccountFilter(query: "work plan")).isEmpty)
    #expect(s.matches(AccountFilter(profile: c.id)) == [c])
    #expect(
      s.matches(AccountFilter(product: "ChatGPT", group: "Work", model: "Work model", days: 1)) == [
        b
      ])
    #expect(s.matches(AccountFilter(state: .monitoring, pinned: true)) == [a])
    #expect(s.matches(AccountFilter(resetSoon: true)) == [a, b])
    #expect(s.matches(AccountFilter(order: .capacity)).last == c)
    #expect(s.matches(AccountFilter(days: 1)).count == 2)
    #expect(s.primary(b)?.validPercent == 10)
    let sample = Reading(
      account: a.id, time: .now.addingTimeInterval(1), source: "Codex CLI", metric: "Codex %",
      used: 40, limit: 100)
    try s.record([sample])
    #expect(s.primary(b)?.validPercent == 60)
    #expect(s.near == 0)
    s.data.accounts[0].enabled = false
    #expect(s.connection(b) == .paused)
  }
  @Test func isolatedSpend() async throws {
    let v = MemoryVault()
    let s = Store(vault: v, client: Fixture(), memory: true)
    let a = Account(product: "OpenRouter", name: "A", automatic: true)
    let b = Account(product: "OpenRouter", name: "B", automatic: true)
    try s.commit(Archive(accounts: [a, b]))
    try v.set("one", a.id)
    try v.set("two", b.id)
    #expect(throws: Failure.self) { try s.save(b, key: "one") }
    #expect(try v.read(b.id) == "two")
    await s.refresh()
    await s.refresh()
    #expect(s.monthlyAPI() == 3)
    #expect(s.monthlyAPI(now: Date.now.addingTimeInterval(60 * 86400)) == nil)
    try s.setPaused(a, true)
    #expect(s.connection(s.data.accounts[0]) == .paused)
    #expect(s.connection(b) == .monitoring)
    #expect(s.monthlyAPI() == 3)
  }
  @Test func organizationIdentity() {
    let s = Store(vault: MemoryVault(), memory: true)
    let first = LoginCandidate(
      tool: .claude, directory: "/a", state: .connected, email: "one@example.org",
      organization: "org")
    s.data.accounts = [first.draft()]
    var next = first
    next.directory = "/b"
    #expect(s.duplicate(next.draft()) != nil)
    next.organization = "other"
    #expect(s.duplicate(next.draft()) == nil)
    next.organization = nil
    #expect(s.duplicate(next.draft()) == nil)
  }
  @Test func dashboardViews() throws {
    _ = NSApplication.shared
    let demo = Store(demo: true)
    let empty = Store(vault: MemoryVault(), memory: true)
    for tool in LoginTool.allCases {
      empty.logins.accept(.init(tool: tool, directory: tool.home, state: .unavailable))
    }
    let overview = PortfolioView(s: demo, filter: .constant(AccountFilter()))
    let controls = FilterControls(s: demo, f: .constant(AccountFilter()), grid: .constant(true))
    let preview = VStack(spacing: 16) {
      overview
      controls
      AccountCard(s: demo, a: demo.data.accounts[0], compact: false) { _ in }
    }.frame(width: 570).padding()
    let firstRun = VStack {
      StartHere(s: empty)
      Connections(s: empty)
    }.frame(width: 570).padding()
    for (name, view) in [("portfolio", AnyView(preview)), ("start", AnyView(firstRun))] {
      let host = NSHostingView(rootView: view)
      let size = host.fittingSize
      #expect(size.height > 200)
      #expect(size.width <= 620)
      if let path = ProcessInfo.processInfo.environment["QB_LAYOUT_DIR"] {
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appending(path: name + ".png"))
      }
    }
  }
}

extension PortfolioTests {
  @Test func retention() throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let a = Account(name: "first")
    let b = Account(name: "second")
    let old = Date.now.addingTimeInterval(-100 * 86400)
    let rows = [
      Reading(account: a.id), Reading(account: b.id, time: old),
      Reading(account: a.id, time: old, model: "Separate"), Reading(account: a.id, time: old),
      Reading(account: b.id, time: old.addingTimeInterval(-20)),
    ]
    try s.commit(Archive(accounts: [a, b], history: rows), append: rows)
    try s.prune(days: 0)
    #expect(s.data.history.count == 5)
    try s.prune(days: 30)
    let kept = Set(rows.prefix(3).map(\.id))
    #expect(Set(s.data.history.map(\.id)) == kept)
    let db = try #require(s.db)
    #expect(try Set(db.load().history.map(\.id)) == kept)
  }
}

extension PortfolioTests {
  @Test func localDiscovery() async throws {
    let fake = Fixture()
    let s = Store(vault: MemoryVault(), client: fake, memory: true)
    s.logins.checkLocal([])
    for _ in 0..<40 {
      if s.logins.localModelCount != nil { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(s.logins.localModelCount == 1)
    #expect(s.data.accounts.isEmpty)
    #expect(await fake.requests == 1)
    let a = Account(product: "Ollama Local", name: "A", automatic: true)
    try s.commit(Archive(accounts: [a]))
    s.logins.checkLocal([a])
    #expect(s.logins.localModelCount == nil)
    #expect(await fake.requests == 1)
    #expect(throws: Failure.self) {
      try s.save(
        Account(
          product: a.product, name: "B", endpoint: "http://localhost:11434/", automatic: true),
        key: "")
    }
    await s.refresh()
    #expect(s.matches(AccountFilter(model: "local")) == [a])
    #expect(
      !Ollama.hasDefault([
        Account(product: a.product, endpoint: "http://localhost:11435", automatic: true)
      ]))
  }
}

extension PortfolioTests {
  @Test func scopedExports() throws {
    let plan = Plan(name: "Shared", price: 60, months: 12, payment: "PRIVATE", notes: "PRIVATE")
    let a = Account(
      product: "Codex", name: "=value", email: "PRIVATE", identity: "PRIVATE", endpoint: "PRIVATE",
      plan: plan.id, hookFolder: "PRIVATE", boundEmail: "PRIVATE", boundOrganization: "PRIVATE")
    let b = Account(name: "B", plan: plan.id)
    let archive = Archive(accounts: [a, b], plans: [plan, Plan(name: "Other")])
    let byProduct = ProfileExport(archive, product: "Codex", account: nil)
    let profiles = ProfileExport(archive, product: "", account: a.id)
    for report in [byProduct, profiles] {
      #expect(!report.columns.contains("plan"))
      #expect(report.rows.count == 1)
      #expect(report.columns.count == report.rows[0].count)
      for csv in [true, false] {
        let text = String(decoding: try report.data(csv: csv), as: UTF8.self)
        #expect(!text.contains("PRIVATE"))
        #expect(!text.contains("Other"))
      }
    }
    #expect(try String(decoding: profiles.data(csv: true), as: UTF8.self).contains("'=value"))
    #expect(ProfileExport(archive, product: "", account: nil).rows.count == 2)
  }
}

extension PortfolioTests {
  @Test func profileChangesKeepSchedule() throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let a = Account(product: "DeepSeek", name: "One", interval: 30, automatic: true)
    let b = Account(product: "DeepSeek", name: "Two", interval: 30, automatic: true)
    try store.commit(Archive(accounts: [a, b]))
    let deadline = Date.now.addingTimeInterval(500)
    store.next[a.id] = deadline
    store.blocked[a.id] = deadline
    store.errors[a.id] = "Retry later"
    var new = a
    new.name = "  Studio   "
    new.enabled = false
    new.interval = 1
    try store.updateAppearance(new)
    try store.togglePin(a.id)
    try store.moveAccount(a.id, to: b.id)
    let changed = try #require(store.data.accounts.last)
    #expect(changed.name == "Studio" && changed.pinned)
    #expect(changed.interval == 30 && changed.enabled)
    #expect(store.next[a.id] == deadline && store.blocked[a.id] == deadline)
    #expect(store.errors[a.id] == "Retry later" && store.jobs.isEmpty)
    #expect(store.stillMonitoring(a) && !store.stillMonitoring(new))
    let db = try #require(store.db)
    let loaded = try db.load()
    #expect(loaded.accounts == [b, changed])
    new.name = " "
    #expect(throws: Failure.self) { try store.updateAppearance(new) }
    #expect(store.data.accounts == loaded.accounts)
  }
}
