import AppKit
import Observation

struct CLIInstaller: Sendable {
  static let prefix = URL.applicationSupportDirectory.appending(path: "QuotaBar/Tools")
  static func command(_ tool: LoginTool, prefix: URL = prefix) -> CLI {
    if tool == .gemini {
      return CLI(
        program: "npm",
        arguments: [
          "install", "--global", "--prefix", prefix.path, "--no-audit", "--no-fund",
          "--ignore-scripts", "@google/gemini-cli@latest",
        ], timeout: 600)
    }
    let cask = tool == .agy ? "antigravity-cli" : tool == .claude ? "claude-code" : "codex"
    return CLI(
      program: "brew", arguments: ["install", "--cask", cask],
      environment: ["HOMEBREW_NO_ANALYTICS": "1", "NONINTERACTIVE": "1"], timeout: 900)
  }
  static func install(_ tool: LoginTool) async throws {
    guard CLI.locate(tool.rawValue) == nil else { return }
    let command = command(tool)
    guard CLI.locate(command.program) != nil else {
      throw Failure(
        tool == .gemini
          ? "Install Node.js 20 or later with npm, then retry." : "Install Homebrew, then retry.")
    }
    if tool == .gemini {
      let version = try await CLI(program: "node", arguments: ["--version"]).output()
      guard version.status == 0,
        let major = Int(
          String(decoding: version.data, as: UTF8.self).dropFirst().prefix(while: { $0.isNumber })),
        major >= 20
      else {
        throw Failure("Gemini CLI requires Node.js 20 or later.")
      }
      try FileManager.default.createDirectory(
        at: prefix, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let output = try await command.output()
    guard output.status == 0, CLI.locate(tool.rawValue) != nil else {
      throw Failure(
        "Installation could not be verified. Check network and package manager permissions, then retry or use the installation guide."
      )
    }
  }
}

extension LoginTool {
  var guide: URL {
    switch self {
    case .codex: return URL(string: "https://developers.openai.com/codex/cli/")!
    case .claude: return URL(string: "https://code.claude.com/docs/en/setup")!
    case .gemini: return URL(string: "https://geminicli.com/docs/get-started/installation/")!
    case .agy: return URL(string: "https://antigravity.google/docs/install/")!
    }
  }
}

enum CLIHandoff {
  static func browserCommand(_ item: LoginCandidate) throws -> CLI {
    guard item.tool == .agy || item.directory.hasPrefix("/") else {
      throw Failure("Choose a trusted CLI profile.")
    }
    switch item.tool {
    case .codex:
      return CLI(
        program: "codex", arguments: ["login"], environment: ["CODEX_HOME": item.directory],
        timeout: 300)
    case .claude:
      return CLI(
        program: "claude", arguments: ["auth", "login", "--claudeai"],
        environment: ["CLAUDE_CONFIG_DIR": item.directory], timeout: 300)
    case .agy:
      return CLI(program: "agy", arguments: ["login"], timeout: 300)
    case .gemini:
      throw Failure("Use an existing Gemini CLI session or connect Workspace.")
    }
  }
  static func quote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }
  static func script(_ item: LoginCandidate, binary: URL) throws -> String {
    var args = [
      "/usr/bin/env", "-i", "HOME=" + NSHomeDirectory(),
      "PATH=" + CLI.search.joined(separator: ":"), "LANG=en_US.UTF-8", "TERM=xterm-256color",
    ]
    let command = [binary.path]
    guard item.tool == .agy || item.directory.hasPrefix("/") else {
      throw Failure("Select a trusted CLI profile folder.")
    }
    switch item.tool {
    case .claude:
      args.append("CLAUDE_CONFIG_DIR=" + item.directory)
    case .codex:
      args.append("CODEX_HOME=" + item.directory)
    case .agy: throw Failure("Use browser sign-in for Antigravity.")
    case .gemini:
      let url = URL(fileURLWithPath: item.directory)
      guard url.lastPathComponent == ".gemini" else {
        throw Failure("Choose the .gemini folder inside the intended Gemini CLI home.")
      }
      args.append("GEMINI_CLI_HOME=" + url.deletingLastPathComponent().path)
    }
    return """
      #!/bin/zsh -f
      cd -- "${0:h}" || exit 1
      /bin/rm -- "$0"
      workdir=$PWD
      trap 'cd / && /bin/rmdir -- "$workdir" 2>/dev/null' EXIT
      cd -- \(quote(NSHomeDirectory())) || exit 1
      \((args+command).map(quote).joined(separator:" "))
      """
  }
  @MainActor static func open(_ item: LoginCandidate) async throws {
    guard let binary = CLI.locate(item.tool.rawValue),
      let terminal = NSWorkspace.shared.urlForApplication(
        withBundleIdentifier: "com.apple.Terminal")
    else {
      throw Failure("Check the CLI and Terminal installation.")
    }
    let script = try script(item, binary: binary)
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "QuotaBar-" + UUID().uuidString)
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let file = dir.appending(path: "Connect-" + item.tool.rawValue + ".command")
    do {
      try Data(script.utf8).write(to: file, options: .withoutOverwriting)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
      _ = try await NSWorkspace.shared.open(
        [file], withApplicationAt: terminal, configuration: .init())
    } catch {
      try? FileManager.default.removeItem(at: file)
      try? FileManager.default.removeItem(at: dir)
      throw Failure("Terminal could not open this profile.")
    }
  }
}

