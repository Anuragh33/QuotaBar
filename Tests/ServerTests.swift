import AppKit
import Foundation
import Testing

@testable import QuotaBar

struct ServerTests {
  struct Reply: Transport {
    let url: String, payload: String, credential: String?
    func get(_ target: URL, key: String?) async throws -> Data {
      #expect(target.absoluteString == url)
      #expect(credential == key)
      return Data(payload.utf8)
    }
  }
  @Test func credits() async throws {
    let team = UUID().uuidString.lowercased()
    let a = Account(product: "Grok / xAI", name: "Team", identity: team, automatic: true)
    let v = MemoryVault()
    try v.set("test", a.id)
    let url = "https://management-api.x.ai/v1/billing/teams/\(team)/prepaid/balance"
    let client = Reply(
      url: url, payload: #"{"changes":[{"teamId":"\#(team)"}],"total":{"val":"-1234"}}"#,
      credential: "test")
    let rows = try await ProviderRegistry().refresh(a, vault: v, client: client)
    #expect(rows.first?.balance == Decimal(string: "12.34"))
    for payload in [
      #"{"changes":[{"teamId":"other"}],"total":{"val":"-100"}}"#, #"{"total":{"val":"1.23"}}"#,
    ] {
      await #expect(throws: Failure.self) {
        try await TeamCredits().fetch(
          a, key: "test", using: Reply(url: url, payload: payload, credential: "test"))
      }
    }
  }
  @Test func status() async throws {
    let a = Account(product: "Mistral AI", name: "Admin", automatic: true)
    let v = MemoryVault()
    try v.set("test", a.id)
    for reached in [true, false] {
      let client = Reply(
        url: "https://api.mistral.ai/v1/admin/spend-limit",
        payload: #"{"limits":{"completion":{"monthly_limit_reached":\#(reached)}}}"#,
        credential: "test")
      let rows = try await ProviderRegistry().refresh(a, vault: v, client: client)
      #expect(rows.first?.summary == (reached ? "Reached" : "Not reached"))
      #expect(rows.first?.percent == nil)
    }
  }
  @Test func servers() async throws {
    let a = Account(
      product: "OpenAI compatible", name: "Local", endpoint: "http://127.0.0.1:8000",
      automatic: true)
    let raw = """
      # HELP test
      vllm:prompt_tokens_total{engine="0",model_name="a b"} 1.5e2
      vllm:prompt_tokens_total{engine="1"} 2
      vllm:generation_tokens_total{engine="0"} 8.0
      llamacpp:prompt_tokens_total 30
      llamacpp:tokens_predicted_total 22
      """
    let url = a.endpoint + "/metrics"
    let rows = try await ProviderRegistry().refresh(
      a, vault: MemoryVault(), client: Reply(url: url, payload: raw, credential: nil))
    #expect(rows.compactMap(\.used) == [30, 22, 152, 8])
    for input in [
      "https://unknown.example:8000", "http://localhost:8000/v1", "http://user@127.0.0.1:9000",
    ] {
      #expect(throws: Failure.self) { try LocalTokens.origin(input) }
    }
    for text in ["", raw + "\n" + raw, raw.replacingOccurrences(of: "8.0", with: "NaN")] {
      await #expect(throws: Failure.self) {
        try await LocalTokens().fetch(
          a, key: nil, using: Reply(url: url, payload: text, credential: nil))
      }
    }
  }
}

extension ServerTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_LLAMA"] != nil))
  @MainActor func liveLlama() async throws {
    let endpoint = try #require(ProcessInfo.processInfo.environment["QB_LLAMA"])
    let a = Account(
      product: "OpenAI compatible", name: "Test server", endpoint: endpoint, automatic: true)
    let rows = try await ProviderRegistry().refresh(a, vault: MemoryVault(), client: HTTP())
    #expect(rows.count == 2)
    #expect(rows.allSatisfy { ($0.used ?? 0) > 0 && $0.window == "llama.cpp process" })
    print("Local counters", rows.map { $0.summary })
    guard ProcessInfo.processInfo.environment["QB_LLAMA_RECHECK"] == "1" else { return }
    let server = try LocalTokens.origin(endpoint)
    let store = Store(vault: MemoryVault(), client: HTTP(), memory: true)
    try store.commit(Archive(accounts: [a]))
    await store.refresh(due: true)
    func output() -> Decimal? { store.current(a).first { $0.metric == "Output tokens" }?.used }
    let first = try #require(output())
    store.setRapidLocal(true)
    store.setAccountLive(a, true)
    defer {
      store.setAccountLive(a, false)
      store.setRapidLocal(false)
    }
    var request = URLRequest(url: server.appending(path: "completion"), timeoutInterval: 30)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(#"{"prompt":"On the next day","n_predict":6,"temperature":0}"#.utf8)
    _ = try await HTTP().send(request)
    for _ in 0..<60 {
      if output() != first { break }
      try await Task.sleep(for: .milliseconds(250))
    }
    let latest = try #require(output())
    #expect(latest > first)
    print("Automatic output update", first, latest)
  }
}

