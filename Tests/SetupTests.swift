import Foundation
import Testing

@testable import QuotaBar

struct SetupTests {
  @Test func installers() {
    for (tool, name) in [
      (LoginTool.claude, "claude-code"), (.codex, "codex"), (.agy, "antigravity-cli"),
    ] {
      let cli = CLIInstaller.command(tool)
      #expect(cli.program == "brew")
      #expect(cli.arguments == ["install", "--cask", name])
    }
    let npm = CLIInstaller.command(.gemini)
    #expect(npm.program == "npm")
    #expect(npm.arguments.contains("--ignore-scripts"))
    #expect(npm.arguments.contains(CLIInstaller.prefix.path))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_TEST_INSTALL"] == "1"))
  func isolatedInstall() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "Gemini Test " + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    var installer = CLIInstaller.command(.gemini, prefix: folder)
    installer.environment = ["HOME": folder.path]
    let result = try await installer.output()
    try #require(result.status == 0)
    let gemini = CLI(
      program: "gemini", arguments: ["--version"],
      environment: ["HOME": folder.path, "GEMINI_CLI_HOME": folder.path],
      executable: folder.appending(path: "bin/gemini"))
    let version = try await gemini.output()
    #expect(version.status == 0)
    #expect(!version.data.isEmpty)
    print("Isolated Gemini CLI", String(decoding: version.data, as: UTF8.self).prefix(24))
  }

  @Test func explicitTerminalLaunch() async throws {
    for tool in LoginTool.allCases where tool != .agy {
      let folder = FileManager.default.temporaryDirectory.appending(
        path: "Test Q' $(false) " + UUID().uuidString)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      defer { try? FileManager.default.removeItem(at: folder) }
      let path = tool == .gemini ? folder.appending(path: ".gemini").path : folder.path
      let item = LoginCandidate(tool: tool, directory: path, state: .signedOut)
      let command = folder.appending(path: "test.command")
      let mock = folder.appending(path: "fake CLI")
      let text = """
        #!/bin/sh
        printf '%s|%s|%s|%s|%s' "$*" "$CODEX_HOME" "$CLAUDE_CONFIG_DIR" "$GEMINI_CLI_HOME" "$FAKE_SECRET"
        """
      try Data(text.utf8).write(to: mock)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mock.path)
      try Data(CLIHandoff.script(item, binary: mock).utf8).write(to: command)
      let result = try await CLI(
        program: "zsh", arguments: ["-f", command.path], environment: ["FAKE_SECRET": "hidden"]
      ).output()
      let responses: [LoginTool: String] = [
        .claude: "||" + folder.path + "||", .codex: "|" + folder.path + "|||",
        .gemini: "|||" + folder.path + "|",
      ]
      #expect(String(decoding: result.data, as: UTF8.self) == responses[tool])
      #expect(!FileManager.default.fileExists(atPath: command.path))
    }
  }
}

extension SetupTests {
  @MainActor @Test func concurrentSignals() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let profiles = (0..<4).map { index in
      Account(
        product: "Gemini CLI", name: "Profile \(index)", interval: index == 3 ? 0 : 1,
        automatic: true)
    }
    for a in profiles { try Capture.configure(a) }
    defer { for a in profiles { try? FileManager.default.removeItem(at: Capture.file(a.id)) } }
    try store.commit(Archive(accounts: profiles))
    let signals = SourceMonitor(store)
    store.signals = signals
    signals.update()
    func write(_ index: Int, _ value: Int) throws {
      let id = profiles[index].id
      let payload = Data(
        "{\"llm_response\":{\"usageMetadata\":{\"totalTokenCount\":\(value)}}}".utf8)
      let rows = try Capture.parse(payload, id: id, gemini: true, time: .now)
      try JSONEncoder().encode(rows).write(to: Capture.file(id), options: .atomic)
    }
    try write(1, 41)
    try write(3, 98)
    for value in 1...15 {
      try write(0, value)
      try await Task.sleep(for: .milliseconds(100))
    }
    #expect(store.current(profiles[0]).first != nil)
    #expect(store.current(profiles[1]).first?.used == 41)
    for _ in 0..<40 {
      if store.current(profiles[0]).first?.used == 15 { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    #expect(store.current(profiles[0]).first?.used == 15)
    #expect(store.errors[profiles[2].id] == nil)
    #expect(store.current(profiles[3]).isEmpty)
    #expect(store.data.history.filter { $0.account == profiles[1].id }.count == 1)
  }
}

extension SetupTests {
  @MainActor @Test func signInCompletion() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let item = LoginCandidate(
      tool: .claude, directory: LoginDiscovery.canonical("/tmp/second"), state: .connected,
      email: "fake@example.org", organization: "a")
    await store.setup.connected(item, store: store)
    guard case .account(var a) = store.editor else {
      Issue.record("Missing setup sheet")
      return
    }
    #expect(a.boundEmail == item.email)
    #expect(a.boundOrganization == item.organization)
    #expect(store.data.accounts.isEmpty)
    store.editor = nil
    a.enabled = false
    store.data.accounts = [a]
    await store.setup.connected(item, store: store)
    #expect(store.setup.note.contains("paused"))
    var other = item
    other.organization = "b"
    await store.setup.connected(other, store: store)
    #expect(store.setup.note.contains("organization changed"))
    #expect(store.editor == nil)
    #expect(store.data.accounts == [a])
    #expect(store.active.isEmpty)
  }
}

