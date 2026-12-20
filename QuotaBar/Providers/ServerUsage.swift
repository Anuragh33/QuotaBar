import Foundation

struct TeamCredits: AIProvider {
  struct Report: Decodable {
    struct Money: Decodable { let val: String }
    struct Change: Decodable { let teamId: String }
    let total: Money
    let changes: [Change]?
  }
  static func team(_ account: Account) throws -> UUID {
    guard let team = UUID(uuidString: account.identity) else {
      throw Failure("Enter the xAI team UUID.")
    }
    return team
  }
  func fetch(_ account: Account, key: String?, using client: any Transport) async throws
    -> [Reading]
  {
    let id = try Self.team(account)
    let path =
      "https://management-api.x.ai/v1/billing/teams/\(id.uuidString.lowercased())/prepaid/balance"
    let report = try await client.load(Report.self, path, key)
    guard report.changes?.allSatisfy({ UUID(uuidString: $0.teamId) == id }) != false,
      let cents = Int64(report.total.val)
    else { throw Failure("Unexpected team or invalid xAI credit total.") }
    // The provider records purchases as negative ledger amounts.
    return [
      Reading(
        account: account.id, source: "xAI Management API", metric: "Prepaid balance USD",
        window: "Team", balance: -Decimal(cents) / 100)
    ]
  }
}

struct MistralLimits: AIProvider {
  struct Response: Decodable {
    struct Limits: Decodable {
      struct Completion: Decodable { let monthly_limit_reached: Bool }
      let completion: Completion
    }
    let limits: Limits
  }
  func fetch(_ account: Account, key: String?, using client: any Transport) async throws
    -> [Reading]
  {
    let report = try await client.load(
      Response.self, "https://api.mistral.ai/v1/admin/spend-limit", key)
    return [
      Reading(
        account: account.id, source: "Mistral Admin API", metric: "Completion limit reached",
        window: "Monthly", used: report.limits.completion.monthly_limit_reached ? 1 : 0)
    ]
  }
}

struct LocalTokens: AIProvider {
  static func origin(_ endpoint: String) throws -> URL {
    guard !endpoint.isEmpty, let url = try? Ollama.base(endpoint),
      ["127.0.0.1", "localhost", "[::1]"].contains(url.host?.lowercased() ?? ""),
      let port = url.port, (1...65535).contains(port)
    else { throw Failure("Enter the local server origin with its port, without /v1.") }
    return url
  }
  func fetch(_ account: Account, key: String?, using client: any Transport) async throws
    -> [Reading]
  {
    let url = try Self.origin(account.endpoint).appending(path: "metrics")
    let data = try await client.get(url, key: nil)
    guard data.count <= 8_000_000, let text = String(data: data, encoding: .utf8) else {
      throw Failure("Invalid metrics response.")
    }
    let names = [
      "llamacpp:prompt_tokens_total", "llamacpp:tokens_predicted_total", "vllm:prompt_tokens_total",
      "vllm:generation_tokens_total",
    ]
    var sums = [String: Decimal]()
    var seen = Set<String>()
    for raw in text.split(whereSeparator: \.isNewline) {
      let name = String(raw.prefix { !$0.isWhitespace && $0 != "{" })
      guard names.contains(name) else { continue }
      let line = String(raw)
      let end =
        line.lastIndex(of: "}").map { line.index(after: $0) }
        ?? line.index(line.startIndex, offsetBy: name.count)
      let values = line[end...].split(whereSeparator: \.isWhitespace)
      guard seen.insert(String(line[..<end])).inserted, let field = values.first,
        let number = Double(field), number.isFinite, number >= 0, number <= 9_007_199_254_740_991,
        number.rounded() == number
      else { throw Failure("Malformed or duplicate token counter.") }
      sums[name, default: 0] += Decimal(Int64(number))
    }
    let time = Date.now
    var rows = [Reading]()
    for (i, server) in [(0, "llama.cpp"), (2, "vLLM")] {
      if let input = sums[names[i]], let output = sums[names[i + 1]] {
        for (metric, value) in [("Input tokens", input), ("Output tokens", output)] {
          rows.append(
            Reading(
              account: account.id, time: time, source: "Local metrics API", metric: metric,
              window: server + " process", used: value))
        }
      }
    }
    guard !rows.isEmpty else {
      throw Failure("No token counter pair. Enable llama.cpp --metrics or serve vLLM metrics.")
    }
    return rows
  }
}
