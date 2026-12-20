import AppKit
import CryptoKit
import Network

struct GoogleGrant: Codable, Sendable {
  struct Client: Codable, Sendable {
    let client_id: String, client_secret: String?
  }
  struct Config: Decodable { let installed: Client }
  struct Tokens: Decodable { let access_token: String, refresh_token: String?, scope: String? }
  let client: Client, refresh: String
  static let scope = "https://www.googleapis.com/auth/admin.reports.audit.readonly"
  static func form(_ params: [String: String]) -> String {
    func encode(_ text: String) -> String {
      text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }
    return params.map { encode($0.key) + "=" + encode($0.value) }.joined(separator: "&")
  }
  static func exchange(_ params: [String: String], client: Client, using transport: any Transport)
    async throws -> Tokens
  {
    guard let url = URL(string: "https://oauth2.googleapis.com/token") else {
      throw Failure("OAuth unavailable.")
    }
    var body = params
    body["client_id"] = client.client_id
    body["client_secret"] = client.client_secret
    var request = URLRequest(url: url, timeoutInterval: 25)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(form(body).utf8)
    do {
      let tokens = try JSONDecoder().decode(Tokens.self, from: await transport.send(request))
      guard !tokens.access_token.isEmpty,
        tokens.scope?.split(separator: " ").contains(Substring(scope)) != false
      else { throw Failure("Audit read permission missing.") }
      return tokens
    } catch let failure as Failure where failure.retry != nil { throw failure } catch {
      throw Failure("Workspace authorization failed. Reconnect the administrator account.", 600)
    }
  }
  func access(using transport: any Transport) async throws -> String {
    try await Self.exchange(
      ["grant_type": "refresh_token", "refresh_token": refresh], client: client, using: transport
    ).access_token
  }
  @MainActor static func authorize(_ data: Data, privateWindow: Bool = false) async throws -> String
  {
    guard let client = try? JSONDecoder().decode(Config.self, from: data).installed,
      client.client_id.hasSuffix(".apps.googleusercontent.com")
    else { throw Failure("Choose a Google Desktop OAuth client JSON file.") }
    let login = GoogleLogin()
    let browser = privateWindow ? try PrivateLogin.browser() : nil
    let (code, redirect) = try await login.receive(clientID: client.client_id) { url in
      guard let browser else { return NSWorkspace.shared.open(url) }
      return (try? PrivateLogin.open(url, browser: browser)) != nil
    }
    try Task.checkCancellation()
    let tokens = try await exchange(
      [
        "grant_type": "authorization_code", "code": code, "redirect_uri": redirect,
        "code_verifier": login.verifier,
      ], client: client, using: HTTP())
    guard let refresh = tokens.refresh_token, !refresh.isEmpty else {
      throw Failure("Google did not grant offline access.")
    }
    return String(
      decoding: try JSONEncoder().encode(GoogleGrant(client: client, refresh: refresh)),
      as: UTF8.self)
  }
}

