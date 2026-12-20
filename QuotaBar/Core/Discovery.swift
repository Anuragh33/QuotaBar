import Foundation

enum LoginTool: String, CaseIterable, Sendable {
  case codex, claude, agy, gemini
  var label: String {
    switch self {
    case .codex: return "Codex"
    case .claude: return "Claude Code"
    case .agy: return "Antigravity"
    case .gemini: return "Gemini CLI"
    }
  }
  var home: String {
    let env = ProcessInfo.processInfo.environment
    switch self {
    case .codex: return env["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex"
    case .claude: return env["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
    case .gemini: return (env["GEMINI_CLI_HOME"] ?? NSHomeDirectory()) + "/.gemini"
    case .agy: return ""
    }
  }
}
struct LoginCandidate: Identifiable, Sendable {
  enum State: Equatable { case connected, unavailable, signedOut, unknown, unsupported }
  var tool: LoginTool
  var directory: String
  var state: State
  var email = ""
  var plan = ""
  var organization: String?
  var id: String { tool.rawValue + "|" + directory }
  var description: String {
    switch state {
    case .connected:
      return [email.isEmpty ? "Signed in" : email, plan].filter { !$0.isEmpty }.joined(
        separator: " · ")
    case .unavailable: return "Not installed"
    case .signedOut: return "Signed out"
    case .unknown:
      return tool == .gemini ? "Installed · identity unavailable" : "Unable to verify login"
    case .unsupported: return "Login does not expose subscription usage"
    }
  }
  var canConnect: Bool { state == .connected || (tool == .gemini && state == .unknown) }
  func draft() -> Account {
    var a = Account(
      product: tool.label, name: email.isEmpty ? tool.label : email, email: email, tier: plan,
      interval: tool == .agy || tool == .codex ? 5 : 1, automatic: true)
    if tool == .codex { a.endpoint = directory }
    if a.isHook { a.hookFolder = directory }
    a.boundEmail = email.isEmpty ? nil : email
    a.boundOrganization = organization
    return a
  }
}
struct LoginDiscovery: Sendable {
  struct ClaudeInfo: Decodable {
    let loggedIn: Bool, authMethod: String?, email: String?, subscriptionType: String?,
      orgId: String?, configDirectory: String?
  }
  // CLI identity fields must contain one address. Never guess from a display name or list.
  static func address(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
      value.wholeMatch(of: /[^\s@<>,;]+@[^\s@<>,;]+/) != nil,
      value.rangeOfCharacter(from: .controlCharacters) == nil
    else { return nil }
    return value
  }
  static func canonical(_ path: String) -> String {
    guard !path.isEmpty else { return "" }
    return URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
      .resolvingSymlinksInPath().path
  }
  static func claude(_ reply: CLI.Output, folder: String) throws -> LoginCandidate {
    let info = try JSONDecoder().decode(ClaudeInfo.self, from: reply.data)
    var result = LoginCandidate(tool: .claude, directory: folder, state: .signedOut)
    guard info.loggedIn else { return result }
    guard reply.status == 0 else { throw Failure("Claude Code login check failed.") }
    if let actual = info.configDirectory, canonical(actual) != canonical(folder) {
      throw Failure("Unexpected Claude configuration directory.")
    }
    result.state = info.authMethod == "claude.ai" ? .connected : .unsupported
    result.email = address(info.email) ?? ""
    if result.state == .connected && result.email.isEmpty { result.state = .unknown }
    result.plan = info.subscriptionType ?? ""
    result.organization = info.orgId
    return result
  }
  static func agy(_ reply: CLI.Output) -> LoginCandidate {
    var result = LoginCandidate(
      tool: .agy, directory: "", state: reply.status == 1 ? .signedOut : .unknown)
    guard reply.status == 0 else { return result }
    let line = String(decoding: reply.data, as: UTF8.self)
    if line.lowercased().contains("api key") {
      result.state = .unsupported
      return result
    }
    result.state = .unknown
    let statuses = line.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { $0.lowercased().hasPrefix("signed in as ") }
    if statuses.count == 1,
      let found = statuses.first?.prefixMatch(
        of: /[Ss]igned in as ([^\s<>@]+@[^\s<>@]+)(?:\s|$)/), let email = address(String(found.1))
    {
      result.state = .connected
      result.email = email
    }
    return result
  }
  func probe(_ tool: LoginTool, folder: String? = nil) async -> LoginCandidate {
    let dir = Self.canonical(folder ?? tool.home)
    var item = LoginCandidate(tool: tool, directory: dir, state: .unknown)
    guard CLI.locate(tool.rawValue) != nil else {
      item.state = .unavailable
      return item
    }
    do {
      switch tool {
      case .codex:
        let login = try await Codex().profile(Account(endpoint: dir))
        item.state = .connected
        item.email = login.email
        item.plan = login.plan ?? ""
      case .claude:
        return try Self.claude(
          await CLI(
            program: "claude", arguments: ["auth", "status", "--json"],
            environment: ["CLAUDE_CONFIG_DIR": dir], timeout: 12
          ).output(), folder: dir)
      case .agy:
        return try Self.agy(
          await CLI(program: "agy", arguments: ["login", "--status"], timeout: 12).output())
      case .gemini: break
      }
    } catch let failure as Failure where failure.message.contains("login missing") {
      item.state = .signedOut
    } catch {}
    return item
  }
  static func verify(_ a: Account, against profile: LoginCandidate) throws {
    guard profile.tool == a.loginTool, canonical(profile.directory) == a.loginDirectory else {
      throw Failure("The CLI returned a different profile. Check the selected login.")
    }
    guard profile.state == .connected, profile.tool == .gemini || address(profile.email) != nil
    else {
      throw Failure("No matching subscription login. Check the CLI and sign in again.")
    }
    if profile.tool == .agy && a.boundEmail == nil {
      throw Failure("Open Edit and choose Check current login to verify this Antigravity account.")
    }
    if let expected = a.boundEmail
      ?? (a.usesCodex || (profile.tool == .claude && !a.email.isEmpty) ? a.email : nil),
      expected.caseInsensitiveCompare(profile.email) != .orderedSame
    {
      throw Failure(
        "CLI login changed. Refresh paused for this account. Reconnect the original profile.")
    }
    if let org = a.boundOrganization, org != profile.organization {
      throw Failure("CLI organization changed. Reconnect the original profile.")
    }
  }
}
extension Account {
  var loginTool: LoginTool? {
    if !automatic || linked != nil { return nil }
    if usesCodex { return .codex }
    if product == "Antigravity" { return .agy }
    if isHook { return product == "Gemini CLI" ? .gemini : .claude }
    return nil
  }
  var loginDirectory: String {
    guard let loginTool else { return "" }
    if loginTool == .codex {
      return LoginDiscovery.canonical(endpoint.isEmpty ? NSHomeDirectory() + "/.codex" : endpoint)
    }
    return LoginDiscovery.canonical(hookFolder ?? loginTool.home)
  }
}
