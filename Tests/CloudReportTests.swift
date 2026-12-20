import Foundation
import Testing

@testable import QuotaBar

private struct Reports: Transport {
  let replies: [String: String]
  func get(_ url: URL, key: String?) async throws -> Data {
    guard key == "fixture", let body = replies[url.absoluteString] else {
      throw Failure("Unexpected URL or token")
    }
    return Data(body.utf8)
  }
}
private actor Counters: Transport {
  var tokens = 6
  func increment() { tokens += 1 }
  func get(_ url: URL, key: String?) async throws -> Data {
    Data("vllm:prompt_tokens_total 4\nvllm:generation_tokens_total \(tokens)".utf8)
  }
}
@MainActor struct CloudReportTests {
  @Test func miniMax() async throws {
    let path = "https://api.minimax.io/backend/account/token_plan/remains_percent"
    let body =
      #"{"base_resp":{"status_code":0},"model_remains":[{"model_name":"general","current_interval_used_percent":"8%","current_interval_total_percent":"100%","current_interval_status":1,"end_time":1796731215319,"current_weekly_status":3}]}"#
    let a = Account(product: "MiniMax", name: "Test", automatic: true)
    let store = Store(vault: MemoryVault(), client: Reports(replies: [path: body]), memory: true)
    try store.save(a, key: "fixture")
    await store.refresh()
    let rows = store.current(a)
    #expect(rows.count == 2)
    let short = try #require(rows.first { $0.window == "5 hours" })
    #expect(short.remaining == 92)
    #expect(short.reset == Date(timeIntervalSince1970: 1796731215.319))
    #expect(rows.first { $0.window == "Weekly" }?.unlimited == true)
    for invalid in [
      body.replacingOccurrences(of: "8%", with: "101%"),
      body.replacingOccurrences(of: "general", with: "unknown"),
      #"{"base_resp":{"status_code":1016}}"#,
    ] {
      await #expect(throws: Failure.self) {
        try await MiniMaxUsage().fetch(a, key: "fixture", using: Reports(replies: [path: invalid]))
      }
    }
  }
  @Test func hubAccounts() async throws {
    let api = "https://huggingface.co/api/"
    let client = Reports(replies: [
      api + "whoami-v2": #"{"name":"Demo"}"#,
      api + "settings/billing/credits": #"{"balanceUsd":4.25,"billingMode":"prepaid"}"#,
      api + "organizations/demo/billing/credits": #"{"balanceUsd":10,"billingMode":"postpaid"}"#,
    ])
    let s = Store(vault: MemoryVault(), client: client, memory: true)
    let a = Account(product: "Hugging Face", name: "User", identity: "demo", automatic: true)
    let b = Account(product: a.product, name: "Company", identity: "org/demo", automatic: true)
    try s.save(a, key: "fixture")
    try s.save(b, key: "fixture")
    await s.refresh()
    #expect(s.primary(a)?.balance == Decimal(string: "4.25"))
    #expect(s.primary(b)?.balance == 10)
    var copy = b
    copy.id = UUID()
    #expect(throws: Failure.self) { try s.save(copy, key: "fixture") }
    for identity in ["someone", "org/../other", "org/", "user?query"] {
      let bad = Account(product: a.product, name: "Test", identity: identity, automatic: true)
      await #expect(throws: Failure.self) {
        try await HubCredits().fetch(bad, key: "fixture", using: client)
      }
    }
  }
  @Test func azure() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let bin = dir.appending(path: "az")
    let sub = UUID().uuidString
    let id =
      "/subscriptions/\(sub)/resourceGroups/group/providers/Microsoft.CognitiveServices/accounts/test"
    let a = Account(product: "Azure OpenAI", name: "Resource", identity: id, automatic: true)
    let stamp = Trends.utc.startOfDay(for: .now).ISO8601Format()
    let script = """
      #!/bin/sh
      [ "$1 $2 $3" = "monitor metrics list" ] && [ "$5" = "\(id)" ] && [ "$7" = "\(sub)" ] || exit 1
      echo '{"value":[{"id":"\(id)/providers/Microsoft.Insights/metrics/GeneratedTokens","name":{"value":"GeneratedTokens"},"timeseries":[{"data":[{"timeStamp":"\(stamp)","total":10},{"timeStamp":"\(stamp)","total":null}]}]}]}'
      """
    let provider = AzureMetrics(executable: bin)
    for fixture in [
      script, script.replacingOccurrences(of: "/test/providers", with: "/other/providers"),
      script.replacingOccurrences(of: "null", with: "12"),
    ] {
      try fixture.write(to: bin, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bin.path)
      if fixture == script {
        let rows = try await provider.fetch(a, key: nil, using: Fixture())
        #expect(rows.first?.used == 10 && rows.first?.metric == "Output tokens")
      } else {
        await #expect(throws: Failure.self) {
          try await provider.fetch(a, key: nil, using: Fixture())
        }
      }
    }
  }
  @Test func localLive() async throws {
    let client = Counters()
    let s = Store(vault: MemoryVault(), client: client, memory: true)
    let a = Account(
      product: "OpenAI compatible", name: "Local", endpoint: "http://127.0.0.1:8000",
      automatic: true)
    let remote = Account(
      product: "Ollama Local", name: "Remote", endpoint: "https://example.org", automatic: true)
    try s.commit(Archive(accounts: [a, remote]))
    s.liveUntil = Date.now.addingTimeInterval(3600)
    s.setRapidLocal(true)
    defer { s.setRapidLocal(false) }
    await s.refresh(due: true, loopbackOnly: true)
    let now = Date.now
    #expect(s.lastSuccess[remote.id] == nil)
    s.next[remote.id] = now.addingTimeInterval(900)
    s.lastSuccess[remote.id] = now.addingTimeInterval(-6)
    #expect(!s.dueForCheck(remote))
    #expect(!s.dueForCheck(a, at: now.addingTimeInterval(4)))
    #expect(s.dueForCheck(a, at: now.addingTimeInterval(6)))
    s.lastSuccess[a.id] = now.addingTimeInterval(-6)
    await s.refresh(due: true, loopbackOnly: true)
    #expect(s.data.history.count == 2)
    #expect(!s.unchangedSnapshot(a, s.current(a), now: now.addingTimeInterval(301)))
    await client.increment()
    s.lastSuccess[a.id] = now.addingTimeInterval(-6)
    await s.refresh(due: true, loopbackOnly: true)
    #expect(s.data.history.count == 4)
    #expect(s.current(a).first { $0.metric == "Output tokens" }?.used == 7)
  }
  @Test func resetCatchUp() throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let a = Account(product: "MiniMax", name: "Pool", automatic: true)
    let now = Date.now
    let row = Reading(
      account: a.id, time: now, source: "MiniMax API", used: 97, limit: 100,
      reset: now.addingTimeInterval(250))
    try s.commit(Archive(accounts: [a], history: [row]), append: [row])
    s.next[a.id] = now.addingTimeInterval(900)
    s.lastSuccess[a.id] = now
    #expect(!s.dueForCheck(a, at: now.addingTimeInterval(255)))
    if !ProcessInfo.processInfo.isLowPowerModeEnabled {
      #expect(s.dueForCheck(a, at: now.addingTimeInterval(301)))
    }
    s.errors[a.id] = "Retry"
    #expect(!s.dueForCheck(a, at: now.addingTimeInterval(301)))
    s.errors[a.id] = nil
    s.lastSuccess[a.id] = now.addingTimeInterval(302)
    #expect(!s.dueForCheck(a, at: now.addingTimeInterval(650)))
  }
}