extension SetupTests {
  @Test func quickLoginDrafts() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for (name, tool) in [
      ("ChatGPT", LoginTool.codex), ("Codex", .codex), ("Claude", .claude),
      ("Claude Code", .claude), ("Gemini", .gemini), ("Gemini CLI", .gemini),
    ] {
      var candidate = try LoginCandidate.separate(tool, root: root)
      let other = try LoginCandidate.separate(tool, root: root)
      #expect(candidate.directory != other.directory)
      let attrs = try FileManager.default.attributesOfItem(atPath: candidate.directory)
      #expect(attrs[.posixPermissions] as? Int == 0o700)
      if tool != .gemini {
        #expect(throws: Failure.self) { try candidate.trackingDraft(for: name) }
        candidate.email = "test@example.com"
        candidate.state = .connected
        candidate.plan = "Test"
      }
      let a = try candidate.trackingDraft(for: name)
      try a.validateSource(in: [])
      #expect(a.loginDirectory == candidate.directory)
      #expect(a.product == (tool == .gemini ? "Gemini CLI" : name))
      #expect(a.isHook == (tool != .codex))
      #expect(a.boundEmail == (tool == .gemini ? nil : candidate.email))
      #expect(!a.screenshot && a.enabled && a.automatic)
      let script = try CLIHandoff.script(
        candidate, binary: URL(fileURLWithPath: "/fake"))
      #expect(!script.contains("'login'"))
      #expect(
        script.contains(
          tool == .gemini
            ? "GEMINI_CLI_HOME=" : tool == .codex ? "CODEX_HOME=" : "CLAUDE_CONFIG_DIR="))
    }
  }
}

extension SetupTests {
  @MainActor @Test func backgroundBrowserSignIn() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    for tool in LoginTool.allCases {
      let item = LoginCandidate(
        tool: tool, directory: tool == .agy ? "" : "/tmp/Example Profile", state: .signedOut)
      if tool == .gemini {
        #expect(throws: Failure.self) { try CLIHandoff.browserCommand(item) }
        continue
      }
      var command = try CLIHandoff.browserCommand(item)
      #expect(command.program == tool.rawValue)
      #expect(command.arguments == (tool == .claude ? ["auth", "login", "--claudeai"] : ["login"]))
      if tool != .agy {
        #expect(
          command.environment[tool == .claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME"]
            == item.directory)
      }
      command.executable = URL(fileURLWithPath: "/usr/bin/true")
      store.setup.authenticate = { _ in try await command.browserLogin() }
      store.setup.verifyLogin = { profile in
        var result = profile
        result.state = .connected
        result.email = "test@example.com"
        return result
      }
      var received: LoginCandidate?
      store.setup.signIn(item, store: store) { received = $0 }
      for _ in 0..<100 where store.setup.waiting != nil {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(received?.email == "test@example.com")
      #expect(received?.directory == item.directory)
      command.executable = URL(fileURLWithPath: "/usr/bin/false")
      await #expect(throws: Failure.self) { try await command.browserLogin() }
    }
  }
}

