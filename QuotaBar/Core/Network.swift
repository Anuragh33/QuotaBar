import Foundation

protocol Transport: Sendable {
  func get(_ url: URL, key: String?) async throws -> Data
  func send(_ request: URLRequest) async throws -> Data
}
extension Transport {
  func send(_ request: URLRequest) async throws -> Data {
    throw Failure("Custom requests unavailable.")
  }
}
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

final class HTTP: Transport {
  private let session: URLSession
  private let limit: Int

  init(limit: Int = 16 * 1024 * 1024) {
    self.limit = limit
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 90
    session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }
  deinit { session.invalidateAndCancel() }

  func get(_ url: URL, key: String? = nil) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: 20)
    if let key { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
    return try await send(request)
  }
  func send(_ request: URLRequest) async throws -> Data {
    let (bytes, response) = try await session.bytes(for: request)
    defer { bytes.task.cancel() }
    guard let http = response as? HTTPURLResponse else { throw Failure("Invalid response") }
    switch http.statusCode {
    case 200:
      let oversized = Failure("Provider response exceeded the size limit.")
      guard response.expectedContentLength <= limit else { throw oversized }
      var data = Data()
      data.reserveCapacity(min(65536, max(0, Int(response.expectedContentLength))))
      for try await byte in bytes {
        guard data.count < limit else { throw oversized }
        data.append(byte)
      }
      try Task.checkCancellation()
      return data
    case 401, 403:
      throw Failure("Key rejected or insufficient permissions. Edit to reconnect.", 3600)
    case 429, 503:
      let value = http.value(forHTTPHeaderField: "Retry-After") ?? ""
      let date = DateFormatter()
      date.locale = Locale(identifier: "en_US_POSIX")
      date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
      throw Failure(
        "Rate limited or unavailable",
        Double(value) ?? date.date(from: value)?.timeIntervalSinceNow ?? 300)
    default: throw Failure("HTTP \(http.statusCode)")
    }
  }
}
protocol AIProvider: Sendable {
  func fetch(_ account: Account, key: String?, using client: any Transport) async throws
    -> [Reading]
}
struct ProviderRegistry: Sendable {
  var entries: [String: any AIProvider] = [
    "ChatGPT": Screenshot(), "Claude": Screenshot(), "Gemini": Screenshot(), "Codex": Codex(),
    "Antigravity": Antigravity(), "Claude Code": Capture(), "Gemini CLI": Capture(),
    "OpenAI API": OrganizationCosts(anthropic: false),
    "Anthropic API": OrganizationCosts(anthropic: true),
    "Tavily": TavilyUsage(), "Firecrawl": FirecrawlUsage(), "ElevenLabs": ElevenLabsUsage(),
    "Azure OpenAI": AzureMetrics(), "MiniMax": MiniMaxUsage(), "Hugging Face": HubCredits(),
    "OpenCode": OpenCodeUsage(), "AWS Bedrock": BedrockUsage(),
    "Grok / xAI": TeamCredits(), "Mistral AI": MistralLimits(), "OpenAI compatible": LocalTokens(),
    "GitHub Copilot": CopilotBilling(), "Cursor": CursorSpend(),
    "Together AI": TogetherBilling(), "Vercel AI Gateway": GatewayCredits(),
    "OpenRouter": OpenRouter(), "DeepSeek": DeepSeek(), "Kimi": Kimi(), "Ollama Local": Ollama(),
  ]
  func refresh(_ account: Account, vault: any Vault, client: any Transport) async throws
    -> [Reading]
  {
    guard account.sourceMode == nil || account.sourceMode?.product == account.product else {
      throw Failure("Incompatible usage source.")
    }
    guard account.automatic, account.linked == nil,
      let provider = account.sourceMode?.reader ?? entries[account.product]
    else {
      throw Failure("Manual tracking")
    }
    let key = account.keyRequired ? try vault.read(account.id) : nil
    guard !account.keyRequired || key != nil else {
      throw Failure(
        account.sourceMode == .workspace
          ? "Reconnect Google Workspace." : "Enter an API key to reconnect.", 3600)
    }
    let readings = try await provider.fetch(account, key: key, using: client)
    if account.sourceMode == .codex || account.sourceMode == .status {
      let shared = readings.filter { account.allowsShared($0) }
      if shared.isEmpty && account.sourceMode == .codex {
        throw Failure("No shared Codex allowance was reported for this login.")
      }
      return shared
    }
    return readings
  }
}
extension Transport {
  func load<T: Decodable>(_ type: T.Type, _ path: String, _ key: String?) async throws -> T {
    guard let url = URL(string: path) else { throw Failure("Invalid URL") }
    return try JSONDecoder().decode(type, from: await get(url, key: key))
  }
}
