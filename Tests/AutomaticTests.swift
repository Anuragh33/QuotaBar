import AppKit
import Foundation
import Testing

@testable import QuotaBar

struct AutomaticTests {
  @Test func antigravity() throws {
    let data = Data(
      #"{"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.741,"reset_time":"2027-01-03T03:04:05Z"},{"window":"weekly","remaining_fraction":0.25,"reset_time":"1970-01-01T00:00:00Z"},{"window":"unknown"}]}]}}}"#
        .utf8)
    let rows = try Antigravity.parse(data, id: UUID())
    #expect(rows.count == 2)
    #expect(rows.first?.percent == 74.1)
    #expect(rows.first?.reset != nil)
    #expect(rows.last?.reset == nil)
    #expect(throws: Failure.self) { try Antigravity.parse(Data("{}".utf8), id: UUID()) }
  }
  @Test func hooks() throws {
    let id = UUID()
    let status = Data(
      #"{"transcript_path":"sensitive","context_window":{"total_input_tokens":42},"rate_limits":{"five_hour":{"used_percentage":48.2,"resets_at":1900000000},"seven_day":{"used_percentage":90}}}"#
        .utf8)
    let rows = try Capture.parse(status, id: id, gemini: false, time: .now)
    #expect(rows.count == 3)
    #expect(rows[1].percent == 10)
    #expect(rows.first?.reset == Date(timeIntervalSince1970: 1_900_000_000))
    let gemini = Data(
      #"{"llm_request":{"model":"pro","messages":["sensitive"]},"llm_response":{"usageMetadata":{"totalTokenCount":15,"cachedContentTokenCount":4},"candidates":["sensitive"]}}"#
        .utf8)
    let tokens = try Capture.parse(gemini, id: id, gemini: true, time: .now)
    #expect(tokens.count == 2)
    #expect(tokens[0].model == "pro")
    #expect(tokens[0].used == 15)
    #expect(
      try !String(decoding: JSONEncoder().encode(rows + tokens), as: UTF8.self).contains(
        "sensitive"))
    #expect(try Capture.parse(Data("{}".utf8), id: id, gemini: true, time: .now).isEmpty)
  }
  @Test @MainActor func shared() throws {
    let store = Store(memory: true)
    let source = Account(product: "Claude Code", name: "CLI", automatic: true)
    let linked = Account(
      product: "Claude", name: "Personal", automatic: true, sharedAccount: source.id)
    try store.commit(Archive(accounts: [source, linked]))
    let rows = try Capture.parse(
      Data(
        #"{"rate_limits":{"five_hour":{"used_percentage":80},"spend_limit":{"used_percentage":33}},"context_window":{"total_input_tokens":42}}"#
          .utf8), id: source.id, gemini: false, time: .now)
    try store.record(rows)
    #expect(store.current(linked).count == 1)
    #expect(store.primary(linked)?.id == rows[0].id)
    #expect(store.data.history.count == 3)
    let duplicate = Account(
      product: "Claude", name: "Duplicate", automatic: true, sharedAccount: source.id)
    #expect(throws: Failure.self) { try store.save(duplicate, key: "") }
    let codex = Account(product: "Codex", name: "Work", automatic: true)
    let chat = Account(
      product: "ChatGPT", name: "Work chat", automatic: true, sharedAccount: codex.id)
    try store.commit(Archive(accounts: [codex, chat]))
    let batchTime = Date.now
    try store.record([
      Reading(
        account: codex.id, time: batchTime, source: "Codex CLI", metric: "codex %", used: 23,
        limit: 100),
      Reading(
        account: codex.id, time: batchTime, source: "Codex CLI", metric: "review %", used: 90,
        limit: 100),
    ])
    #expect(store.current(chat).count == 1)
    #expect(store.primary(chat)?.percent == 77)
    try store.remove(codex)
    #expect(store.data.accounts.first?.automatic == false)
  }
  @Test func folderIsolation() throws {
    let folder = FileManager.default.temporaryDirectory.path
    var first = Account(product: "Gemini", name: "A", endpoint: folder, automatic: true)
    var second = Account(product: "Gemini", name: "B", endpoint: folder, automatic: true)
    #expect(throws: Failure.self) { try second.validateSource(in: [first]) }
    first.product = "Antigravity"
    second.product = "Antigravity"
    #expect(throws: Failure.self) { try second.validateSource(in: [first]) }
    first.product = "Codex"
    second.product = "Codex"
    second.email = "fixture@example.org"
    #expect(throws: Failure.self) { try second.validateSource(in: [first]) }
  }
  @Test func screenshotGuardrails() throws {
    let id = UUID()
    let rows = try Screenshot.parse(
      ["Weekly limit", "25% remaining", "Current session 15.5% used"], account: id, date: .now)
    #expect(rows[0].used == 75)
    #expect(rows[1].percent == 84.5)
    for bad in [
      ["Weekly 75%"], ["Weekly 140% used"], ["Weekly 10% left", "Weekly 90% left"],
      ["Battery 45% remaining"], ["5 hour 20% left 80% used"],
    ] {
      #expect(throws: Failure.self) { try Screenshot.parse(bad, account: id, date: .now) }
    }
  }
  @Test @MainActor func vision() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let image = NSImage(size: NSSize(width: 1024, height: 170))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 1024, height: 170).fill()
    ("Weekly limit 32% used" as NSString).draw(
      at: NSPoint(x: 60, y: 50),
      withAttributes: [.font: NSFont.systemFont(ofSize: 58), .foregroundColor: NSColor.black])
    image.unlockFocus()
    let tiff = try #require(image.tiffRepresentation)
    let png = try #require(
      NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    try png.write(to: folder.appending(path: "test.png"))
    let a = Account(product: "Gemini", name: "G", endpoint: folder.path, automatic: true)
    let store = Store(memory: true)
    try store.commit(Archive(accounts: [a]))
    store.online = false
    await store.refresh()
    await store.refresh()
    #expect(store.data.history.count == 1)
    #expect(store.primary(a)?.percent == 68)
  }
  @Test func codexRPC() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let tool = folder.appending(path: "mock-codex")
    let fixture = #"""
      #!/bin/sh
      read init
      echo '{"id":1,"result":{}}'
      read notification
      read identity
      echo '{"method":"update"}'
      echo '{"id":2,"result":{"account":{"type":"chatgpt","email":"example@example.org"}}}'
      read limits
      echo '{"id":3,"result":{"rateLimits":{"primary":{"usedPercent":47,"windowDurationMins":300}}}}'
      read final
      echo '{"id":6,"result":{"account":{"type":"chatgpt","email":"example@example.org"}}}'
      """#
    try Data(fixture.utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let client = Codex(executable: tool)
    var a = Account(
      product: "Codex", email: "example@example.org", endpoint: folder.path, automatic: true)
    let rows = try await client.fetch(a, key: nil, using: HTTP())
    #expect(rows.first?.percent == 53)
    a.email = "other@example.org"
    await #expect(throws: Failure.self) { try await client.fetch(a, key: nil, using: HTTP()) }
  }
}

extension AutomaticTests {
  @Test @MainActor func mailboxChanges() async throws {
    let a = Account(product: "Claude Code", name: "Sample", automatic: true)
    let url = Capture.file(a.id)
    let s = Store(memory: true)
    try Capture.configure(a)
    defer { try? FileManager.default.removeItem(at: url) }
    try s.commit(Archive(accounts: [a]))
    let watcher = SourceMonitor(s)
    s.signals = watcher
    watcher.update()
    let rows = try Capture.parse(
      Data(#"{"rate_limits":{"seven_day":{"used_percentage":30}}}"#.utf8), id: a.id, gemini: false,
      time: .now)
    try JSONEncoder().encode(rows).write(to: url, options: .atomic)
    for _ in 0..<50 {
      if !s.data.history.isEmpty { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    #expect(s.primary(a)?.percent == 70)
    await s.refresh(a.id)
    #expect(s.data.history.count == 1)
    try s.remove(a)
    #expect(!FileManager.default.fileExists(atPath: url.path))
  }
  @Test func installedCodexWithoutLogin() async throws {
    guard CLI.locate("codex") != nil else { return }
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data("cli_auth_credentials_store = \"file\"\n".utf8).write(
      to: folder.appending(path: "config.toml"))
    do {
      _ = try await Codex().fetch(
        Account(
          product: "Codex", email: "test@example.invalid", endpoint: folder.path, automatic: true),
        key: nil, using: HTTP())
      Issue.record("Empty CLI home should never have authenticated usage")
    } catch let error as Failure {
      #expect(error.message.contains("login missing"))
    }
  }
}

extension AutomaticTests {
  @Test func durableRetry() throws {
    let db = try DatabaseManager(memory: true)
    let a = Account(name: "Primary")
    try db.save(Archive(accounts: [a]))
    let time = Date(timeIntervalSince1970: 1_810_011_100)
    try db.setState(
      SyncState(
        account: a.id, success: time, next: time, blocked: time, error: "Rate limited", failures: 3)
    )
    let state = try #require(db.states().first)
    #expect(state.blocked == time)
    #expect(state.failures == 3)
    try db.save(Archive())
    #expect(try db.states().isEmpty)
  }
  @Test func exportFiltering() throws {
    let a = Account(name: "One")
    let b = Account(name: "Other")
    let now = Date.now
    let report = Archive(
      accounts: [a, b],
      history: [
        Reading(account: a.id, time: now, used: 3),
        Reading(account: a.id, time: now, metric: "Tokens", used: 5),
        Reading(account: b.id, time: now, used: 12),
        Reading(account: a.id, time: .distantPast, used: 8),
      ])
    let selected = report.filtered(
      product: "ChatGPT", account: a.id, metric: "Messages", from: now, to: .distantFuture)
    #expect(selected.history.count == 1)
    #expect(selected.history.first?.used == 3)
    #expect(!String(decoding: ExportManager.csv(selected), as: UTF8.self).contains("Other"))
  }
}
@Test func codexWallet() throws {
  let report = Data(
    #"{"rateLimits":{"planType":"plus","credits":{"balance":"8.25","unlimited":false}},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":65,"windowDurationMins":300},"credits":{"balance":"8.25","unlimited":false}}}}"#
      .utf8)
  let rows = try JSONDecoder().decode(CodexReport.self, from: report).rows(UUID(), date: .now)
  #expect(rows.count == 2)
  #expect(rows.first?.reportedPlan == "plus")
  #expect(rows.last?.balance == Decimal(string: "8.25"))
  #expect(rows.last?.percent == nil)
}
