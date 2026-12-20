import Foundation

struct MiniMaxUsage: AIProvider {
  struct Response: Decodable {
    struct Status: Decodable { let status_code: Int }
    struct Pool: Decodable {
      let model_name: String
      let current_interval_status, current_weekly_status: Int
      let current_interval_used_percent, current_interval_total_percent: String?
      let current_weekly_used_percent, current_weekly_total_percent: String?
      let end_time, weekly_end_time: Int64?
    }
    let base_resp: Status
    let model_remains: [Pool]?
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let response = try await client.load(
      Response.self, "https://api.minimax.io/backend/account/token_plan/remains_percent", key)
    switch response.base_resp.status_code {
    case 0: break
    case 1016, 1003: throw Failure("Key rejected. Check the MiniMax plan and group.", 3600)
    default: throw Failure("MiniMax could not report plan usage.", 300)
    }
    guard let pools = response.model_remains, pools.count == 1, let p = pools.first,
      p.model_name == "general"
    else {
      throw Failure("No unambiguous MiniMax general pool.")
    }
    let now = Date()
    func window(_ label: String, _ status: Int, _ used: String?, _ total: String?, _ expiry: Int64?)
      throws -> Reading
    {
      var r = Reading(
        account: a.id, time: now, source: "MiniMax API", metric: "Plan usage %", window: label)
      if status == 3 {
        r.unlimited = true
        return r
      }
      guard [1, 2].contains(status), let used, used.wholeMatch(of: /[0-9]{1,3}(\.[0-9]+)?%/) != nil,
        let value = Decimal(
          string: String(used.dropLast()), locale: Locale(identifier: "en_US_POSIX")),
        value <= 100, total == "100%", let expiry, expiry > 1_000_000_000_000
      else { throw Failure("Unexpected MiniMax quota or reset time.") }
      r.used = value
      r.limit = 100
      r.reset = Date(timeIntervalSince1970: Double(expiry) / 1000)
      return r
    }
    return try [
      window(
        "5 hours", p.current_interval_status, p.current_interval_used_percent,
        p.current_interval_total_percent, p.end_time),
      window(
        "Weekly", p.current_weekly_status, p.current_weekly_used_percent,
        p.current_weekly_total_percent, p.weekly_end_time),
    ]
  }
}

struct HubCredits: AIProvider {
  struct Identity: Decodable { let name: String }
  struct Report: Decodable {
    let balanceUsd: Decimal
    let billingMode: String
  }
  static func namespace(_ a: Account) throws -> String {
    guard a.identity.wholeMatch(of: /(org\/)?[A-Za-z0-9][A-Za-z0-9_-]{0,95}/) != nil else {
      throw Failure("Use your Hugging Face username or org/name for an organization.")
    }
    return a.identity
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let scope = try Self.namespace(a)
    let base = "https://huggingface.co/api/"
    let path: String
    if scope.hasPrefix("org/") {
      path = "organizations/" + scope.dropFirst(4) + "/billing/credits"
    } else {
      let user = try await client.load(Identity.self, base + "whoami-v2", key)
      guard user.name.lowercased() == scope.lowercased() else {
        throw Failure("Hugging Face login mismatch. Verify the username and token.", 3600)
      }
      path = "settings/billing/credits"
    }
    let report = try await client.load(Report.self, base + path, key)
    guard ["prepaid", "postpaid"].contains(report.billingMode) else {
      throw Failure("Unknown Hugging Face billing mode.")
    }
    return [
      Reading(
        account: a.id, source: "Hugging Face API", metric: "Hub credits USD", window: "Current",
        balance: report.balanceUsd)
    ]
  }
}

struct AzureMetrics: AIProvider {
  var executable: URL?
  struct Report: Decodable {
    struct Metric: Decodable {
      struct Name: Decodable { let value: String }
      struct Series: Decodable {
        struct Point: Decodable {
          let timeStamp: String
          let total: Decimal?
        }
        let data: [Point]
      }
      let id: String, name: Name
      let timeseries, timeSeries: [Series]?
      let errorCode: String?
    }
    let value: [Metric]
  }
  static func subscription(_ a: Account) throws -> String {
    let fields = a.identity.components(separatedBy: "/")
    guard fields.count == 9, fields[0].isEmpty, fields[1].lowercased() == "subscriptions",
      UUID(uuidString: fields[2]) != nil, fields[3].lowercased() == "resourcegroups",
      fields[4].wholeMatch(of: /[A-Za-z0-9_.()-]{1,90}/) != nil, !fields[4].hasSuffix("."),
      fields[5].lowercased() == "providers",
      fields[6].lowercased() == "microsoft.cognitiveservices",
      fields[7].lowercased() == "accounts", fields[8].wholeMatch(of: /[A-Za-z0-9_-]{1,64}/) != nil
    else { throw Failure("Paste the full Azure Cognitive Services account resource ID.") }
    return fields[2]
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let subscription = try Self.subscription(a)
    let now = Date()
    let start = Trends.utc.startOfDay(for: now)
    let labels = [
      "ProcessedPromptTokens": "Input tokens", "GeneratedTokens": "Output tokens",
      "AzureOpenAIRequests": "Requests",
    ]
    let args =
      [
        "monitor", "metrics", "list", "--resource", a.identity, "--subscription", subscription,
        "--metrics",
      ] + labels.keys.sorted() + [
        "--aggregation", "Total", "--interval", "1h", "--start-time", start.ISO8601Format(),
        "--end-time", now.ISO8601Format(), "--output", "json", "--only-show-errors",
      ]
    let reply = try await CLI(
      program: "az", arguments: args,
      environment: [
        "AZURE_EXTENSION_USE_DYNAMIC_INSTALL": "no", "AZURE_CORE_COLLECT_TELEMETRY": "no",
      ], executable: executable
    ).output()
    guard reply.status == 0 else {
      throw Failure("Check Azure CLI sign-in, resource ID and Monitoring Reader access.", 900)
    }
    let report = try JSONDecoder().decode(Report.self, from: reply.data)
    var rows = [Reading]()
    var names = Set<String>()
    let formatter = ISO8601DateFormatter()
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    for m in report.value {
      let name = m.name.value
      let expected = a.identity + "/providers/Microsoft.Insights/metrics/" + name
      guard let label = labels[name], m.id.lowercased() == expected.lowercased(),
        names.insert(name).inserted,
        m.errorCode == nil || m.errorCode == "Success", let series = m.timeseries ?? m.timeSeries,
        series.count <= 1
      else {
        throw Failure("Unexpected Azure resource or metric scope.")
      }
      var sum = Decimal.zero
      var seen = Set<Date>()
      for point in series.first?.data ?? [] {
        guard let value = point.total else { continue }
        guard
          let stamp = formatter.date(from: point.timeStamp)
            ?? fractional.date(from: point.timeStamp), stamp >= start, stamp <= now,
          seen.insert(stamp).inserted, value >= 0
        else { throw Failure("Invalid or duplicate Azure sample.") }
        sum += value
      }
      if !seen.isEmpty {
        rows.append(
          Reading(
            account: a.id, time: now, source: "Azure Monitor", metric: label, window: "Day (UTC)",
            used: sum))
      }
    }
    guard !rows.isEmpty else { throw Failure("No Azure OpenAI metrics reported today.", 900) }
    return rows
  }
}