@MainActor @Observable final class CLISetup {
  @ObservationIgnored var authenticate: (LoginCandidate) async throws -> Void = { item in
    try await CLIHandoff.browserCommand(item).browserLogin()
  }
  @ObservationIgnored var verificationDelay: Duration = .seconds(2)
  @ObservationIgnored var verifyLogin: (LoginCandidate) async -> LoginCandidate = { item in
    await LoginDiscovery().probe(item.tool, folder: item.directory)
  }
  @ObservationIgnored var privateAuthenticate: (LoginCandidate) async throws -> Void = { item in
    try await PrivateLogin.authenticate(item)
  }
  private(set) var installing: LoginTool?
  private(set) var waiting: String?
  var note = ""
  @ObservationIgnored private var waiter: Task<Void, Never>?
  @ObservationIgnored private var endSignIn: (() -> Void)?
  private func finishWaiting() {
    waiting = nil
    waiter = nil
    endSignIn?()
    endSignIn = nil
  }
  func interruptForSleep() {
    guard waiting != nil else { return }
    waiter?.cancel()
    finishWaiting()
    note = "Sign-in was interrupted by sleep. Check the current login before trying again."
  }
  func stopWaiting() {
    reconnecting = nil
    waiter?.cancel()
    finishWaiting()
    note = ""
  }
  func install(_ item: LoginCandidate, store: Store) {
    guard !store.sleeping, !store.demo, installing == nil, waiting == nil else { return }
    let discoveryEnabled = UserDefaults.standard.object(forKey: "detectLogins") as? Bool != false
    installing = item.tool
    note = "Installing " + item.tool.label + "…"
    Task {
      defer { installing = nil }
      do {
        try await CLIInstaller.install(item.tool)
        guard store.logins.candidates.contains(where: { $0.id == item.id }) else {
          note = item.tool.label + " installed."
          return
        }
        note = item.tool.label + " installed. Choose the connection option for your profile."
        if discoveryEnabled
          && UserDefaults.standard.object(forKey: "detectLogins") as? Bool == false
        {
          return
        }
        store.logins.check(item.tool, folder: item.directory)
      } catch { note = error.localizedDescription }
    }
  }
  var reconnecting: UUID?
  func reconnect(_ a: Account, store: Store) {
    guard !store.sleeping, !store.demo, a.enabled, store.data.accounts.contains(a),
      waiting == nil, installing == nil, let tool = a.loginTool, tool != .gemini
    else { return }
    guard !(a.boundEmail ?? a.email).isEmpty else {
      store.message = "Verify this account in Edit before reconnecting."
      return
    }
    let target = LoginCandidate(tool: tool, directory: a.loginDirectory, state: .signedOut)
    reconnecting = a.id
    signIn(target, store: store, another: true, expected: a)
  }
  func signIn(
    _ item: LoginCandidate, store: Store, another: Bool = false, expected: Account? = nil,
    onNewLogin: ((LoginCandidate) -> Void)? = nil
  ) {
    guard !store.sleeping, !store.demo, installing == nil, waiting == nil else { return }
    if expected == nil { reconnecting = nil }
    waiting = item.id
    store.logins.signingIn = item.id
    store.logins.invalidate(item)
    endSignIn = { [weak store] in
      guard let store else { return }
      store.logins.signingIn = nil
      // Cancellation or browser failure can leave the previous CLI login intact.
      guard !store.sleeping, store.worker != nil, item.tool != .gemini,
        !store.logins.candidates.contains(where: { $0.id == item.id }),
        store.data.accounts.contains(where: {
          $0.enabled && $0.loginTool == item.tool && $0.loginDirectory == item.directory
        }),
        UserDefaults.standard.object(forKey: "detectLogins") as? Bool != false
      else { return }
      store.logins.check(item.tool, folder: item.directory)
    }
    // A browser login can replace the CLI session before its callback returns.
    for account in store.data.accounts
    where account.loginTool == item.tool
      && account.loginDirectory == item.directory && account.enabled
    {
      store.jobs[account.id]?.cancel()
      if item.tool != .gemini { store.markInactive(account) }
    }
    let usePrivate =
      another || (onNewLogin != nil && store.data.accounts.contains { $0.loginTool == item.tool })
    note =
      usePrivate
      ? "Choose your account in the private window. If a regular window opens, cancel sign-in."
      : "Complete sign-in in your browser. QuotaBar will verify the account."
    waiter = Task { [weak store] in
      defer {
        if !Task.isCancelled {
          finishWaiting()
        }
      }
      guard !Task.isCancelled else { return }
      do { try await (usePrivate ? privateAuthenticate : authenticate)(item) } catch {
        if !Task.isCancelled { note = error.localizedDescription }
        return
      }
      guard !Task.isCancelled else { return }
      note = "Checking the selected account…"
      for attempt in 0..<4 {
        if attempt > 0 {
          do { try await Task.sleep(for: verificationDelay) } catch { return }
        }
        guard let store, !Task.isCancelled else { return }
        if let expected, !store.stillMonitoring(expected) {
          note = "The profile changed during sign-in. Check the account and retry."
          return
        }
        var result = await verifyLogin(item)
        result.email = LoginDiscovery.address(result.email) ?? ""
        guard !Task.isCancelled else { return }
        guard result.id == item.id else {
          note = "The CLI returned a different profile. Check the account and retry."
          return
        }
        if result.state == .connected {
          if item.tool != .gemini && result.email.isEmpty {
            continue
          }
          if let expected {
            guard store.stillMonitoring(expected) else {
              note = "The profile changed during sign-in. Check the account and retry."
              return
            }
            // Some CLIs finish the browser flow before persisting the new identity.
            let matches = (try? LoginDiscovery.verify(expected, against: result)) != nil
            if !matches && attempt < 3 {
              note = "Waiting for the selected login to update…"
              continue
            }
            store.logins.accept(result)
            store.observeLogin(result)
            guard matches else {
              store.markInactive(expected)
              note =
                "The selected login does not match this saved profile. No readings were imported."
              return
            }
            store.markVerified(expected)
            if expected.interval == 0 {
              note = "Connected. Manual refresh is still enabled."
              return
            }
            if let blocked = store.blocked[expected.id], blocked > .now {
              note = "Connected. Usage checks resume after " + blocked.formatted()
              return
            }
            note = "Connected. Checking usage…"
            await store.refresh(expected.id, verifiedLogin: true)
            guard !Task.isCancelled else { return }
            guard store.stillMonitoring(expected) else {
              note = "The profile changed. Check the account before refreshing."
              return
            }
            if !store.online && !expected.local {
              note = "Signed in. Usage will refresh when you’re online."
            } else {
              note = store.status(expected) ?? "Connected · " + expected.name
            }
            return
          }
          if let onNewLogin {
            guard !result.email.isEmpty else { continue }
            if attempt < 3, store.logins.connectedAccount(result, in: store.data.accounts) != nil {
              note = "Waiting for the new account to appear…"
              continue
            }
            store.logins.accept(result)
            store.observeLogin(result)
            if store.logins.connectedAccount(result, in: store.data.accounts) != nil {
              note =
                "The browser returned \(result.email), which is already connected. Close existing private windows and retry."
              return
            }
            note = ""
            onNewLogin(result)
            return
          }
          await connected(result, store: store)
          return
        }
      }
      note = "Sign-in is still unverified. Choose Check logins when finished."
    }
  }
  func connected(_ result: LoginCandidate, store: Store) async {
    guard !store.demo, result.state == .connected, result.tool != .gemini else { return }
    store.logins.accept(result)
    store.observeLogin(result)
    if let a = store.logins.existing(result, in: store.data.accounts) {
      do { try LoginDiscovery.verify(a, against: result) } catch {
        note = error.localizedDescription
        return
      }
      guard a.enabled && a.interval != 0 else {
        note = "Signed in. This profile is paused or set to manual refresh."
        return
      }
      note = "Signed in. Refreshing " + a.name + "…"
      await store.refresh(a.id, verifiedLogin: true)
      if !Task.isCancelled { note = store.status(a) ?? "Connected · " + a.name }
    } else {
      note = "Signed in to " + result.tool.label + ". Review the account to enable monitoring."
      if store.editor == nil { store.editor = .account(result.draft()) }
    }
  }
}

