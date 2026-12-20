import Foundation

struct Codex: AIProvider {
  struct ExpiredLogin: LocalizedError {
    var errorDescription: String? { "Codex session expired. Reconnect this account." }
  }
  struct Initialized: Decodable {}
  struct Identity: Decodable {
    struct Login: Decodable { let email: String?, type: String, planType: String? }
    let account: Login?
  }
  var executable: URL?
  static func home(_ path: String) throws -> String {
    let resolved =
      (path.isEmpty ? NSHomeDirectory() + "/.codex" : (path as NSString).expandingTildeInPath)
    var directory: ObjCBool = false
    guard resolved.hasPrefix("/"),
      FileManager.default.fileExists(atPath: resolved, isDirectory: &directory), directory.boolValue
    else { throw Failure("Select an existing trusted Codex home folder.") }
    return URL(fileURLWithPath: resolved).resolvingSymlinksInPath().standardizedFileURL.path
  }
  func identify(_ a: Account) async throws -> String { try await profile(a).email }
  struct Profile: Sendable { let email: String, plan: String? }
  func profile(_ a: Account) async throws -> Profile {
    try await session(a) { profile, _ in profile }
  }
  func session<T: Sendable>(
    _ a: Account, operation: @escaping @Sendable (Profile, inout RPCStream) throws -> T
  ) async throws -> T {
    let path = try Self.home(a.endpoint)
    let cli = CLI(
      program: "codex", arguments: ["app-server", "--listen", "stdio://"],
      environment: ["CODEX_HOME": path], executable: executable)
    return try await cli.execute { input, output in
      var rpc = RPCStream(input: input, output: output)
      try rpc.send(
        #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotabar","version":"1.0.0"}}}"#
      )
      _ = try rpc.receive(Initialized.self, id: 1)
      try rpc.send(#"{"method":"initialized"}"#)
      try rpc.send(#"{"id":2,"method":"account/read","params":{"refreshToken":false}}"#)
      let login = try rpc.receive(Identity.self, id: 2).account
      guard login?.type == "chatgpt", let email = LoginDiscovery.address(login?.email) else {
        throw Failure("Codex login missing. Sign into the selected CLI profile.")
      }
      return try operation(Profile(email: email, plan: login?.planType), &rpc)
    }
  }
  static func confirm(_ identity: Identity, _ expected: Profile) throws {
    guard let login = identity.account, login.type == "chatgpt",
      LoginDiscovery.address(login.email)?.caseInsensitiveCompare(expected.email) == .orderedSame
    else {
      throw Failure("Codex login changed. Discarded this reading.")
    }
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    try await session(a) { profile, rpc in
      guard
        profile.email.caseInsensitiveCompare(a.boundEmail ?? a.email) == .orderedSame
      else { throw Failure("Codex login missing or email mismatch. Check the selected CLI home.") }
      try rpc.send(#"{"id":3,"method":"account/rateLimits/read","params":null}"#)
      let report: CodexReport
      do { report = try rpc.receive(CodexReport.self, id: 3) } catch is ExpiredLogin {
        try rpc.send(#"{"id":4,"method":"account/read","params":{"refreshToken":true}}"#)
        try Self.confirm(try rpc.receive(Identity.self, id: 4), profile)
        try rpc.send(#"{"id":5,"method":"account/rateLimits/read","params":null}"#)
        report = try rpc.receive(CodexReport.self, id: 5)
      }
      try rpc.send(#"{"id":6,"method":"account/read","params":{"refreshToken":false}}"#)
      try Self.confirm(try rpc.receive(Identity.self, id: 6), profile)
      let rows = report.rows(a.id, date: .now)
      guard !rows.isEmpty else {
        throw Failure("Codex returned no usage. Showing the last reading.")
      }
      return rows.map { row in
        var copy = row
        copy.source = "Codex CLI"
        return copy
      }
    }
  }
}

extension Codex {
  struct LoginStart: Decodable { let loginId: String, authUrl: URL }
  func privateLogin(directory: String, open: @escaping @Sendable (URL) throws -> Void) async throws
  {
    let home = try Self.home(directory)
    let cli = CLI(
      program: "codex", arguments: ["app-server", "--listen", "stdio://"],
      environment: ["CODEX_HOME": home], timeout: 300, executable: executable)
    try await cli.execute { input, output in
      var rpc = RPCStream(input: input, output: output)
      try rpc.send(
        #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotabar","version":"1.0.0"}}}"#
      )
      _ = try rpc.receive(Initialized.self, id: 1)
      try rpc.send(#"{"method":"initialized"}"#)
      try rpc.send(
        #"{"id":2,"method":"account/login/start","params":{"type":"chatgpt","codexStreamlinedLogin":false}}"#
      )
      let login = try rpc.receive(LoginStart.self, id: 2)
      guard login.authUrl.scheme == "https",
        ["auth.openai.com", "chatgpt.com", "auth0.openai.com"].contains(login.authUrl.host),
        !login.loginId.isEmpty
      else { throw Failure("Unexpected Codex sign-in address.") }
      try Task.checkCancellation()
      try open(login.authUrl)
      for _ in 0..<128 {
        let message = try rpc.message()
        guard message["method"] as? String == "account/login/completed",
          let params = message["params"] as? [String: Any],
          params["loginId"] as? String == login.loginId
        else { continue }
        guard params["success"] as? Bool == true else {
          throw Failure("Codex sign-in was not completed.")
        }
        return
      }
      throw Failure("Codex did not confirm the selected login.")
    }
  }
}
