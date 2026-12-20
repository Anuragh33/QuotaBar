import Foundation
import Testing

@testable import QuotaBar

struct LoginTests {
  @Test func incompleteIdentityIsNotALogin() throws {
    for email in [
      " ", "missing", "@example.org", "a@example.org,b@example.org", "a@b c@d", "a@b\u{0}",
    ] {
      #expect(LoginDiscovery.address(email) == nil)
      let data = try JSONSerialization.data(withJSONObject: [
        "loggedIn": true, "authMethod": "claude.ai", "email": email,
      ])
      let profile = try LoginDiscovery.claude(.init(data: data, status: 0), folder: "/tmp")
      #expect(profile.state == .unknown)
      #expect(!profile.canConnect)
    }
    #expect(LoginDiscovery.address(" a+test@example.org\n") == "a+test@example.org")
  }
  @Test func ambiguousLogin() {
    for message in [
      "Signed in as a@example.org\nSigned in as b@example.org",
      "Previously signed in as a@example.org", "Signed in as a@@example.org",
    ] {
      #expect(LoginDiscovery.agy(.init(data: Data(message.utf8), status: 0)).state == .unknown)
    }
  }
  @Test func fractionalUsage() throws {
    let report = try JSONDecoder().decode(
      CodexReport.self, from: Data(#"{"rateLimits":{"primary":{"usedPercent":99.75}}}"#.utf8))
    let reading = try #require(report.rows(UUID(), date: .now).first)
    #expect(reading.remaining == Decimal(0.25))
  }
  @Test func mailboxReplay() {
    let head = Reading(account: UUID())
    var event = head
    event.id = UUID()
    #expect(!event.isReplay(of: head, screenshot: false))
    #expect(event.isReplay(of: head, screenshot: true))
    event.time.addTimeInterval(-60)
    #expect(event.isReplay(of: head, screenshot: false))
    event.model = "another"
    #expect(!event.isReplay(of: head, screenshot: false))
  }
  @Test func statuses() throws {
    let signedOut = try LoginDiscovery.claude(
      .init(data: Data(#"{"loggedIn":false,"authMethod":"none"}"#.utf8), status: 1), folder: "/tmp")
    #expect(signedOut.state == .signedOut)
    let api = try LoginDiscovery.claude(
      .init(data: Data(#"{"loggedIn":true,"authMethod":"api_key"}"#.utf8), status: 0),
      folder: "/tmp")
    #expect(!api.canConnect)
    let claude = try LoginDiscovery.claude(
      .init(
        data: Data(
          #"{"loggedIn":true,"authMethod":"claude.ai","email":"test@example.com","orgId":"first","subscriptionType":"pro"}"#
            .utf8), status: 0), folder: "/tmp")
    let profile = claude.draft()
    try LoginDiscovery.verify(profile, against: claude)
    var changed = claude
    changed.organization = "other"
    #expect(throws: Failure.self) { try LoginDiscovery.verify(profile, against: changed) }
    let agy = LoginDiscovery.agy(
      .init(data: Data("Signed in as test@example.com (Google OAuth).".utf8), status: 0))
    #expect(agy.email == "test@example.com")
    var another = agy
    another.email = "second@example.com"
    #expect(throws: Failure.self) { try LoginDiscovery.verify(agy.draft(), against: another) }
    #expect(!LoginDiscovery.agy(.init(data: Data(), status: 1)).canConnect)
    #expect(LoginCandidate(tool: .gemini, directory: "", state: .unknown).state != .connected)
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_LIVE_LOGINS"] == "1"))
  @MainActor func installedSessions() async throws {
    for tool in LoginTool.allCases {
      let profile = await LoginDiscovery().probe(tool)
      print(tool.rawValue, profile.state, "identity available", !profile.email.isEmpty)
      if (tool == .codex || tool == .agy) && profile.state == .connected {
        let a = profile.draft()
        let readings = try await ProviderRegistry().refresh(a, vault: MemoryVault(), client: HTTP())
        print(
          tool.rawValue, readings.count, "readings", readings.filter { $0.percent != nil }.count,
          "quotas", readings.filter { $0.reset != nil }.count, "reset times")
        #expect(!readings.isEmpty)
        #expect(readings.allSatisfy { $0.account == a.id })
        let store = Store(vault: MemoryVault(), memory: true)
        store.data.accounts = [a]
        store.data.history = readings
        #expect(store.current(a).count == readings.count)
        if tool == .codex {
          let linked = store.sharedDraft(a)
          store.data.accounts.append(linked)
          let windows = store.current(linked)
          print("ChatGPT shared view eligible windows", windows.count)
          #expect(windows.allSatisfy { $0.account == a.id && $0.percent != nil })
          #expect(windows.count == readings.filter { linked.shares($0) }.count)
        }
      }
    }
  }
}

extension LoginTests {
  @Test func geminiSettingsRoundTrip() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("settings.json")
    let original = Data(
      #"{"ui":{"theme":"test"},"hooks":{"BeforeAgent":[],"AfterModel":[{"hooks":[{"type":"command","command":"other","timeout":1000}]}]}}"#
        .utf8)
    try original.write(to: file)
    let item = LoginCandidate(tool: .gemini, directory: folder.path, state: .unknown)
    let a = item.draft()
    try StatusSetup.update(file, account: a, install: true)
    let installed = try Data(contentsOf: file)
    #expect(String(decoding: installed, as: UTF8.self).contains("--gemini-after-model"))
    try StatusSetup.update(file, account: a, install: true)
    #expect(throws: Failure.self) {
      try StatusSetup.update(file, account: item.draft(), install: true)
    }
    #expect(try Data(contentsOf: file) == installed)
    #expect(throws: Failure.self) { try item.draft().validateSource(in: [a]) }
    try StatusSetup.update(file, account: a, install: false)
    let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary
    #expect(restored == (try JSONSerialization.jsonObject(with: original) as? NSDictionary))
  }
  @MainActor @Test func independentProfiles() throws {
    let monitor = LoginMonitor()
    let first = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "first@example.org")
    var second = first
    second.email = "second@example.org"
    let a = first.draft()
    try second.draft().validateSource(in: [a])
    #expect(monitor.existing(second, in: [a]) == nil)
    #expect(monitor.existing(first, in: [a])?.id == a.id)
    #expect(throws: Failure.self) { try first.draft().validateSource(in: [a]) }
    var legacy = a
    legacy.boundEmail = nil
    #expect(throws: Failure.self) { try LoginDiscovery.verify(legacy, against: second) }
    #expect(!LoginDiscovery.agy(.init(data: Data("Unknown status".utf8), status: 0)).canConnect)
  }
}
