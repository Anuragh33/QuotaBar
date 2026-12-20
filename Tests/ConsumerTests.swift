import AppKit
import Foundation
import Testing

@testable import QuotaBar

private actor ReportingTransport: Transport {
  var calls = [URLRequest]()
  var repeating = false
  func repeatCursor() { repeating = true }
  func send(_ request: URLRequest) async throws -> Data {
    calls.append(request)
    switch request.url?.host {
    case "oauth2.googleapis.com": return Data(#"{"access_token":"temporary"}"#.utf8)
    case "api.anthropic.com":
      return Data(
        #"{"data":[{"user":{"id":"user_person"},"chat_metrics":{"message_count":38},"chat_cowork_unified_metrics":{"chat":{"message_count":12}}}]}"#
          .utf8)
    default: throw Failure("Unexpected host")
    }
  }
  func get(_ url: URL, key: String?) async throws -> Data {
    guard url.host == "admin.googleapis.com", key == "temporary" else {
      throw Failure("Unexpected destination")
    }
    calls.append(URLRequest(url: url))
    if !repeating && url.query?.contains("pageToken=") == true {
      return Data(
        #"{"items":[{"events":[{"name":"feature_utilization","parameters":[{"name":"app_name","value":"gemini_app"}]}]}]}"#
          .utf8)
    }
    return Data(
      #"{"items":[{"events":[{"name":"feature_utilization","parameters":[{"name":"app_name","value":"gmail"}]},{"name":"feature_utilization","parameters":[{"name":"app_name","value":"gemini_app"},{"name":"event_category","value":"active_conversations"}]}]}],"nextPageToken":"next"}"#
        .utf8)
  }
}
struct ConsumerTests {
  @Test func consentAndCallback() throws {
    let login = GoogleLogin()
    let url = try login.authorizationURL(clientID: "fixture", redirect: "http://127.0.0.1:45000/")
    #expect(url.host == "accounts.google.com")
    let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(items.first { $0.name == "code_challenge" }?.value == login.challenge)
    #expect(items.first { $0.name == "scope" }?.value == GoogleGrant.scope)
    #expect(
      items.first { $0.name == "prompt" }?.value?.split(separator: " ").contains("select_account")
        == true)
    #expect(!url.absoluteString.contains(login.verifier))
    let valid = "GET /?code=abc&state=" + login.state + " HTTP/1.1\r\nHost: 127.0.0.1:45000\r\n\r\n"
    #expect(login.callback(valid, port: 45000) == "abc")
    let denial = valid.replacingOccurrences(of: "code=abc", with: "error=access_denied")
    #expect(login.outcome(denial, port: 45000) != nil)
    #expect(
      login.outcome(denial.replacingOccurrences(of: login.state, with: "wrong"), port: 45000) == nil
    )
    for invalid in [
      valid.replacingOccurrences(of: "Host:", with: "Host: wrong\r\nHost:"),
      valid.replacingOccurrences(of: "code=abc", with: "error=denied&code=abc"),
      valid.replacingOccurrences(of: login.state, with: "bad"),
      valid.replacingOccurrences(of: "abc", with: "abc&code=two"),
      valid.replacingOccurrences(of: "127.0.0.1", with: "example.org"),
      valid.replacingOccurrences(of: "/?", with: "/other?"),
    ] {
      #expect(login.callback(invalid, port: 45000) == nil)
    }
  }
  @Test @MainActor func realLoopback() async throws {
    let login = GoogleLogin()
    let (code, redirect) = try await login.receive(clientID: "test", timeout: 6) { url in
      guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
        let destination = items.first(where: { $0.name == "redirect_uri" })?.value,
        destination.hasPrefix("http://127.0.0.1:"),
        let callback = URL(string: destination + "?code=example&state=" + login.state)
      else { return false }
      Task { _ = try? await URLSession(configuration: .ephemeral).data(from: callback) }
      return true
    }
    #expect(code == "example")
    #expect(redirect.hasPrefix("http://127.0.0.1:"))
  }
  @Test func workspace() async throws {
    let client = ReportingTransport()
    let a = Account(
      product: "Gemini", name: "Managed", email: "test@example.org", automatic: true,
      sourceMode: .workspace)
    let vault = MemoryVault()
    let grant = GoogleGrant(
      client: .init(client_id: "sample", client_secret: "private"), refresh: "refresh-token")
    let key = String(decoding: try JSONEncoder().encode(grant), as: UTF8.self)
    try vault.set(key, a.id)
    let rows = try await ProviderRegistry().refresh(a, vault: vault, client: client)
    #expect(rows.map(\.used) == [2, 1])
    #expect(rows.allSatisfy { $0.percent == nil && $0.reset == nil })
    let calls = await client.calls
    #expect(calls.count == 3)
    #expect(calls[0].httpMethod == "POST")
    #expect(calls[1].url?.path.contains("/users/test@example.org/") == true)
    #expect(!calls.contains { $0.url?.absoluteString.contains("refresh-token") == true })
    #expect(
      !String(
        decoding: try JSONEncoder().encode(Archive(accounts: [a], history: rows)), as: UTF8.self
      ).contains("refresh-token"))
    await client.repeatCursor()
    await #expect(throws: Failure.self) {
      try await ProviderRegistry().refresh(a, vault: vault, client: client)
    }
  }
  @Test func enterprise() async throws {
    let client = ReportingTransport()
    var a = Account(
      product: "Claude", name: "Team", identity: "user_person", automatic: true,
      sourceMode: .enterprise)
    let service = ClaudeEnterprise(now: Date(timeIntervalSince1970: 1_798_761_600))
    let rows = try await service.fetch(a, key: "sample", using: client)
    #expect(rows.first?.reportDate == "2026-12-31")
    #expect(rows.map(\.used) == [38, 12])
    #expect(rows.first?.percent == nil)
    let request = try #require(await client.calls.first)
    #expect(request.value(forHTTPHeaderField: "x-api-key") == "sample")
    #expect(request.url?.query?.contains("user_person") == true)
    a.identity = "user_another"
    await #expect(throws: Failure.self) { try await service.fetch(a, key: "sample", using: client) }
  }
  @Test func claudeHook() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "settings.json")
    let account = Account(product: "Claude", name: "Claude", automatic: true, sourceMode: .status)
    try Data(#"{"theme":"dark"}"#.utf8).write(to: file)
    try StatusSetup.update(file, account: account, install: true)
    let before = try Data(contentsOf: file)
    #expect(String(decoding: before, as: UTF8.self).contains(account.id.uuidString))
    var other = account
    other.id = UUID()
    #expect(throws: Failure.self) { try StatusSetup.update(file, account: other, install: true) }
    #expect(try Data(contentsOf: file) == before)
    try StatusSetup.update(file, account: account, install: false)
    let remaining = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    #expect(remaining == ["theme": "dark"])
    try Capture.configure(account)
    let mailbox = Capture.file(account.id)
    defer { try? FileManager.default.removeItem(at: mailbox) }
    let rows = try Capture.parse(
      Data(
        #"{"rate_limits":{"five_hour":{"used_percentage":45},"spend_limit":{"used_percentage":9}},"context_window":{"total_output_tokens":50}}"#
          .utf8), id: account.id, gemini: false, time: .now)
    try JSONEncoder().encode(rows).write(to: mailbox)
    let result = try await ProviderRegistry().refresh(
      account, vault: MemoryVault(), client: ReportingTransport())
    #expect(result.count == 1)
    #expect(result.first?.percent == 55)
  }
  @Test func sharedSources() throws {
    let a = Account(
      product: "ChatGPT", name: "Chat", email: "person@example.com",
      endpoint: NSTemporaryDirectory(), automatic: true, sourceMode: .codex)
    let b = Account(
      product: "Codex", name: "CLI", email: a.email, endpoint: a.endpoint, automatic: true)
    #expect(throws: Failure.self) { try b.validateSource(in: [a]) }
    #expect(!a.screenshot && !a.keyRequired)
    #expect(a.allowsShared(Reading(account: a.id, source: "Codex CLI", metric: "codex %")))
    #expect(!a.allowsShared(Reading(account: a.id, source: "Codex CLI", metric: "review %")))
    var bad = a
    bad.sourceMode = .workspace
    #expect(throws: Failure.self) { try bad.validateSource(in: []) }
  }
}

extension ConsumerTests {
  @Test @MainActor func deniedLoopback() async throws {
    let login = GoogleLogin()
    do {
      _ = try await login.receive(clientID: "fixture", timeout: 5) { url in
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
          let destination = items.first(where: { $0.name == "redirect_uri" })?.value,
          let callback = URL(string: destination + "?error=access_denied&state=" + login.state)
        else { return false }
        Task { _ = try? await URLSession.shared.data(from: callback) }
        return true
      }
      Issue.record("Unexpected OAuth success")
    } catch let failure as Failure {
      #expect(failure.message.contains("declined"))
    }
  }
}

extension ConsumerTests {
  @Test @MainActor func workspaceSleepInterruptsCallback() async throws {
    let center = NotificationCenter()
    do {
      _ = try await GoogleLogin().receive(clientID: "fixture", timeout: 3, center: center) { _ in
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        return true
      }
      Issue.record("Accepted an interrupted Google sign-in")
    } catch let failure as Failure {
      #expect(failure.message.contains("Sleep interrupted"))
    }
  }
}
