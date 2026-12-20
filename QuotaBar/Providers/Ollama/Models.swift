import Foundation

struct Ollama: AIProvider {
  struct Response: Decodable {
    struct Model: Decodable { let name: String, size: Int64 }
    let models: [Model]
  }
  static func hasDefault(_ accounts: [Account]) -> Bool {
    accounts.contains { account in
      guard account.product == "Ollama Local", account.automatic,
        let url = try? base(account.endpoint)
      else { return false }
      return url.scheme == "http" && ["localhost", "127.0.0.1"].contains(url.host ?? "")
        && url.port == 11434
    }
  }
  static func localCount(using client: any Transport) async throws -> Int {
    let url = try base("").appending(path: "api/tags")
    let result = try await client.load(Response.self, url.absoluteString, nil)
    return result.models.count
  }
  static func base(_ input: String) throws -> URL {
    guard let url = URL(string: input.isEmpty ? "http://127.0.0.1:11434" : input),
      let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, url.query == nil,
      url.fragment == nil, ["", "/"].contains(url.path),
      url.scheme == "https"
        || (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host))
    else { throw Failure("Use an HTTPS origin or HTTP loopback address.") }
    return url
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let url = try Self.base(a.endpoint)
    var result = [Reading]()
    let timestamp = Date.now
    for (route, label) in [("tags", "Installed"), ("ps", "Running")] {
      let data = try await client.load(
        Response.self, url.appending(path: "api/" + route).absoluteString, nil)
      result.append(
        Reading(
          account: a.id, time: timestamp, source: "Ollama API", metric: label + " models",
          window: "Current", used: Decimal(data.models.count)))
      for model in data.models {
        result.append(
          Reading(
            account: a.id, time: timestamp, source: "Ollama API", metric: label + " bytes",
            window: "Current", model: model.name, used: Decimal(model.size)))
      }
    }
    return result
  }
}
struct Generation: Decodable {
  let model: String, created_at: String, done: Bool, prompt_eval_count: Int?, eval_count: Int?,
    total_duration: Int64?, load_duration: Int64?, eval_duration: Int64?
  func rows(_ id: UUID) throws -> [Reading] {
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard done,
      let date = parser.date(from: created_at) ?? ISO8601DateFormatter().date(from: created_at)
    else { throw Failure("Select a completed generation response.") }
    var rows = [Reading]()
    func add(_ metric: String, _ value: Decimal) {
      rows.append(
        Reading(
          account: id, time: date, source: "Ollama response", metric: metric, window: "Generation",
          model: model, used: value))
    }
    if let prompt_eval_count { add("Input tokens", Decimal(prompt_eval_count)) }
    if let eval_count {
      add("Output tokens", Decimal(eval_count))
      if let eval_duration, eval_duration > 0 {
        add("Tokens/s", Decimal(eval_count) * 1_000_000_000 / Decimal(eval_duration))
      }
    }
    if let total_duration { add("Inference seconds", Decimal(total_duration) / 1_000_000_000) }
    if let load_duration { add("Load seconds", Decimal(load_duration) / 1_000_000_000) }
    return rows
  }
}