private actor SoakTransport: Transport {
  var count = 0
  func get(_ target: URL, key: String?) async throws -> Data {
    count += 1
    return Data("llamacpp:tokens_predicted_total \(count)\nllamacpp:prompt_tokens_total 8\n".utf8)
  }
}
extension ServerTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_SOAK_SECONDS"] != nil))
  @MainActor func backgroundSoak() async throws {
    let duration = max(30, Int(ProcessInfo.processInfo.environment["QB_SOAK_SECONDS"] ?? "") ?? 120)
    let client = SoakTransport()
    let store = Store(vault: MemoryVault(), client: client, memory: true, paginate: true)
    let a = Account(
      product: "OpenAI compatible", name: "Local fixture", endpoint: "http://127.0.0.1:8000",
      automatic: true)
    try store.commit(Archive(accounts: [a]))
    store.setRapidLocal(true)
    store.setAccountLive(a, true)
    defer {
      store.setAccountLive(a, false)
      store.setRapidLocal(false)
    }
    var previous = 0
    for _ in 0..<(duration / 15) {
      try await Task.sleep(for: .seconds(15))
      let count = await client.count
      #expect(count > previous)
      #expect(store.data.history.count == 2)
      #expect(store.errors[a.id] == nil)
      previous = count
    }
    store.setAccountLive(a, false)
    await store.jobs[a.id]?.value
    let stopped = await client.count
    try await Task.sleep(for: .seconds(6))
    #expect(await client.count == stopped)
    #expect(store.active.isEmpty && store.rapidWorker == nil && store.liveWorker == nil)
    print("SOAK checks", stopped, "seconds", duration / 15 * 15)
  }
}