extension SetupTests {
  @MainActor @Test func cancelledBrowserLoginDoesNotTrack() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let item = LoginCandidate(tool: .codex, directory: "/tmp/Example", state: .signedOut)
    store.setup.authenticate = { _ in
      try await CLI(program: "sleep", arguments: ["20"], timeout: 30).browserLogin()
    }
    store.setup.verifyLogin = { _ in
      Issue.record("Unexpected identity probe")
      return item
    }
    store.setup.signIn(item, store: store)
    try await Task.sleep(for: .milliseconds(100))
    #expect(store.setup.waiting == item.id)
    store.setup.stopWaiting()
    #expect(store.logins.signingIn == nil)
    try await Task.sleep(for: .milliseconds(150))
    #expect(store.setup.waiting == nil && store.setup.note.isEmpty)
    #expect(store.data.accounts.isEmpty)
  }
}

extension SetupTests {
  @MainActor @Test func browserReusedSavedEmail() async throws {
    for tool in [LoginTool.codex, .claude, .agy] {
      let store = Store(vault: MemoryVault(), memory: true)
      let original = LoginCandidate(
        tool: tool, directory: tool == .agy ? "" : "/first", state: .connected,
        email: "one@example.org", organization: "org")
      let account = original.draft()
      try store.commit(Archive(accounts: [account]))
      var next = original
      if tool != .agy { next.directory = "/second" }
      next.email = "ONE@example.org"
      store.setup.authenticate = { _ in Issue.record("Additional login used normal browser") }
      store.setup.privateAuthenticate = { _ in }
      store.setup.verifyLogin = { $0 }
      store.setup.verificationDelay = .milliseconds(1)
      store.setup.signIn(next, store: store) { _ in Issue.record("Reused saved identity") }
      for _ in 0..<50 where store.setup.waiting != nil {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(store.setup.note.contains("already connected"))
      #expect(store.data.accounts == [account])
      if tool == .claude {
        next.organization = "other"
        #expect(store.logins.connectedAccount(next, in: [account]) == nil)
      }
      next.email = "two@example.org"
      #expect(store.logins.connectedAccount(next, in: [account]) == nil)
    }
  }
}

extension SetupTests {
  @Test func privateBrowserLauncher() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "Login test ' " + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let browser = "/Applications/Google Chrome.app"
    var cli = CLI(
      program: "sh", arguments: ["-c", "open \"$1\"", "login", "https://example.org/?a=b&c=d"])
    try PrivateLogin.configure(&cli, directory: folder, browser: browser, opener: "/bin/echo")
    let result = try await cli.output()
    #expect(result.status == 0)
    #expect(
      String(decoding: result.data, as: UTF8.self)
        == "-na /Applications/Google Chrome.app --args --incognito --new-window https://example.org/?a=b&c=d\n"
    )
    #expect(FileManager.default.fileExists(atPath: folder.appending(path: "opened").path))
    #expect(PrivateLogin.flag("/Applications/Microsoft Edge.app") == "--inprivate")
    let invalid = CLI(
      program: "sh", arguments: ["-c", "\"$BROWSER\" file:///tmp/test"],
      environment: cli.environment)
    #expect(try await invalid.output().status != 0)
  }

  @Test func privateCodexLogin() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let tool = folder.appending(path: "mock-codex")
    let script = #"""
      #!/bin/sh
      read init
      echo '{"id":1,"result":{}}'
      read notification
      read request
      case "$request" in *account/login/start*) ;; *) exit 1;; esac
      echo '{"id":2,"result":{"loginId":"one","authUrl":"https://auth.openai.com/authorize?state=test"}}'
      echo '{"method":"account/login/completed","params":{"loginId":"unrelated","success":false}}'
      echo '{"method":"account/login/completed","params":{"loginId":"one","success":true}}'
      """#
    try Data(script.utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    try await Codex(executable: tool).privateLogin(directory: folder.path) { url in
      #expect(url.absoluteString == "https://auth.openai.com/authorize?state=test")
      try Data().write(to: folder.appending(path: "opened"))
    }
    #expect(FileManager.default.fileExists(atPath: folder.appending(path: "opened").path))
  }
}

extension SetupTests {
  @MainActor @Test func switchRecovery() throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let first = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "one@example.com")
    var second = first
    second.email = "two@example.com"
    let a = first.draft()
    let b = second.draft()
    try store.commit(Archive(accounts: [a, b]))
    store.observeLogin(first)
    #expect(store.inactiveLogins == [b.id])
    #expect(store.connection(b) == .waiting)
    #expect(store.observeLogin(second, previous: first)?.id == b.id)
    #expect(store.inactiveLogins == [a.id])
    #expect(store.observeLogin(second, previous: second) == nil)
    store.blocked[a.id] = Date.now.addingTimeInterval(200)
    #expect(store.observeLogin(first, previous: second) == nil)
    #expect(!store.dueForCheck(a))
    #expect(store.inactiveLogins == [b.id])
    #expect(store.data.history.isEmpty)
  }
  @MainActor @Test func targetedReconnect() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let item = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "one@example.com")
    var account = item.draft()
    account.interval = 0
    try store.commit(Archive(accounts: [account]))
    store.setup.privateAuthenticate = { _ in }
    store.setup.verifyLogin = { _ in
      var other = item
      other.email = "wrong@example.com"
      return other
    }
    store.setup.verificationDelay = .milliseconds(1)
    store.setup.reconnect(account, store: store)
    for _ in 0..<50 where store.setup.waiting != nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(store.setup.note.contains("does not match"))
    #expect(store.inactiveLogins.contains(account.id))
    #expect(store.editor == nil && store.data.accounts == [account])
    store.setup.verifyLogin = { _ in item }
    store.setup.reconnect(account, store: store)
    for _ in 0..<50 where store.setup.waiting != nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(store.inactiveLogins.isEmpty)
    #expect(store.setup.note.contains("Manual refresh"))
    #expect(store.lastSuccess.isEmpty && store.data.history.isEmpty)
  }
  @MainActor @Test func claudeSwitchCutoff() throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let item = LoginCandidate(
      tool: .claude, directory: "/tmp", state: .connected, email: "one@example.org",
      organization: "org")
    let a = item.draft()
    var other = item
    other.directory = a.loginDirectory
    other.organization = "other"
    try store.commit(Archive(accounts: [a]))
    store.observeLogin(other)
    #expect(store.hookCutoffs[a.id] == .distantFuture)
    let now = Date.now
    other.organization = "org"
    #expect(store.observeLogin(other)?.id == a.id)
    let cutoff = try #require(store.hookCutoffs[a.id])
    #expect(cutoff >= now && cutoff <= Date.now)
  }
  @Test func codexRefreshAndRecheck() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let tool = folder.appending(path: "mock-codex")
    let script = #"""
      #!/bin/sh
      read init
      echo '{"id":1,"result":{}}'
      read notification
      read request
      echo '{"id":2,"result":{"account":{"type":"chatgpt","email":" A@example.com "}}}'
      read limits
      echo '{"id":3,"error":{"code":401}}'
      read refresh
      case "$refresh" in *'"refreshToken":true'*) ;; *) exit 1;; esac
      echo '{"id":4,"result":{"account":{"type":"chatgpt","email":" A@example.com "}}}'
      read retry
      echo '{"id":5,"result":{"rateLimits":{"primary":{"usedPercent":35}}}}'
      read check
      echo '{"id":6,"result":{"account":{"type":"chatgpt","email":"FINAL"}}}'
      """#
    let account = Account(
      product: "Codex", email: "a@example.com", endpoint: folder.path, automatic: true)
    let provider = Codex(executable: tool)
    for email in ["a@example.com", "b@example.com", " "] {
      try Data(script.replacingOccurrences(of: "FINAL", with: email).utf8).write(to: tool)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
      if email == account.email {
        let rows = try await provider.fetch(account, key: nil, using: Fixture())
        #expect(rows.first?.percent == 65)
      } else {
        await #expect(throws: Failure.self) {
          try await provider.fetch(account, key: nil, using: Fixture())
        }
      }
    }
  }
}

extension SetupTests {
  @MainActor @Test func staleClaudeEventAfterSwitch() async throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let login = LoginCandidate(
      tool: .claude, directory: LoginDiscovery.canonical("/tmp"), state: .connected,
      email: "account@example.org")
    let a = login.draft()
    try Capture.configure(a)
    defer { try? FileManager.default.removeItem(at: Capture.file(a.id)) }
    try s.commit(Archive(accounts: [a]))
    func update(_ used: Int) throws {
      let event = Data("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":\(used)}}}".utf8)
      let rows = try Capture.parse(event, id: a.id, gemini: false, time: .now)
      try JSONEncoder().encode(rows).write(to: Capture.file(a.id), options: .atomic)
    }
    try update(92)
    s.setup.verifyLogin = { _ in
      var wrong = login
      wrong.email = "other@example.org"
      return wrong
    }
    await s.refresh(a.id)
    #expect(s.inactiveLogins.contains(a.id) && s.data.history.isEmpty)
    s.setup.verifyLogin = { _ in login }
    s.setup.privateAuthenticate = { _ in }
    s.setup.reconnect(a, store: s)
    for _ in 0..<100 where s.setup.waiting != nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(s.data.history.isEmpty && s.inactiveLogins.isEmpty)
    try update(12)
    await s.refresh(a.id)
    #expect(s.data.history.count == 1 && s.primary(a)?.percent == 88)
    await s.refresh(a.id)
    #expect(s.data.history.count == 1)
  }
}

extension SetupTests {
  @MainActor @Test func switchingFencesOldUsage() async throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let first = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "first@example.org")
    var second = first
    second.email = "second@example.org"
    var a = first.draft()
    a.pinned = true
    var b = second.draft()
    b.interval = 0
    try s.commit(Archive(accounts: [a, b]))
    try s.record([Reading(account: a.id, source: "Antigravity CLI", used: 80, limit: 100)])
    s.logins.accept(first)
    s.observeLogin(first)
    #expect(s.availableForIndicator(a))
    #expect(s.widgetSnapshot(favorite: "").items.count == 1)
    let stale = Task<Void, Never> { try? await Task.sleep(for: .seconds(10)) }
    defer { stale.cancel() }
    s.jobs[a.id] = stale
    s.setup.privateAuthenticate = { _ in }
    s.setup.verifyLogin = { _ in second }
    s.setup.reconnect(b, store: s)
    #expect(stale.isCancelled)
    s.logins.check(.agy)
    #expect(s.logins.checking.isEmpty)
    #expect(s.logins.candidates.isEmpty)
    for _ in 0..<100 where s.setup.waiting != nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(s.setup.waiting == nil)
    #expect(s.logins.signingIn == nil)
    #expect(s.inactiveLogins == [a.id])
    #expect(!s.availableForIndicator(a))
    #expect(s.widgetSnapshot(favorite: "").items.isEmpty)
    #expect(s.current(a).count == 1 && s.current(b).isEmpty)
    #expect(s.logins.candidates.first?.email == second.email)
    #expect(s.next[b.id] == nil)
  }

  @MainActor @Test func rejectUnexpectedBrowserDirectory() async throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let item = LoginCandidate(tool: .codex, directory: "/tmp/new", state: .signedOut)
    s.setup.authenticate = { _ in }
    s.setup.verifyLogin = { _ in
      LoginCandidate(
        tool: .codex, directory: "/tmp/other", state: .connected, email: "other@example.org")
    }
    s.setup.signIn(item, store: s) { _ in Issue.record("Accepted another CLI home") }
    for _ in 0..<100 where s.setup.waiting != nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(s.setup.note.contains("different profile"))
    #expect(s.logins.candidates.isEmpty && s.data.accounts.isEmpty)
  }

  @MainActor @Test func linkedIndicatorFollowsOwner() throws {
    let s = Store(vault: MemoryVault(), memory: true)
    let login = LoginCandidate(
      tool: .codex, directory: "/tmp/login", state: .connected, email: "one@example.org")
    let owner = login.draft()
    let linked = s.sharedDraft(owner)
    try s.commit(Archive(accounts: [owner, linked]))
    #expect(s.availableForIndicator(linked))
    s.markInactive(owner)
    #expect(!s.availableForIndicator(linked))
    #expect(s.observeLogin(login)?.id == owner.id)
    #expect(s.availableForIndicator(linked))
    s.errors[owner.id] = "Failed"
    #expect(!s.availableForIndicator(linked))
  }
}

extension SetupTests {
  @MainActor @Test func delayedAccountSwitch() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let target = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "new@example.org")
    var previous = target
    previous.email = "old@example.org"
    var account = target.draft()
    account.interval = 0
    let other = previous.draft()
    try store.commit(Archive(accounts: [account, other]))
    store.setup.privateAuthenticate = { _ in }
    store.setup.verificationDelay = .milliseconds(5)
    var attempts = 0
    store.setup.verifyLogin = { _ in
      attempts += 1
      #expect(store.logins.candidates.isEmpty)
      #expect(store.inactiveLogins == [other.id, account.id])
      return attempts == 1 ? previous : target
    }
    store.setup.reconnect(account, store: store)
    for _ in 0..<100 where store.setup.waiting != nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(attempts == 2 && store.setup.waiting == nil)
    #expect(store.inactiveLogins == [other.id])
    #expect(store.logins.candidates.first?.email == target.email)
    #expect(store.data.history.isEmpty)
  }

  @MainActor @Test func cancelBeforeBrowserLaunch() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let target = LoginCandidate(tool: .codex, directory: "/tmp/isolated", state: .signedOut)
    store.setup.authenticate = { _ in Issue.record("Cancelled request launched a browser") }
    store.setup.signIn(target, store: store)
    store.setup.stopWaiting()
    try await Task.sleep(for: .milliseconds(30))
    #expect(store.setup.waiting == nil && store.logins.signingIn == nil)
  }

  @MainActor @Test func delayedNewLogin() async throws {
    let store = Store(vault: MemoryVault(), memory: true)
    let original = LoginCandidate(
      tool: .agy, directory: "", state: .connected, email: "old@example.org")
    let old = original.draft()
    try store.commit(Archive(accounts: [old]))
    store.setup.privateAuthenticate = { _ in }
    store.setup.verificationDelay = .milliseconds(5)
    var count = 0
    var accepted = [String]()
    store.setup.verifyLogin = { _ in
      count += 1
      var result = original
      if count == 2 { result.email = "a@example.org,b@example.org" }
      if count > 2 { result.email = " second@example.org " }
      return result
    }
    store.setup.signIn(original, store: store) { accepted.append($0.email) }
    for _ in 0..<100 where store.setup.waiting != nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(accepted == ["second@example.org"])
    #expect(store.inactiveLogins == [old.id])
    #expect(store.data.accounts == [old])
  }

  @Test func rejectOtherCLIIdentity() throws {
    let original = LoginCandidate(
      tool: .claude, directory: "/tmp/profile", state: .connected, email: "one@example.org")
    var account = original.draft()
    account.boundEmail = nil
    var changed = original
    changed.email = "other@example.org"
    #expect(throws: Failure.self) { try LoginDiscovery.verify(account, against: changed) }
    changed = original
    changed.directory = "/tmp/different"
    #expect(throws: Failure.self) { try LoginDiscovery.verify(account, against: changed) }
    changed = original
    changed.tool = .codex
    #expect(throws: Failure.self) { try LoginDiscovery.verify(account, against: changed) }
  }
}

extension SetupTests {
  @MainActor @Test func profileChangesDuringVerification() async throws {
    for changeLogin in [false, true] {
      let store = Store(vault: MemoryVault(), memory: true)
      let login = LoginCandidate(
        tool: .agy, directory: "", state: .connected, email: "work@example.org")
      var account = login.draft()
      account.interval = 0
      try store.commit(Archive(accounts: [account]))
      store.setup.privateAuthenticate = { _ in }
      store.setup.verifyLogin = { _ in
        var changed = account
        if changeLogin {
          changed.boundEmail = "different@example.org"
        } else {
          changed.pinned.toggle()
          changed.name = "Renamed"
        }
        store.data.accounts = [changed]
        return login
      }
      store.setup.reconnect(account, store: store)
      for _ in 0..<100 where store.setup.waiting != nil {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(store.setup.waiting == nil)
      #expect(store.inactiveLogins.contains(account.id) == changeLogin)
      #expect(store.setup.note.contains("profile changed") == changeLogin)
      #expect(store.logins.candidates.isEmpty == changeLogin)
      #expect(store.data.history.isEmpty)
    }
  }
  @Test func incompleteClaudeIdentity() throws {
    let response = CLI.Output(
      data: Data(#"{"loggedIn":true,"authMethod":"claude.ai","email":"   "}"#.utf8), status: 0)
    let login = try LoginDiscovery.claude(response, folder: "/tmp/example")
    #expect(login.state == .unknown && !login.canConnect)
  }
}