enum PrivateLogin {
  static func browser() throws -> String {
    let choices = ["Google Chrome", "Brave Browser", "Microsoft Edge"]
    for name in choices {
      let path = "/Applications/" + name + ".app"
      if FileManager.default.isExecutableFile(atPath: path + "/Contents/MacOS/" + name) {
        return path
      }
    }
    throw Failure(
      "Private sign-in requires Google Chrome, Brave or Microsoft Edge in Applications.")
  }
  static func flag(_ browser: String) -> String {
    browser.hasSuffix("Microsoft Edge.app") ? "--inprivate" : "--incognito"
  }
  static func open(_ url: URL, browser: String) throws {
    guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
      throw Failure("Invalid sign-in address.")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = [
      "-na", browser, "--args", flag(browser), "--new-window", url.absoluteString,
    ]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Failure("Could not open a private window.") }
  }

  // Scope the URL launcher to this one login process. Never change the user's browser settings.
  static func configure(
    _ cli: inout CLI, directory: URL, browser: String, opener: String = "/usr/bin/open"
  ) throws {
    let launcher = directory.appending(path: "open")
    let script = """
      #!/bin/sh
      for arg in "$@"; do
        case "$arg" in
          https://*) \(CLIHandoff.quote(opener)) -na \(CLIHandoff.quote(browser)) --args \(flag(browser)) --new-window "$arg" || exit 1
             : > \(CLIHandoff.quote(directory.appending(path:"opened").path))
             exit 0 ;;
        esac
      done
      exit 1
      """
    try Data(script.utf8).write(to: launcher, options: .withoutOverwriting)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcher.path)
    cli.environment["BROWSER"] = launcher.path
    cli.environment["PATH"] = ([directory.path] + CLI.search).joined(separator: ":")
  }
  static func authenticate(_ item: LoginCandidate) async throws {
    let browser = try browser()
    if item.tool == .codex {
      try await Codex().privateLogin(directory: item.directory) { try open($0, browser: browser) }
      return
    }
    var cli = try CLIHandoff.browserCommand(item)
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "QuotaBar-Login-" + UUID().uuidString)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: folder) }
    try configure(&cli, directory: folder, browser: browser)
    try await cli.browserLogin()
    guard FileManager.default.fileExists(atPath: folder.appending(path: "opened").path) else {
      throw Failure(
        "The CLI bypassed private sign-in. No account was added. Check the current login before continuing."
      )
    }
  }
}