struct GoogleLogin: Sendable {
  static func base64(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
      of: "/", with: "_"
    ).replacingOccurrences(of: "=", with: "")
  }
  static func random() -> String { base64(Data((0..<32).map { _ in UInt8.random(in: 0...255) })) }
  let verifier = Self.random(), state = Self.random()
  var challenge: String { Self.base64(Data(SHA256.hash(data: Data(verifier.utf8)))) }
  func authorizationURL(clientID: String, redirect: String) throws -> URL {
    let params = [
      "client_id": clientID, "redirect_uri": redirect, "response_type": "code",
      "scope": GoogleGrant.scope, "access_type": "offline", "prompt": "consent select_account",
      "state": state, "code_challenge": challenge, "code_challenge_method": "S256",
    ]
    guard
      let url = URL(
        string: "https://accounts.google.com/o/oauth2/v2/auth?" + GoogleGrant.form(params))
    else { throw Failure("Invalid OAuth URL.") }
    return url
  }
  func callback(_ request: String, port: UInt16) -> String? {
    outcome(request, port: port)?.code
  }
  struct Outcome {
    let code: String?
  }
  func outcome(_ request: String, port: UInt16) -> Outcome? {
    guard let end = request.range(of: "\r\n\r\n") else { return nil }
    let lines = request[..<end.lowerBound].components(separatedBy: "\r\n")
    let parts = lines.first?.split(separator: " ") ?? []
    let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
    guard parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/?"),
      hosts.count == 1,
      hosts.first?.dropFirst(5).trimmingCharacters(in: .whitespaces) == "127.0.0.1:\(port)",
      let components = URLComponents(string: String(parts[1])), components.fragment == nil,
      let items = components.queryItems
    else { return nil }
    let states = items.filter { $0.name == "state" }
    let codes = items.filter { $0.name == "code" }
    let errors = items.filter { $0.name == "error" }
    guard states.count == 1, states.first?.value == state else { return nil }
    if errors.count == 1, errors.first?.value?.isEmpty == false, codes.isEmpty {
      return Outcome(code: nil)
    }
    guard errors.isEmpty, codes.count == 1, let code = codes.first?.value, !code.isEmpty else {
      return nil
    }
    return Outcome(code: code)
  }
  @MainActor private final class CallbackState {
    var active = true
  }
  @MainActor func receive(
    clientID: String, timeout: Double = 180,
    center: NotificationCenter = NSWorkspace.shared.notificationCenter,
    open: @escaping @MainActor @Sendable (URL) -> Bool = { NSWorkspace.shared.open($0) }
  ) async throws -> (String, String) {
    try Task.checkCancellation()
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: params)
    let queue = DispatchQueue(label: "QuotaBar.oauth")
    let (stream, sink) = AsyncThrowingStream<(String, String), Error>.makeStream()
    let session = CallbackState()
    let sleep = center.addObserver(
      forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
    ) { _ in
      MainActor.assumeIsolated {
        session.active = false
        sink.finish(throwing: Failure("Sleep interrupted Google sign-in. Please try again."))
      }
    }
    defer {
      session.active = false
      center.removeObserver(sleep)
    }
    listener.stateUpdateHandler = { status in
      switch status {
      case .ready:
        guard let port = listener.port else {
          sink.finish(throwing: Failure("No OAuth callback port."))
          return
        }
        Task { @MainActor in
          guard session.active else { return }
          guard
            let url = try? authorizationURL(
              clientID: clientID, redirect: "http://127.0.0.1:\(port.rawValue)/"),
            open(url)
          else {
            sink.finish(throwing: Failure("Could not open the browser."))
            return
          }
        }
      case .failed: sink.finish(throwing: Failure("Could not open a local OAuth callback."))
      default: break
      }
    }
    listener.newConnectionHandler = { connection in
      guard let port = listener.port?.rawValue else {
        connection.cancel()
        return
      }
      connection.start(queue: queue)
      queue.asyncAfter(deadline: .now() + 5) { connection.cancel() }
      @Sendable func read(_ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
          chunk, _, done, error in
          guard let chunk, error == nil, chunk.count + buffer.count <= 16384 else {
            connection.cancel()
            return
          }
          let data = buffer + chunk
          let header = String(decoding: data, as: UTF8.self)
          if !header.contains("\r\n\r\n") && !done {
            read(data)
            return
          }
          let result = outcome(header, port: port)
          let code = result?.code
          let status = result == nil ? "400 Bad Request" : "200 OK"
          let message =
            result == nil
            ? "Invalid callback."
            : code == nil
              ? "Sign-in was not completed. Return to QuotaBar."
              : "Return to QuotaBar to finish connecting."
          let reply =
            "HTTP/1.1 " + status
            + "\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            + message
          connection.send(
            content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
          if let code {
            sink.yield((code, "http://127.0.0.1:\(port)/"))
            sink.finish()
          } else if result != nil {
            sink.finish(throwing: Failure("Google sign-in was declined or interrupted. Try again."))
          }
        }
      }
      read(Data())
    }
    let timer = Task {
      try await Task.sleep(for: .seconds(timeout))
      sink.finish(throwing: Failure("Google sign-in timed out."))
    }
    defer {
      timer.cancel()
      listener.cancel()
      listener.newConnectionHandler = nil
      listener.stateUpdateHandler = nil
      sink.finish()
    }
    listener.start(queue: queue)
    for try await result in stream {
      try Task.checkCancellation()
      guard session.active else {
        throw Failure("Sleep interrupted Google sign-in. Please try again.")
      }
      return result
    }
    throw CancellationError()
  }
}
