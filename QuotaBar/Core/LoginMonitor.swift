import Foundation
import Observation

@MainActor @Observable final class LoginMonitor {
  private(set) var candidates = [LoginCandidate]()
  private(set) var checking = Set<String>()
  @ObservationIgnored private var tasks = [String: Task<Void, Never>]()
  private(set) var openCodeInstalled = false
  private(set) var localModelCount: Int?
  @ObservationIgnored private var localTask: Task<Void, Never>?
  @ObservationIgnored var localClient: any Transport = HTTP()
  func checkLocal(_ accounts: [Account]) {
    guard localTask == nil else { return }
    guard !Ollama.hasDefault(accounts) else {
      localModelCount = nil
      return
    }
    localTask = Task { [weak self, localClient] in
      let count = try? await Ollama.localCount(using: localClient)
      guard !Task.isCancelled else { return }
      self?.localModelCount = count
      self?.localTask = nil
    }
  }
  func stop() {
    lastScan = .distantPast
    openCodeInstalled = false
    localTask?.cancel()
    localTask = nil
    localModelCount = nil
    for task in tasks.values { task.cancel() }
    tasks.removeAll()
    checking.removeAll()
    candidates.removeAll()
  }
  @ObservationIgnored var onObservation: ((LoginCandidate, LoginCandidate) -> Void)?
  private var lastScan = Date.distantPast
  func scanIfDue(_ accounts: [Account], interval: TimeInterval = 120) {
    if Date().timeIntervalSince(lastScan) > interval { scan(accounts) }
  }
  func scan(_ accounts: [Account]) {
    lastScan = Date()
    openCodeInstalled = CLI.locate("opencode") != nil
    checkLocal(accounts)
    for tool in LoginTool.allCases { check(tool) }
    for account in accounts where account.enabled {
      if let tool = account.loginTool, tool != .agy { check(tool, folder: account.loginDirectory) }
    }
    for item in candidates { check(item.tool, folder: item.directory) }
  }
  @ObservationIgnored var signingIn: String?
  private var running = 0
  func check(_ tool: LoginTool, folder: String? = nil) {
    let dir = LoginDiscovery.canonical(folder ?? tool.home)
    let item = LoginCandidate(tool: tool, directory: dir, state: .unknown)
    let id = item.id
    guard signingIn != id, checking.insert(id).inserted else { return }
    if !candidates.contains(where: { $0.id == id }) { candidates.append(item) }
    tasks[id] = Task { [weak self] in
      guard let self else { return }
      while running >= 4 {
        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
      }
      guard !Task.isCancelled else { return }
      running += 1
      defer { running -= 1 }
      let result = await LoginDiscovery().probe(tool, folder: dir)
      guard !Task.isCancelled else { return }
      if let i = candidates.firstIndex(where: { $0.id == id }) {
        let prior = candidates[i]
        candidates[i] = result
        onObservation?(prior, result)
      }
      checking.remove(id)
      tasks[id] = nil
    }
  }
  func invalidate(_ result: LoginCandidate) {
    tasks.removeValue(forKey: result.id)?.cancel()
    checking.remove(result.id)
    candidates.removeAll { $0.id == result.id }
  }
  func accept(_ result: LoginCandidate) {
    tasks.removeValue(forKey: result.id)?.cancel()
    checking.remove(result.id)
    if let i = candidates.firstIndex(where: { $0.id == result.id }) {
      candidates[i] = result
    } else {
      candidates.append(result)
    }
  }
  func existing(_ item: LoginCandidate, in accounts: [Account]) -> Account? {
    accounts.first { a in
      guard a.loginTool == item.tool, a.loginDirectory == item.directory else { return false }
      if item.tool == .agy, let bound = a.boundEmail, !item.email.isEmpty {
        return bound.caseInsensitiveCompare(item.email) == .orderedSame
      }
      return true
    }
  }
  // A fresh configuration directory can still authenticate the browser's current user.
  func connectedAccount(_ item: LoginCandidate, in accounts: [Account]) -> Account? {
    if let same = existing(item, in: accounts) { return same }
    let email = item.email.trimmingCharacters(in: .whitespacesAndNewlines)
    guard item.state == .connected, !email.isEmpty, item.tool != .gemini else { return nil }
    return accounts.first { account in
      guard account.loginTool == item.tool,
        (account.boundEmail ?? account.email).trimmingCharacters(in: .whitespacesAndNewlines)
          .caseInsensitiveCompare(email) == .orderedSame
      else { return false }
      if item.tool == .claude, let org = account.boundOrganization, !org.isEmpty,
        let selected = item.organization, !selected.isEmpty
      {
        return org == selected
      }
      return true
    }
  }
  func available(_ accounts: [Account]) -> [LoginCandidate] {
    candidates.filter { item in
      item.state == .connected && !checking.contains(item.id)
        && connectedAccount(item, in: accounts) == nil
    }
  }
}
extension Store {
  func checkLogins() {
    guard !sleeping, !demo else { return }
    logins.scan(data.accounts)
  }
  func track(_ profiles: [LoginCandidate]) {
    var failures = [String]()
    var added = [UUID]()
    for item in profiles
    where item.state == .connected && logins.connectedAccount(item, in: data.accounts) == nil {
      let a = item.draft()
      guard !a.isHook, !a.email.isEmpty else { continue }
      do {
        try save(a, key: "")
        added.append(a.id)
      } catch {
        failures.append(item.tool.label + " · " + error.localizedDescription)
      }
    }
    if !added.isEmpty { recentConnections = added }
    if !failures.isEmpty { message = failures.joined(separator: "\n") }
  }
  func sharedDraft(_ owner: Account) -> Account {
    let name = owner.product == "Codex" ? "ChatGPT" : "Claude"
    return Account(
      product: name, name: name + " · " + owner.name, email: owner.email, group: owner.group,
      color: owner.color, tier: owner.tier, automatic: true, plan: owner.plan,
      sharedAccount: owner.id)
  }
}

extension Store {
  func checkRecoverableLogins() {
    guard !sleeping, online, !demo else { return }
    for a in data.accounts where a.enabled && (a.interval > 0 || inactiveLogins.contains(a.id)) {
      guard let tool = a.loginTool, tool != .gemini,
        tool == .agy || inactiveLogins.contains(a.id) || connection(a) == .problem,
        setup.waiting != tool.rawValue + "|" + a.loginDirectory,
        !active.contains(a.id), (blocked[a.id] ?? .distantPast) <= .now
      else { continue }
      logins.check(tool, folder: a.loginDirectory)
    }
  }

  @discardableResult
  func observeLogin(_ item: LoginCandidate, previous: LoginCandidate? = nil) -> Account? {
    guard item.tool != .gemini, item.state != .unknown else { return nil }
    var refresh: Account?
    for a in data.accounts
    where a.loginTool == item.tool && a.loginDirectory == item.directory && a.enabled {
      guard (try? LoginDiscovery.verify(a, against: item)) != nil else {
        markInactive(a)
        jobs[a.id]?.cancel()
        continue
      }
      let returned = inactiveLogins.contains(a.id)
      markVerified(a)
      let changed =
        previous.map {
          $0.state != .connected || $0.email.caseInsensitiveCompare(item.email) != .orderedSame
            || $0.organization != item.organization
        } ?? false
      guard a.interval > 0, returned || changed && connection(a) == .problem else { continue }
      guard (blocked[a.id] ?? .distantPast) <= .now else { continue }
      next[a.id] = .now
      refresh = a
    }
    return refresh
  }
}