extension ServerTests {
  @Test @MainActor func repeatedMonitoringCycles() async throws {
    let client = SoakTransport()
    let store = Store(vault: MemoryVault(), client: client, memory: true, paginate: true)
    let accounts = (0..<8).map { index in
      Account(
        product: "OpenAI compatible", name: "Fixture \(index)",
        endpoint: "http://127.0.0.1:\(8000 + index)", automatic: true)
    }
    try store.commit(Archive(accounts: accounts))
    let rounds = max(4, Int(ProcessInfo.processInfo.environment["QB_MONITOR_ROUNDS"] ?? "") ?? 4)
    store.setRapidLocal(true)
    defer {
      store.clearLiveAccounts()
      store.setRapidLocal(false)
    }
    for index in 0..<rounds {
      let selected = accounts[index % accounts.count]
      store.setAccountLive(selected, true)
      store.clearLiveAccounts()
      await store.refresh()
      #expect(store.jobs.isEmpty && store.active.isEmpty)
      #expect(store.rapidWorker == nil && store.liveWorker == nil)
      #expect(store.errors.isEmpty)
      #expect(store.data.history.count == 2 * accounts.count)
      for a in accounts { #expect(store.current(a).count == 2) }
    }
    #expect(await client.count == accounts.count * rounds)
    print("Completed", rounds, "monitoring cycles with", await client.count, "checks")
  }
}

private actor IntermittentTransport: Transport {
  var count = 0
  func get(_ target: URL, key: String?) async throws -> Data {
    count += 1
    switch count % 4 {
    case 2: throw Failure("Temporary outage", 120)
    case 3: return Data("incomplete".utf8)
    default:
      return Data("llamacpp:tokens_predicted_total \(count)\nllamacpp:prompt_tokens_total 8\n".utf8)
    }
  }
}

extension ServerTests {
  @Test @MainActor func repeatedOutageRecovery() async throws {
    let transport = IntermittentTransport()
    let store = Store(vault: MemoryVault(), client: transport, memory: true, paginate: true)
    let a = Account(
      product: "OpenAI compatible", name: "Fixture", endpoint: "http://127.0.0.1:8000",
      automatic: true)
    try store.commit(Archive(accounts: [a]))
    let rounds = max(3, Int(ProcessInfo.processInfo.environment["QB_OUTAGE_ROUNDS"] ?? "") ?? 3)
    for round in 0..<rounds {
      await store.refresh(a.id)
      let before = store.current(a).map(\.id)
      let success = store.lastSuccess[a.id]
      #expect(before.count == 2 && success != nil)
      await store.refresh(a.id)
      #expect(store.errors[a.id] != nil && store.failures[a.id] == 1)
      let deadline = try #require(store.blocked[a.id])
      #expect(deadline > Date.now && !store.dueForCheck(a))
      let persisted = try #require(try store.db?.states().first)
      #expect(persisted.blocked != nil && persisted.failures == 1)
      await store.refresh(a.id)
      #expect(await transport.count == round * 4 + 2)
      store.blocked[a.id] = .distantPast
      await store.refresh(a.id)
      #expect(store.failures[a.id] == 2)
      #expect(store.lastSuccess[a.id] == success && store.current(a).map(\.id) == before)
      await store.refresh(a.id)
      #expect(store.errors[a.id] == nil && store.failures[a.id] == 0 && store.blocked[a.id] == nil)
      #expect(store.current(a).map(\.id) != before && store.data.history.count == 2)
      #expect(store.jobs.isEmpty && store.active.isEmpty)
    }
    print("Recovered from", rounds, "outages with", await transport.count, "requests")
  }
}

private actor SleepTransport: Transport {
  var count = 0
  func get(_ target: URL, key: String?) async throws -> Data {
    count += 1
    // Return a late reply even when the request was cancelled.
    try? await Task.sleep(for: .seconds(10))
    return Data("llamacpp:tokens_predicted_total 7\nllamacpp:prompt_tokens_total 8\n".utf8)
  }
}

extension ServerTests {
  @MainActor @Test func sleepCancelsQueuedAndRunningChecks() async throws {
    let transport = SleepTransport()
    let store = Store(vault: MemoryVault(), client: transport, memory: true)
    let profiles = (0..<9).map { i in
      Account(
        product: "OpenAI compatible", name: "Test \(i)", endpoint: "http://127.0.0.1:\(8000+i)",
        automatic: true)
    }
    try store.commit(Archive(accounts: profiles))
    let center = NotificationCenter()
    let monitor = SourceMonitor(store, center: center)
    let work = Task { await store.refresh() }
    for _ in 0..<100 {
      if await transport.count == 5 { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    center.post(name: NSWorkspace.willSleepNotification, object: nil)
    #expect(store.sleeping)
    await work.value
    for job in Array(store.jobs.values) { await job.value }
    await store.refresh()
    #expect(await transport.count == 5)
    #expect(store.active.isEmpty && store.jobs.isEmpty)
    #expect(store.errors.isEmpty && store.lastSuccess.isEmpty && store.data.history.isEmpty)
    center.post(name: NSWorkspace.didWakeNotification, object: nil)
    monitor.wake(delay: .milliseconds(10))
    center.post(name: NSWorkspace.willSleepNotification, object: nil)
    try await Task.sleep(for: .milliseconds(50))
    #expect(store.sleeping && store.jobs.isEmpty)
  }

  @MainActor @Test func repeatedSleepWake() async throws {
    let name = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: name))
    defer { prefs.removePersistentDomain(forName: name) }
    let transport = SoakTransport()
    let store = Store(
      vault: MemoryVault(), client: transport, memory: true, paginate: true, preferences: prefs)
    let monitor = SourceMonitor(store, center: NotificationCenter())
    let profiles = (0..<4).map { i in
      Account(
        product: "OpenAI compatible", name: "Test \(i)", endpoint: "http://127.0.0.1:\(8010+i)",
        interval: i == 1 ? 0 : 15, automatic: true)
    }
    try store.commit(Archive(accounts: profiles))
    store.blocked[profiles[2].id] = .distantFuture
    store.next[profiles[3].id] = .distantFuture
    prefs.set(false, forKey: "wake")
    monitor.sleep()
    store.liveUntil = .distantPast
    monitor.wake(delay: .zero)
    for _ in 0..<100 where store.sleeping { try await Task.sleep(for: .milliseconds(2)) }
    #expect(!store.sleeping && store.liveUntil == nil && store.active.isEmpty)
    prefs.set(true, forKey: "wake")
    let rounds = max(3, Int(ProcessInfo.processInfo.environment["QB_WAKE_ROUNDS"] ?? "") ?? 3)
    for i in 1...rounds {
      monitor.sleep()
      store.next[profiles[0].id] = .distantPast
      monitor.wake(delay: .seconds(2))
      monitor.wake(delay: .zero)
      for _ in 0..<200 where store.sleeping || !store.active.isEmpty {
        try await Task.sleep(for: .milliseconds(2))
      }
      #expect(!store.sleeping && store.jobs.isEmpty)
      #expect(await transport.count == i)
      #expect(store.data.history.count == 2 && store.errors.isEmpty)
    }
    #expect(Set(store.lastSuccess.keys) == [profiles[0].id])
    print("Verified sleep/wake rounds", rounds)
  }

  @MainActor @Test func sleepInterruptsSignIn() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let login = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "one@example.org")
    var account = login.draft()
    account.interval = 0
    try store.commit(Archive(accounts: [account]))
    let monitor = SourceMonitor(store, center: NotificationCenter())
    store.setup.privateAuthenticate = { _ in try? await Task.sleep(for: .seconds(10)) }
    store.setup.verifyLogin = { _ in
      Issue.record("Late callback accepted")
      return login
    }
    store.setup.reconnect(account, store: store)
    await Task.yield()
    monitor.sleep()
    #expect(store.setup.waiting == nil && store.logins.signingIn == nil)
    #expect(store.setup.note.contains("sleep") && store.inactiveLogins == [account.id])
    monitor.wake(delay: .zero)
    for _ in 0..<100 where store.sleeping { try await Task.sleep(for: .milliseconds(2)) }
    store.setup.privateAuthenticate = { _ in }
    store.setup.verifyLogin = { _ in login }
    store.setup.reconnect(account, store: store)
    for _ in 0..<100 where store.setup.waiting != nil {
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(store.inactiveLogins.isEmpty && store.data.history.isEmpty)
  }
}
